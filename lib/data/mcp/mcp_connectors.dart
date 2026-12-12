import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'mcp_client.dart';
import 'mcp_oauth.dart';
import 'mcp_server.dart';

export 'mcp_server.dart';

/// Local, bounded log. Never store prompts, arguments or response payloads.
class McpActivity {
  McpActivity(this.tool, this.success) : at = DateTime.now();
  McpActivity.fromJson(Map row)
    : tool = row['tool'] as String?,
      success = row['ok'] == true,
      at = DateTime.parse(row['at'] as String);
  final String? tool;
  final bool success;
  final DateTime at;
  Map<String, dynamic> toJson() => {
    'tool': tool,
    'ok': success,
    'at': at.toIso8601String(),
  };
}

class McpConnection {
  const McpConnection(
    this.server,
    this.tools, {
    this.label = '',
    this.activity = const [],
    this.disabled = const {},
    this.always = const {},
    this.bearer,
    this.oauth,
  });

  factory McpConnection.fromJson(Map json) => McpConnection(
    McpServer.fromJson(json['server'] as Map),
    (json['tools'] as List)
        .map((t) => McpTool.fromJson(Map<String, dynamic>.from(t as Map)))
        .toList(),
    label: json['label'] as String? ?? '',
    activity: [
      for (final row
          in (json['activity'] as List? ?? const []).whereType<Map>().take(8))
        McpActivity.fromJson(row),
    ],
    disabled: Set<String>.from(json['disabled'] as List? ?? const []),
    always: Set<String>.from(json['always'] as List? ?? const []),
    bearer: json['bearer'] as String?,
    oauth: json['oauth'] is Map
        ? McpTokens.fromJson(json['oauth'] as Map)
        : null,
  );

  final McpServer server;
  final String label;
  final List<McpActivity> activity;
  bool get failed => activity.firstOrNull?.success == false;
  final List<McpTool> tools;
  final Set<String> disabled;
  final Set<String> always;
  final String? bearer;
  final McpTokens? oauth;

  McpConnection copyWith({
    String? label,
    List<McpTool>? tools,
    McpActivity? event,
    Set<String>? disabled,
    Set<String>? always,
    McpTokens? oauth,
  }) => McpConnection(
    server,
    tools ?? this.tools,
    label: label ?? this.label,
    activity: event == null ? activity : [event, ...activity.take(7)],
    disabled: disabled ?? this.disabled,
    always: always ?? this.always,
    bearer: bearer,
    oauth: oauth ?? this.oauth,
  );

  Map<String, dynamic> toJson() => {
    'server': server.toJson(),
    'label': label,
    'activity': [for (final e in activity) e.toJson()],
    'tools': tools.map((t) => t.toJson()).toList(),
    'disabled': disabled.toList(),
    'always': always.toList(),
    if (bearer != null) 'bearer': bearer,
    if (oauth != null) 'oauth': oauth!.toJson(),
  };
}

class McpSettings {
  const McpSettings({
    this.connections = const {},
    this.registrations = const {},
    this.autoReadOnly = false,
  });

  factory McpSettings.fromJson(Map json) => McpSettings(
    connections: (json['connections'] as Map? ?? {}).map(
      (id, entry) =>
          MapEntry(id as String, McpConnection.fromJson(entry as Map)),
    ),
    registrations: (json['registrations'] as Map? ?? {}).map(
      (id, entry) =>
          MapEntry(id as String, McpRegistration.fromJson(entry as Map)),
    ),
    autoReadOnly: json['autoReadOnly'] == true,
  );

  final Map<String, McpConnection> connections;
  final Map<String, McpRegistration> registrations;
  final bool autoReadOnly;

  McpSettings copyWith({
    Map<String, McpConnection>? connections,
    Map<String, McpRegistration>? registrations,
    bool? autoReadOnly,
  }) => McpSettings(
    connections: connections ?? this.connections,
    registrations: registrations ?? this.registrations,
    autoReadOnly: autoReadOnly ?? this.autoReadOnly,
  );

  Map<String, dynamic> toJson() => {
    'connections': connections.map((id, entry) => MapEntry(id, entry.toJson())),
    'registrations': registrations.map(
      (id, entry) => MapEntry(id, entry.toJson()),
    ),
    'autoReadOnly': autoReadOnly,
  };
}

abstract interface class McpStore {
  Future<McpSettings> read();
  Future<void> write(McpSettings settings);
}

class SecureMcpStore implements McpStore {
  const SecureMcpStore(this.storage);
  final FlutterSecureStorage storage;
  static const key = 'markbit.mcp.settings.v1';

  @override
  Future<McpSettings> read() async {
    final value = await storage.read(key: key);
    return value == null
        ? const McpSettings()
        : McpSettings.fromJson(jsonDecode(value) as Map);
  }

  @override
  Future<void> write(McpSettings settings) =>
      storage.write(key: key, value: jsonEncode(settings.toJson()));
}

