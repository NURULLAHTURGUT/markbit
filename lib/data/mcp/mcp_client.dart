import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import '../../application/update_check.dart' show appVersion;

const _modern = '2026-07-28';
const _legacy = ['2025-11-25', '2025-06-18', '2025-03-26'];
const _clientInfo = {'name': 'Markbit', 'version': appVersion};

Uri mcpUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      !(uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              const {'localhost', '127.0.0.1', '::1'}.contains(uri.host)))) {
    throw const McpException('Use an HTTPS URL or a local loopback HTTP URL.');
  }
  return uri;
}

class McpException implements Exception {
  const McpException(this.message, {this.status, this.challenge, this.code});

  final String message;
  final int? status;
  final String? challenge;
  final int? code;

  @override
  String toString() => message;
}

class McpTool {
  const McpTool(this.name, this.description, this.inputSchema, this.readOnly);

  factory McpTool.fromJson(Map<String, dynamic> json) => McpTool(
    json['name'] as String,
    json['description'] as String? ?? '',
    Map<String, dynamic>.from(json['inputSchema'] as Map),
    (json['annotations'] as Map?)?['readOnlyHint'] == true,
  );

  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;
  final bool readOnly;

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'inputSchema': inputSchema,
    'annotations': {'readOnlyHint': readOnly},
  };
}

class McpClient {
  McpClient(this.endpoint, {this.token, http.Client? client})
    : _client = client ?? http.Client();

  final Uri endpoint;
  final String? token;
  final http.Client _client;
  String? _version;
  String? _session;
  int _nextId = 0;
  int? _pendingLegacyCall;
  bool _ready = false;

  void close() => _client.close();

  void cancel() {
    final id = _pendingLegacyCall;
    _client.close();
    if (id == null) return;
    final cleanup = McpClient(endpoint, token: token)
      .._version = _version
      .._session = _session;
    unawaited(cleanup._cancelLegacy(id));
  }

  Future<void> _cancelLegacy(int id) async {
    try {
      await _post('notifications/cancelled', {
        'requestId': id,
      }, notification: true).timeout(const Duration(seconds: 3));
      await endSession();
    } on Exception {
      // The transport has already been closed by the caller.
    } finally {
      close();
    }
  }