final mcpStoreProvider = Provider<McpStore>(
  (ref) => const SecureMcpStore(FlutterSecureStorage()),
);
final mcpProvider = AsyncNotifierProvider<McpController, McpSettings>(
  McpController.new,
);

/// Closing a request stops the local transport and prevents any later request in
/// the same operation from starting.
class McpOperation {
  void Function()? _close;
  bool cancelled = false;

  void attach(void Function()? close) {
    check();
    _close = close;
  }

  void check() {
    if (cancelled) throw const McpException('Connector request cancelled.');
  }

  void cancel() {
    cancelled = true;
    _close?.call();
    _close = null;
  }
}

class McpController extends AsyncNotifier<McpSettings> {
  Future<void> _writes = Future.value();
  final _connecting = <String>{};
  final _refreshes = <String, Future<McpConnection>>{};

  @override
  Future<McpSettings> build() => ref.read(mcpStoreProvider).read();

  Future<void> _update(McpSettings Function(McpSettings) change) {
    final written = _writes.then((_) async {
      final previous = await future;
      final next = change(previous);
      final store = ref.read(mcpStoreProvider);
      await store.write(next);
      if (ref.mounted) state = AsyncData(next);
    });
    _writes = written.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return written;
  }

  Future<void> connect(
    McpServer server, {
    String? bearer,
    bool reconnect = false,
    required OpenMcpBrowser openBrowser,
    required McpOperation operation,
  }) async {
    if (!_connecting.add(server.id)) {
      throw const McpException('A connection is already in progress.');
    }
    try {
      final start = await future;
      final prior = start.connections[server.id];
      if (prior != null && !reconnect) {
        throw const McpException('This connector is already connected.');
      }
      final endpoint = mcpUrl(server.url);
      final token = bearer?.trim();
      final manuallyAuthenticated = token != null && token.isNotEmpty;
      McpTokens? tokens;
      List<McpTool> tools;
      try {
        tools = await _withClient(
          endpoint,
          token,
          operation,
          (client) => client.listTools(),
        );
      } on McpException catch (error) {
        if (error.status != 401 || manuallyAuthenticated) rethrow;
        final oauth = McpOAuth();
        operation.attach(oauth.close);
        try {
          final metadata = await oauth.discover(endpoint, error.challenge);
          operation.check();
          tokens = await oauth.authorize(
            metadata,
            openBrowser,
            cached: start.registrations[server.id],
            saveRegistration: (registration) => _update(
              (settings) => settings.copyWith(
                registrations: {
                  ...settings.registrations,
                  server.id: registration,
                },
              ),
            ),
          );
        } finally {
          oauth.close();
        }
        tools = await _withClient(
          endpoint,
          tokens.access,
          operation,
          (client) => client.listTools(),
        );
      }
      await _update((settings) {
        operation.check();
        final existing = settings.connections[server.id];
        if (!identical(prior?.tools, existing?.tools)) {
          throw const McpException('This connector tool is no longer enabled.');
        }
        return settings.copyWith(
          connections: {
            ...settings.connections,
            server.id: McpConnection(
              server,
              List.unmodifiable(tools),
              activity: [McpActivity(null, true)],
              disabled: existing?.disabled ?? const {},
              bearer: manuallyAuthenticated ? token : null,
              oauth: tokens,
            ),
          },
        );
      });
    } finally {
      _connecting.remove(server.id);
    }
  }

  Future<void> disconnect(String id) => _update((settings) {
    final connections = {...settings.connections}..remove(id);
    return settings.copyWith(connections: connections);
  });

  Future<void> autoReadOnly(bool enabled) =>
      _update((settings) => settings.copyWith(autoReadOnly: enabled));

  Future<void> enable(String id, String tool, bool enabled) =>
      _update((settings) {
        final connection = settings.connections[id];
        if (connection == null) return settings;
        final disabled = {...connection.disabled};
        final always = {...connection.always};
        if (enabled) {
          disabled.remove(tool);
        } else {
          disabled.add(tool);
          always.remove(tool);
        }
        return settings.copyWith(
          connections: {
            ...settings.connections,
            id: connection.copyWith(disabled: disabled, always: always),
          },
        );
      });

  Future<void> alwaysAllow(McpConnection owner, String tool) =>
      _update((settings) {
        final connection = settings.connections[owner.server.id];
        if (connection == null ||
            !identical(connection.tools, owner.tools) ||
            connection.disabled.contains(tool)) {
          return settings;
        }
        return settings.copyWith(
          connections: {
            ...settings.connections,
            owner.server.id: connection.copyWith(
              always: {...connection.always, tool},
            ),
          },
        );
      });

  Future<void> resetApproval(String id, String tool) => _update((settings) {
    final connection = settings.connections[id];
    if (connection == null) return settings;
    return settings.copyWith(
      connections: {
        ...settings.connections,
        id: connection.copyWith(always: {...connection.always}..remove(tool)),
      },
    );
  });