  Future<void> endSession() async {
    if (_session == null) return;
    try {
      final request = http.Request('DELETE', endpoint)
        ..followRedirects = false
        ..headers.addAll(_headers);
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 3));
      await response.stream.drain<void>().timeout(const Duration(seconds: 3));
    } on Exception {
      // Closing the local transport still ends the client's use of the session.
    }
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json, text/event-stream',
    if (token case final value? when value.isNotEmpty)
      'Authorization': 'Bearer $value',
    'MCP-Protocol-Version': ?_version,
    'Mcp-Session-Id': ?_session,
  };

  Future<void> initialize() async {
    if (_ready) return;
    _version = _modern;
    try {
      await _post('server/discover', {});
      _ready = true;
      return;
    } on McpException catch (error) {
      if (error.code == -32022 ||
          error.status == 401 ||
          error.status == 403 ||
          (error.status != null &&
              (error.status! < 400 || error.status! >= 500))) {
        rethrow;
      }
    }
    _version = null;
    final result = await _post('initialize', {
      'protocolVersion': _legacy.first,
      'clientInfo': _clientInfo,
      'capabilities': <String, Object>{},
    });
    final version = result['protocolVersion'];
    if (!_legacy.contains(version)) {
      throw const McpException('The server uses an unsupported MCP version.');
    }
    _version = version as String;
    await _post('notifications/initialized', {}, notification: true);
    _ready = true;
  }

  Future<List<McpTool>> listTools() async {
    await initialize();
    final tools = <String, McpTool>{};
    final cursors = <String>{};
    String? cursor;
    do {
      final result = await _post('tools/list', {'cursor': ?cursor});
      final entries = result['tools'];
      if (entries is! List) {
        throw const McpException(
          'The connector returned an invalid tool list.',
        );
      }
      for (final entry in entries) {
        if (entry is! Map<String, dynamic> ||
            entry['name'] is! String ||
            entry['inputSchema'] is! Map<String, dynamic>) {
          continue;
        }
        final tool = McpTool.fromJson(entry);
        if (_version == _modern && _headerPaths(tool.inputSchema) == null) {
          developer.log(
            'Ignoring a tool with an invalid x-mcp-header annotation.',
            name: 'Markbit MCP',
          );
          continue;
        }
        tools[tool.name] = tool;
      }
      cursor = result['nextCursor'] as String?;
      if (cursor != null && (!cursors.add(cursor) || cursors.length >= 100)) {
        throw const McpException('The connector returned too many tool pages.');
      }
    } while (cursor != null);
    return tools.values.toList(growable: false);
  }

  Future<Map<String, dynamic>> call(
    McpTool tool,
    Map<String, dynamic> arguments,
  ) async {
    await initialize();
    try {
      return await _call(tool, arguments);
    } on McpException catch (error) {
      if (error.status != 404 || _session == null) rethrow;
      _session = null;
      _ready = false;
      await initialize();
      return _call(tool, arguments);
    }
  }

  Future<Map<String, dynamic>> _call(
    McpTool tool,
    Map<String, dynamic> arguments,
  ) async {
    final modern = _version == _modern;
    if (!modern) _pendingLegacyCall = _nextId + 1;
    try {
      return await _post(
        'tools/call',
        {'name': tool.name, 'arguments': arguments},
        extraHeaders: modern
            ? {
                'Mcp-Name': _headerValue(tool.name),
                ..._parameterHeaders(tool.inputSchema, arguments),
              }
            : const {},
      );
    } finally {
      _pendingLegacyCall = null;
    }
  }

  static String _headerValue(String value) =>
      value.trim() != value ||
          !RegExp(r'^[ -~]*$').hasMatch(value) ||
          (value.startsWith('=?base64?') && value.endsWith('?='))
      ? '=?base64?${base64.encode(utf8.encode(value))}?='
      : value;

  static Map<String, List<String>>? _headerPaths(Map schema) {
    final paths = <String, List<String>>{};
    final names = <String>{};
    bool collect(Map currentSchema, List<String> prefix) {
      final properties = currentSchema['properties'];
      if (properties is! Map) return true;
      for (final entry in properties.entries) {
        final property = entry.value;
        if (property is! Map || entry.key is! String) continue;
        final path = [...prefix, entry.key as String];
        if (property.containsKey('x-mcp-header')) {
          final name = property['x-mcp-header'];
          if (name is! String ||
              !RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$").hasMatch(name) ||
              !names.add(name.toLowerCase())) {
            return false;
          }
          paths[name] = path;
        }
        if (!collect(property, path)) return false;
      }
      return true;
    }

    return collect(schema, const []) ? paths : null;
  }

  static Map<String, String> _parameterHeaders(Map schema, Map arguments) {
    final paths = _headerPaths(schema);
    if (paths == null) {
      throw const McpException(
        'The connector returned an invalid tool schema.',
      );
    }
    final headers = <String, String>{};
    for (final entry in paths.entries) {
      Object? value = arguments;
      for (final key in entry.value) {
        value = value is Map ? value[key] : null;
      }
      if (value is String || value is int || value is bool) {
        headers['Mcp-Param-${entry.key}'] = _headerValue(value.toString());
      } else if (value != null) {
        throw const McpException('The tool arguments or response are invalid.');
      }
    }
    return headers;
  }

  Future<Map<String, dynamic>> _post(
    String method,
    Map<String, dynamic> params, {
    bool notification = false,
    Map<String, String> extraHeaders = const {},
  }) async {
    final id = ++_nextId;
    final modern = _version == _modern;
    final request = http.Request('POST', endpoint)
      ..followRedirects = false
      ..headers.addAll({
        ..._headers,
        'Content-Type': 'application/json',
        if (modern) 'Mcp-Method': method,
        ...extraHeaders,
      })
      ..body = jsonEncode({
        'jsonrpc': '2.0',
        if (!notification) 'id': id,
        'method': method,
        if (params.isNotEmpty || modern)
          'params': {
            ...params,
            if (modern)
              '_meta': {
                'io.modelcontextprotocol/protocolVersion': _modern,
                'io.modelcontextprotocol/clientInfo': _clientInfo,
                'io.modelcontextprotocol/clientCapabilities':
                    <String, Object>{},
              },
          },
      });
    const timeout = Duration(seconds: 25);
    final response = await _client.send(request).timeout(timeout);
    final status = response.statusCode;
    final stream = response.stream.timeout(timeout);
    if (status == 401 || status == 403) {
      await stream.listen(null).cancel();
      throw McpException(
        status == 401
            ? 'This connector requires authorization.'
            : 'The connector denied access.',
        status: status,
        challenge: response.headers['www-authenticate'],
      );
    }
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';
    if (status >= 300) {
      Map<String, dynamic>? error;
      if (contentType.contains('application/json')) {
        error = _decode(await _readText(stream));
      } else {
        await stream.listen(null).cancel();
      }
      throw McpException(
        'The connector returned HTTP $status.',
        status: status,
        code: (error?['error'] as Map?)?['code'] as int?,
      );
    }
    if (notification && status == 202) {
      await stream.listen(null).cancel();
      return {};
    }
    if (method == 'initialize') _session = response.headers['mcp-session-id'];
    final message = contentType.contains('text/event-stream')
        ? await _sse(stream, id).timeout(const Duration(minutes: 2))
        : _decode(await _readText(stream));
    if (message?['jsonrpc'] == '2.0' && message?['id'] == id) {
      if (message?['error'] case final Map error) {
        throw McpException(
          'The connector rejected the request.',
          code: error['code'] as int?,
        );
      }
      if (message?['result'] case final Map<String, dynamic> result) {
        return result;
      }
    }
    throw const McpException('The connector returned an invalid MCP response.');
  }

  static Map<String, dynamic>? _decode(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Stream<List<int>> _bounded(Stream<List<int>> stream) async* {
    var length = 0;
    await for (final chunk in stream) {
      length += chunk.length;
      if (length > 8 * 1024 * 1024) {
        throw const McpException('The connector response is too large.');
      }
      yield chunk;
    }
  }

  static Future<String> _readText(Stream<List<int>> stream) =>
      utf8.decoder.bind(_bounded(stream)).join();

  static Future<Map<String, dynamic>?> _sse(
    Stream<List<int>> stream,
    int id,
  ) async {
    final data = <String>[];
    await for (final line
        in utf8.decoder
            .bind(_bounded(stream))
            .transform(const LineSplitter())) {
      if (line.isEmpty) {
        final message = _decode(data.join('\n'));
        if (message?['id'] == id &&
            (message!.containsKey('result') || message.containsKey('error'))) {
          return message;
        }
        data.clear();
      } else if (line.startsWith('data:')) {
        final value = line.substring(5);
        data.add(value.startsWith(' ') ? value.substring(1) : value);
      }
    }
    return null;
  }
}