  Future<Map<String, dynamic>> call(
    McpConnection owner,
    McpTool tool,
    Map<String, dynamic> arguments,
    McpOperation operation,
  ) async {
    try {
      final result = await _request(
        owner,
        operation,
        (client) => client.call(tool, arguments),
        tool: tool,
      );
      await _record(
        owner,
        McpActivity(
          tool.name,
          result['isError'] != true && !result.containsKey('inputRequests'),
        ),
      );
      return result;
    } catch (_) {
      if (!operation.cancelled) {
        await _record(owner, McpActivity(tool.name, false));
      }
      rethrow;
    }
  }

  Future<void> _record(McpConnection owner, McpActivity event) async {
    // A logging failure must never cause a remote mutation to be repeated.
    try {
      await _change(owner, (c) => c.copyWith(event: event));
    } catch (_) {}
  }

  Future<void> _change(
    McpConnection owner,
    McpConnection Function(McpConnection) change,
  ) => _update((settings) {
    final c = _current(settings, owner);
    return settings.copyWith(
      connections: {...settings.connections, c.server.id: change(c)},
    );
  });

  Future<void> setLabel(McpConnection owner, String label) =>
      _change(owner, (c) => c.copyWith(label: label.trim()));

  Future<void> refreshTools(McpConnection owner, McpOperation operation) async {
    try {
      final tools = await _request(
        owner,
        operation,
        (client) => client.listTools(),
      );
      await _change(owner, (c) {
        operation.check();
        final unchanged = {for (final t in c.tools) jsonEncode(t.toJson())};
        return c.copyWith(
          tools: List.unmodifiable(tools),
          always: {
            for (final t in tools)
              if (c.always.contains(t.name) &&
                  unchanged.contains(jsonEncode(t.toJson())))
                t.name,
          },
          event: McpActivity(null, true),
        );
      });
    } catch (_) {
      if (!operation.cancelled) await _record(owner, McpActivity(null, false));
      rethrow;
    }
  }

  Future<T> _request<T>(
    McpConnection owner,
    McpOperation operation,
    Future<T> Function(McpClient) action, {
    McpTool? tool,
  }) async {
    var connection = _current(await future, owner, tool);
    final endpoint = mcpUrl(connection.server.url);
    if (connection.oauth?.expiring == true &&
        connection.oauth!.refresh != null) {
      connection = await _refresh(connection);
    }
    Future<T> run() {
      _current(state.requireValue, owner, tool);
      return _withClient(
        endpoint,
        connection.oauth?.access ?? connection.bearer,
        operation,
        action,
      );
    }

    try {
      return await run();
    } on McpException catch (error) {
      if (error.status != 401 ||
          connection.oauth == null ||
          operation.cancelled) {
        rethrow;
      }
      connection = await _refresh(connection);
      return run();
    }
  }

  static McpConnection _current(
    McpSettings settings,
    McpConnection owner, [
    McpTool? tool,
  ]) {
    final connection = settings.connections[owner.server.id];
    if (connection == null ||
        !identical(connection.tools, owner.tools) ||
        tool != null &&
            (connection.disabled.contains(tool.name) ||
                !connection.tools.contains(tool))) {
      throw const McpException('This connector tool is no longer enabled.');
    }
    return connection;
  }

  Future<McpConnection> _refresh(McpConnection connection) {
    final id = connection.server.id;
    return _refreshes.putIfAbsent(id, () async {
      final oauth = McpOAuth();
      try {
        final currentSettings = await future;
        final current = currentSettings.connections[id];
        final registration = currentSettings.registrations[id];
        if (current == null ||
            registration == null ||
            !identical(current.tools, connection.tools)) {
          throw const McpException(
            'Your connector session expired. Disconnect and sign in again.',
          );
        }
        if (current.oauth != connection.oauth) return current;
        final tokens = await oauth.refresh(current.oauth!, registration);
        late McpConnection updated;
        await _update((settings) {
          final latest = settings.connections[id];
          if (latest == null || !identical(latest.tools, current.tools)) {
            throw const McpException(
              'This connector tool is no longer enabled.',
            );
          }
          updated = latest.copyWith(oauth: tokens);
          return settings.copyWith(
            connections: {...settings.connections, id: updated},
          );
        });
        return updated;
      } finally {
        _refreshes.remove(id);
        oauth.close();
      }
    });
  }

  Future<T> _withClient<T>(
    Uri endpoint,
    String? token,
    McpOperation operation,
    Future<T> Function(McpClient) run,
  ) async {
    operation.check();
    final client = McpClient(endpoint, token: token);
    operation.attach(client.cancel);
    try {
      return await run(client);
    } finally {
      if (!operation.cancelled) await client.endSession();
      client.close();
    }
  }
}
