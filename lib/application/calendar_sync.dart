import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/integrations/calendar_source.dart';
import '../data/integrations/caldav.dart';
import '../data/integrations/google_calendar.dart';
import '../data/integrations/google_oauth.dart';
import '../data/integrations/ical.dart';
import '../data/integrations/microsoft_calendar.dart';
import '../data/integrations/task_calendar.dart';
import '../domain/note_tasks.dart';
import 'persistence_coordinator.dart';
import 'providers.dart';

final calendarSyncProvider = Provider<CalendarSync>((ref) {
  final client = http.Client();
  final sync = CalendarSync(
    ref.read(sharedPrefsProvider),
    client,
    () => ref.read(calendarTasksProvider)(),
    googleCredentials: ref.watch(googleDesktopCredentialsProvider),
    microsoftClientId: ref.watch(microsoftDesktopClientIdProvider),
  );
  ref.onDispose(() {
    sync.dispose();
    client.close();
  });
  return sync;
});

final googleDesktopCredentialsProvider = Provider<GoogleCredentials>(
  (ref) => CalendarSync.desktopGoogleCredentials,
);

final microsoftDesktopClientIdProvider = Provider<String>(
  (ref) => CalendarSync.desktopMicrosoftClientId,
);

class ConnectedCalendarAccount {
  const ConnectedCalendarAccount(this.label, this.calendars, {this.endpoint});
  final String label;
  final List<AccountCalendar> calendars;
  final Uri? endpoint;

  Map<String, Object> toJson() => {
    'label': label,
    'calendars': calendars.map((calendar) => calendar.toJson()).toList(),
    if (endpoint != null) 'endpoint': endpoint.toString(),
  };

  factory ConnectedCalendarAccount.fromJson(Map<String, dynamic> json) =>
      ConnectedCalendarAccount(
        json['label'] as String,
        (json['calendars'] as List)
            .cast<Map<String, dynamic>>()
            .map(AccountCalendar.fromJson)
            .toList(),
        endpoint: json['endpoint'] is String
            ? Uri.parse(json['endpoint'] as String)
            : null,
      );
}

final calendarTasksProvider = Provider<List<TaskCalendarEvent> Function()>((
  ref,
) {
  return () {
    ref.read(persistenceProvider).flushEditors();
    return TaskCalendarEvent.fromTasks([
      for (final note in ref.read(libraryProvider).notes.values)
        if (!note.isLocked && !note.trashed) ...noteTasks(note),
    ]);
  };
});

class CalendarSync extends ChangeNotifier {
  CalendarSync(
    this._prefs,
    this._client,
    this._tasks, {
    FlutterSecureStorage secure = const FlutterSecureStorage(),
    GoogleTokenStore? tokenStore,
    DateTime Function()? now,
    GoogleCredentials? googleCredentials,
    String? microsoftClientId,
  }) : _secure = secure,
       _tokenStore = tokenStore ?? SecureGoogleTokenStore(secure),
       googleCredentials = googleCredentials ?? desktopGoogleCredentials,
       microsoftClientId = microsoftClientId ?? desktopMicrosoftClientId,
       _now = now ?? DateTime.now {
    _oauth = GoogleOAuth(_client, _tokenStore, now: _now);
    _restore();
  }

  static const _key = 'calendar_integrations_v1';
  static const _secretKey = 'calendar_google_client_secret_v1';
  static const _cacheKey = 'calendar_cache_v1';
  static const googleError = 'google';
  static const bundledClientId = String.fromEnvironment(
    'MARKBIT_GOOGLE_CLIENT_ID',
  );
  static const _bundledClientSecret = String.fromEnvironment(
    'MARKBIT_GOOGLE_CLIENT_SECRET',
  );
  static const desktopGoogleCredentials = GoogleCredentials(
    bundledClientId,
    _bundledClientSecret,
  );
  static const desktopMicrosoftClientId = String.fromEnvironment(
    'MARKBIT_MICROSOFT_CLIENT_ID',
  );

  final SharedPreferences _prefs;
  final http.Client _client;
  final FlutterSecureStorage _secure;
  final GoogleCredentials googleCredentials;
  final String microsoftClientId;
  final GoogleTokenStore _tokenStore;
  final List<TaskCalendarEvent> Function() _tasks;
  final DateTime Function() _now;
  late final GoogleOAuth _oauth;
  Timer? _timer;
  DesktopLoopback? _waiting;
  Completer<void>? _active;
  bool _disposed = false;
  bool _suspended = false;
  bool _started = false;
  bool _connected = false;
  bool _disconnectPending = false;
  bool _usesBundledCredentials = false;
  bool _googleCanPush = false;
  String? _googleEmail, _googleSubject;
  final _accounts = <CalendarAccountKind, ConnectedCalendarAccount>{};
  String _clientId = '';
  String? _pushTarget;
  List<GoogleCalendarInfo> _calendars = [];
  final _hidden = <String>{};
  final _subscriptions = <IcalSubscription>[];
  final _events = <String, List<CalendarEvent>>{};
  final _mapping = <String, Map<String, TaskEventMapping>>{};
  final _errors = <String, String>{};
  DateTime? _googleSyncedAt;

  bool get busy => _active != null;
  bool get waitingForBrowser => _waiting != null;
  bool get connected => _connected;
  bool get hasConnections =>
      connected || _accounts.isNotEmpty || _subscriptions.isNotEmpty;
  Iterable<CalendarAccountKind> get accountKinds => _accounts.keys;
  static const feedError = 'new-feed';
  final _legacyUrls = <String, Uri>{};
  final _lastSync = <String, DateTime>{};
  DateTime? lastSync(String id) => _lastSync[id];
  String _feedKey(String id) => 'calendar_feed_v1_${id.replaceAll('/', '_')}';
  DateTime? _viewDate;
  Timer? _navigation;
  int _navigationId = 0;
  void endNavigation() {
    _navigationId++;
    _navigation?.cancel();
    _viewDate = null;
  }

  // Keep the current agenda available when browsing a distant month.
  Future<List<CalendarEvent>> _fetch(String key, CalendarSource source) async {
    final base = CalendarRange.around(_now());
    final view = _viewDate;
    if (view == null) return source.fetchEvents(base);
    final extra = CalendarRange.around(view);
    final distant = await source.fetchEvents(extra);
    final ids = distant.map((e) => e.id).toSet();
    return [
      ...distant,
      for (final e in _events[key] ?? const <CalendarEvent>[])
        if (!ids.contains(e.id) &&
            base.overlaps(e.start, e.end) &&
            !extra.overlaps(e.start, e.end))
          e,
    ];
  }

  void showDate(DateTime date) {
    final request = ++_navigationId;
    _navigation?.cancel();
    if (_disposed || _suspended || !hasConnections) return;
    bool covers(DateTime anchor) =>
        (date.year * 12 + date.month - anchor.year * 12 - anchor.month).abs() <=
        2;
    final home = covers(_now());
    if (home && _viewDate == null ||
        !home && _viewDate != null && covers(_viewDate!)) {
      return;
    }
    _navigation = Timer(const Duration(milliseconds: 250), () async {
      await _active?.future;
      if (_disposed || _suspended || request != _navigationId) return;
      _viewDate = home ? null : date;
      await syncNow(navigation: true);
    });
  }

  bool get disconnectPending => _disconnectPending;
  bool get googleCanPush => _googleCanPush;
  String get clientId => _clientId;
  String? get pushTarget => _pushTarget;
  List<GoogleCalendarInfo> get calendars => List.unmodifiable(_calendars);
  List<IcalSubscription> get subscriptions => List.unmodifiable(_subscriptions);
  Map<String, String> get errors => Map.unmodifiable(_errors);
  DateTime? get googleSyncedAt => _googleSyncedAt;
  String? get account =>
      _googleEmail ?? _calendars.where((c) => c.primary).firstOrNull?.id;
  ConnectedCalendarAccount? accountFor(CalendarAccountKind kind) =>
      _accounts[kind];
  bool isVisible(String id) => !_hidden.contains(id);

  Iterable<CalendarEvent> get events sync* {
    if (_connected) {
      for (final calendar in _calendars) {
        if (isVisible(calendar.id)) {
          yield* _events[_googleKey(calendar.id)] ?? [];
        }
      }
    }
    for (final s in _subscriptions) {
      yield* _events[s.id] ?? [];
    }
    for (final entry in _accounts.entries) {
      for (final calendar in entry.value.calendars) {
        final key = _accountKey(entry.key, calendar.id);
        if (isVisible(key)) yield* _events[key] ?? [];
      }
    }
  }

  String _googleKey(String id) => 'google/$id';
  String _accountKey(CalendarAccountKind kind, String id) =>
      'account/${kind.name}/$id';
  String _accountCredentialKey(CalendarAccountKind kind) =>
      'calendar_account_${kind.name}_v1';
  MicrosoftOAuth get _microsoft => MicrosoftOAuth(
    _client,
    SecureGoogleTokenStore(
      _secure,
      _accountCredentialKey(CalendarAccountKind.outlook),
    ),
    microsoftClientId,
    now: _now,
  );

  void _restore() {
    try {
      final raw = _prefs.getString(_key);
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        _connected = json['connected'] == true;
        _disconnectPending = json['disconnectPending'] == true;
        _usesBundledCredentials = json['usesBundledCredentials'] == true;
        _googleCanPush = json['googleCanPush'] as bool? ?? _connected;
        _googleEmail = json['googleEmail'] as String?;
        _googleSubject = json['googleSubject'] as String?;
        final accounts = json['accounts'] as Map<String, dynamic>? ?? {};
        for (final kind in CalendarAccountKind.values) {
          if (accounts[kind.name] case final Map<String, dynamic> saved) {
            _accounts[kind] = ConnectedCalendarAccount.fromJson(saved);
          }
        }
        _clientId = json['clientId'] as String? ?? '';
        _pushTarget = json['pushTarget'] as String?;
        _googleSyncedAt = DateTime.tryParse(
          json['googleSyncedAt'] as String? ?? '',
        );
        _calendars = _readList(json['calendars'], GoogleCalendarInfo.fromJson);
        for (final row
            in (json['subscriptions'] as List? ?? const []).whereType<Map>()) {
          final s = IcalSubscription.fromJson(Map<String, dynamic>.from(row));
          if (row['url'] != null) _legacyUrls[s.id] = s.url;
          _subscriptions.add(s);
        }
        for (final entry in (json['lastSync'] as Map? ?? const {}).entries) {
          final stamp = DateTime.tryParse(entry.value.toString());
          if (stamp != null) _lastSync[entry.key as String] = stamp;
        }
        _hidden.addAll((json['hidden'] as List? ?? []).cast<String>());
        for (final entry in (json['mapping'] as Map? ?? {}).entries) {
          _mapping[entry.key as String] = {
            for (final task in (entry.value as Map).entries)
              task.key as String: TaskEventMapping.fromJson(
                task.value as Map<String, dynamic>,
              ),
          };
        }
      }
      final cache = _prefs.getString(_cacheKey);
      if (cache != null) {
        for (final entry
            in (jsonDecode(cache) as Map<String, dynamic>).entries) {
          _events[entry.key] = _readList(entry.value, CalendarEvent.fromJson);
        }
      }
    } catch (_) {
      _errors[googleError] = 'Could not read saved calendar data.';
    }
  }

  List<T> _readList<T>(Object? json, T Function(Map<String, dynamic>) parse) =>
      [
        for (final row in json as List? ?? const [])
          parse(row as Map<String, dynamic>),
      ];

  Future<void> _save() async {
    // Commit metadata only after all old addresses are safely stored.
    for (final entry in _legacyUrls.entries) {
      await _secure.write(
        key: _feedKey(entry.key),
        value: entry.value.toString(),
      );
    }
    _legacyUrls.clear();
    final saved = await _prefs.setString(
      _key,
      jsonEncode({
        'connected': _connected,
        'disconnectPending': _disconnectPending,
        'usesBundledCredentials': _usesBundledCredentials,
        'googleCanPush': _googleCanPush,
        'googleEmail': _googleEmail,
        'googleSubject': _googleSubject,
        'accounts': {
          for (final entry in _accounts.entries)
            entry.key.name: entry.value.toJson(),
        },
        'clientId': _clientId,
        'pushTarget': _pushTarget,
        'googleSyncedAt': _googleSyncedAt?.toIso8601String(),
        'calendars': [for (final c in _calendars) c.toJson()],
        'subscriptions': [for (final s in _subscriptions) s.toJson()],
        'lastSync': {
          for (final e in _lastSync.entries) e.key: e.value.toIso8601String(),
        },
        'hidden': _hidden.toList(),
        'mapping': {
          for (final calendar in _mapping.entries)
            calendar.key: {
              for (final task in calendar.value.entries)
                task.key: task.value.toJson(),
            },
        },
      }),
    );
    if (!saved) throw StateError('Could not save calendar preferences');
  }

  Future<void> _saveCache() async {
    if (!await _prefs.setString(_cacheKey, jsonEncode(_events))) {
      throw StateError('Could not save calendar cache');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Started once from the main app window, including when dialogs are closed.
  void start() {
    if (_started || _disposed || _suspended) return;
    _started = true;
    _updateTimer();
    // Avoid flushing pending editors during the app's build.
    if (_timer != null) scheduleMicrotask(syncNow);
  }

  void _updateTimer() {
    if (_started &&
        !_disposed &&
        !_suspended &&
        (_connected || _subscriptions.isNotEmpty || _accounts.isNotEmpty)) {
      _timer ??= Timer.periodic(
        const Duration(minutes: 15),
        (_) => unawaited(syncNow()),
      );
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> _run(String errorId, Future<void> Function() action) async {
    if (busy || _disposed || _suspended) return;
    final active = _active = Completer<void>();
    _errors.remove(errorId);
    _notify();
    try {
      await action();
    } on GoogleOAuthException catch (error) {
      _errors[errorId] = error.message;
    } on DesktopAuthorizationException catch (error) {
      _errors[errorId] = error.message;
    } on CalendarConnectionException catch (error) {
      _errors[errorId] = error.message;
    } catch (_) {
      _errors[errorId] = switch (errorId) {
        googleError => 'Google Calendar could not sync.',
        'outlook' => 'Outlook Calendar could not sync.',
        'iCloud' || 'calDav' => 'The CalDAV server could not sync.',
        _ => 'Could not sync the calendar feed.',
      };
    } finally {
      _active = null;
      active.complete();
      _updateTimer();
      _notify();
    }
  }

  Future<GoogleCredentials> ownGoogleCredentials() async =>
      GoogleCredentials(_clientId, await _secure.read(key: _secretKey) ?? '');

  Future<GoogleCredentials> _credentials() async =>
      _usesBundledCredentials ? googleCredentials : ownGoogleCredentials();

  Future<void> connectBundled({
    required String successPage,
    required String failedPage,
  }) => _connect(
    googleCredentials,
    bundled: true,
    successPage: successPage,
    failedPage: failedPage,
  );

  Future<void> connect(
    String clientId,
    String secret, {
    required String successPage,
    required String failedPage,
    Future<bool> Function(Uri)? openBrowser,
  }) => _connect(
    GoogleCredentials(clientId.trim(), secret.trim()),
    bundled: false,
    successPage: successPage,
    failedPage: failedPage,
    openBrowser: openBrowser,
  );

  Future<void> _connect(
    GoogleCredentials credentials, {
    required bool bundled,
    required String successPage,
    required String failedPage,
    Future<bool> Function(Uri)? openBrowser,
  }) => _run(googleError, () async {
    if (_connected) return;
    if (credentials.clientId.trim().isEmpty) {
      throw const GoogleOAuthException('Enter a Google OAuth client ID.');
    }
    final loopback = GoogleLoopback();
    final code = await _inBrowser(
      loopback,
      () => loopback.authorize(
        credentials,
        openBrowser ?? _openBrowser,
        successPage: successPage,
        failedPage: failedPage,
      ),
    );
    if (code == null || _disposed) return;
    final tokens = await _oauth.exchangeCode(
      credentials,
      code.code,
      code.redirect,
      code.verifier,
    );
    if (tokens.scope case final scope?
        when !scope.split(' ').contains(googleReadScope)) {
      throw const GoogleOAuthException(
        'Allow Google Calendar read access to connect.',
      );
    }
    final profile = await _googleProfile(tokens.accessToken);
    if (_disposed) return;
    final previousClientId = _clientId;
    final previousSecret = bundled ? null : await _secure.read(key: _secretKey);
    try {
      if (!bundled) {
        await _secure.write(key: _secretKey, value: credentials.clientSecret);
        _clientId = credentials.clientId;
      }
      await _tokenStore.write(tokens);
      _usesBundledCredentials = bundled;
      _googleEmail = profile.email;
      _googleSubject = profile.subject;
      _googleCanPush = false;
      _connected = true;
      await _save();
    } catch (_) {
      _connected = _usesBundledCredentials = false;
      _googleEmail = _googleSubject = null;
      _clientId = previousClientId;
      await _tokenStore.clear();
      if (!bundled) await _secure.write(key: _secretKey, value: previousSecret);
      rethrow;
    }
    await _syncGoogle();
  });

  static Future<bool> _openBrowser(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  Future<({String email, String subject})> _googleProfile(String token) async {
    final response = await _client
        .get(
          Uri.https('openidconnect.googleapis.com', '/v1/userinfo'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(calendarRequestTimeout);
    if (response.statusCode == 200) {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final email = json['email'] as String?;
      final subject = json['sub'] as String?;
      if (email != null &&
          email.isNotEmpty &&
          subject != null &&
          subject.isNotEmpty) {
        return (email: email, subject: subject);
      }
    }
    throw const GoogleOAuthException(
      'Could not read your Google account email.',
    );
  }

  Future<T> _inBrowser<T>(
    DesktopLoopback loopback,
    Future<T> Function() action,
  ) async {
    _waiting = loopback;
    _notify();
    try {
      return await action();
    } finally {
      _waiting = null;
      _notify();
    }
  }

  void cancelConnect() => _waiting?.cancel();

  Future<void> disconnect() => _run(googleError, _disconnectGoogle);

  Future<void> _disconnectGoogle() async {
    if (!_connected) return;
    _disconnectPending = true;
    await _save();
    final tokens = await _tokenStore.read();
    if (tokens != null) await _oauth.revoke(tokens.refreshToken);
    await _tokenStore.clear();
    _connected = false;
    _usesBundledCredentials = false;
    _googleCanPush = false;
    _googleEmail = _googleSubject = null;
    _disconnectPending = false;
    _pushTarget = null;
    _calendars = [];
    _hidden.removeWhere((id) => !id.startsWith('account/'));
    _googleSyncedAt = null;
    _events.removeWhere((key, _) => key.startsWith('google/'));
    // Keep this device's mappings for a later reconnection to the same calendar.
    await _save();
    await _saveCache();
  }

  Future<void> setCalendarVisible(String id, bool visible) =>
      _run(googleError, () async {
        if (visible) {
          _hidden.remove(id);
        } else {
          _hidden.add(id);
        }
        await _save();
        if (visible && !_disconnectPending) await _syncGoogle();
      });

  Future<void> setPushTarget(
    String? id, {
    String successPage = 'Authorization received. You can return to Markbit.',
    String failedPage =
        'Authorization could not be completed. Return to Markbit.',
    Future<bool> Function(Uri)? openBrowser,
  }) => _run(googleError, () async {
    if (_disconnectPending || !_connected) return;
    if (id != null && !_calendars.any((cal) => cal.id == id && cal.writable)) {
      return;
    }
    if (id != null && !_googleCanPush) {
      final credentials = await _credentials();
      final loopback = GoogleLoopback();
      final code = await _inBrowser(
        loopback,
        () => loopback.authorize(
          credentials,
          openBrowser ?? _openBrowser,
          successPage: successPage,
          failedPage: failedPage,
          pushTasks: true,
          loginHint: _googleEmail,
        ),
      );
      if (code == null || _disposed) return;
      final tokens = await _oauth.exchangeCode(
        credentials,
        code.code,
        code.redirect,
        code.verifier,
      );
      final profile = await _googleProfile(tokens.accessToken);
      if (profile.subject != _googleSubject) {
        throw const GoogleOAuthException(
          'Select the Google account already connected to Markbit.',
        );
      }
      if (tokens.scope case final scope?
          when !scope.split(' ').toSet().containsAll([
            googleReadScope,
            googleEventsScope,
          ])) {
        throw const GoogleOAuthException(
          'Allow Google Calendar event access to push tasks.',
        );
      }
      if (_disposed) return;
      await _tokenStore.write(tokens);
      _googleCanPush = true;
    }
    _pushTarget = id;
    await _save();
    if (id != null) await _syncGoogle();
  });

  Future<void> connectMicrosoft({
    required String successPage,
    required String failedPage,
    Future<bool> Function(Uri)? openBrowser,
  }) => _run(CalendarAccountKind.outlook.name, () async {
    const kind = CalendarAccountKind.outlook;
    if (_accounts.containsKey(kind) || microsoftClientId.isEmpty) return;
    final loopback = DesktopLoopback();
    final code = await _inBrowser(
      loopback,
      () => loopback.receive(
        (redirect, state, verifier) => microsoftAuthorizationUrl(
          clientId: microsoftClientId,
          redirect: redirect,
          state: state,
          verifier: verifier,
        ),
        openBrowser ?? _openBrowser,
        successPage: successPage,
        failedPage: failedPage,
        host: 'localhost',
        path: '/',
      ),
    );
    if (code == null || _disposed) return;
    final oauth = _microsoft;
    final tokens = await oauth.exchangeCode(
      code.code,
      code.redirect,
      code.verifier,
    );
    final api = MicrosoftCalendarApi(
      _client,
      oauth,
      initialAccessToken: tokens.accessToken,
    );
    final label = await api.account();
    final calendars = await api.calendars();
    if (_disposed) return;
    await _saveNewAccount(
      kind,
      ConnectedCalendarAccount(label, calendars),
      () => oauth.store.write(tokens),
    );
    await _syncAccount(kind);
  });

  Future<void> connectCalDav(
    CalendarAccountKind kind,
    Uri uri,
    String username,
    String password,
  ) => _run(kind.name, () async {
    if (kind == CalendarAccountKind.outlook || _accounts.containsKey(kind)) {
      return;
    }
    final endpoint = kind == CalendarAccountKind.iCloud
        ? iCloudCalDavEndpoint
        : uri;
    final label = username.trim();
    final api = CalDavApi(_client, endpoint, label, password);
    final calendars = await api.calendars();
    if (_disposed) return;
    await _saveNewAccount(
      kind,
      ConnectedCalendarAccount(label, calendars, endpoint: endpoint),
      () => _secure.write(key: _accountCredentialKey(kind), value: password),
    );
    await _syncAccount(kind);
  });

  Future<void> _saveNewAccount(
    CalendarAccountKind kind,
    ConnectedCalendarAccount account,
    Future<void> Function() saveCredential,
  ) async {
    await saveCredential();
    _accounts[kind] = account;
    try {
      await _save();
    } catch (_) {
      _accounts.remove(kind);
      await _secure.delete(key: _accountCredentialKey(kind));
      rethrow;
    }
  }

  bool isAccountCalendarVisible(CalendarAccountKind kind, String id) =>
      isVisible(_accountKey(kind, id));

  Future<void> setAccountCalendarVisible(
    CalendarAccountKind kind,
    String id,
    bool visible,
  ) => _run(kind.name, () async {
    final key = _accountKey(kind, id);
    if (visible) {
      _hidden.remove(key);
    } else {
      _hidden.add(key);
    }
    await _save();
    if (visible) await _syncAccount(kind);
  });

  Future<void> syncAccount(CalendarAccountKind kind) =>
      _run(kind.name, () => _syncAccount(kind));

  Future<void> disconnectAccount(CalendarAccountKind kind) =>
      _run(kind.name, () async {
        await _secure.delete(key: _accountCredentialKey(kind));
        _accounts.remove(kind);
        final prefix = _accountKey(kind, '');
        _hidden.removeWhere((key) => key.startsWith(prefix));
        _lastSync.remove(kind.name);
        _events.removeWhere((key, _) => key.startsWith(prefix));
        await _save();
        await _saveCache();
      });

  Future<void> _syncAccount(CalendarAccountKind kind) async {
    final account = _accounts[kind];
    if (account == null || _disposed) return;
    final CalendarAccountApi api;
    if (kind == CalendarAccountKind.outlook) {
      api = MicrosoftCalendarApi(_client, _microsoft);
    } else {
      final password = await _secure.read(key: _accountCredentialKey(kind));
      if (password == null || account.endpoint == null) {
        throw const CalendarConnectionException(
          'Connect your CalDAV account again.',
        );
      }
      api = CalDavApi(_client, account.endpoint!, account.label, password);
    }
    final calendars = await api.calendars();
    var failed = false;
    for (final calendar in calendars) {
      if (_disposed) return;
      final key = _accountKey(kind, calendar.id);
      if (!isVisible(key)) continue;
      try {
        _events[key] = await _fetch(key, AccountCalendarSource(calendar, api));
      } on Exception {
        failed = true;
      }
    }
    final keys = calendars
        .map((calendar) => _accountKey(kind, calendar.id))
        .toSet();
    final prefix = _accountKey(kind, '');
    _events.removeWhere(
      (key, _) => key.startsWith(prefix) && !keys.contains(key),
    );
    if (!failed) _lastSync[kind.name] = _now();
    _accounts[kind] = ConnectedCalendarAccount(
      account.label,
      calendars,
      endpoint: account.endpoint,
    );
    await _save();
    await _saveCache();
    if (failed) {
      throw const CalendarConnectionException(
        'Some account calendars could not sync.',
      );
    }
  }

  Future<bool> addSubscription(
    String name,
    Uri url,
    int color, {
    IcalProvider? provider,
    String? replaceId,
  }) async {
    var added = false;
    await _run(feedError, () async {
      final old = replaceId == null
          ? null
          : _subscriptions.firstWhere((e) => e.id == replaceId);
      final s = IcalSubscription(
        'ical/${oauthRandomString()}',
        name.trim(),
        url,
        color,
        provider: provider,
      );
      final events = await _fetch(s.id, IcalSource(s, _client));
      await _secure.write(key: _feedKey(s.id), value: url.toString());
      _subscriptions.add(s);
      if (old != null) _subscriptions.remove(old);
      _lastSync[s.id] = _now();
      try {
        await _save();
      } catch (_) {
        _subscriptions.remove(s);
        _lastSync.remove(s.id);
        if (old != null) _subscriptions.add(old);
        await _secure.delete(key: _feedKey(s.id));
        rethrow;
      }
      _events[s.id] = events;
      added = true;
      if (old != null) {
        _events.remove(old.id);
        _errors.remove(old.id);
        _lastSync.remove(old.id);
        await _secure.delete(key: _feedKey(old.id));
      }
      await _saveCache();
    });
    return added;
  }

  Future<void> removeSubscription(String id) => _run(id, () async {
    final s = _subscriptions.firstWhere((e) => e.id == id);
    await _secure.delete(key: _feedKey(s.id));
    _legacyUrls.remove(id);
    _subscriptions.remove(s);
    _lastSync.remove(id);
    _events.remove(id);
    await _save();
    await _saveCache();
  });

  Future<void> retrySubscription(String id) => _run(id, () async {
    final s = _subscriptions.where((s) => s.id == id).firstOrNull;
    if (s == null) {
      await _save();
    } else {
      await _syncIcal(s);
      await _save();
    }
    await _saveCache();
  });

  Future<void> syncGoogle() =>
      _disconnectPending ? disconnect() : _run(googleError, _syncGoogle);

  Future<void> syncNow({bool navigation = false}) =>
      _run(googleError, () async {
        if (_legacyUrls.isNotEmpty) await _save();
        if (_connected) {
          try {
            if (_disconnectPending) {
              await _disconnectGoogle();
            } else {
              await _syncGoogle(push: !navigation);
            }
          } on GoogleOAuthException catch (e) {
            _errors[googleError] = e.message;
          } catch (_) {
            _errors[googleError] = 'Google Calendar could not sync.';
          }
        }
        for (final s in _subscriptions) {
          if (_disposed) return;
          try {
            await _syncIcal(s);
            _errors.remove(s.id);
          } catch (_) {
            _errors[s.id] = 'Could not sync the calendar feed.';
          }
        }
        for (final kind in _accounts.keys.toList()) {
          if (_disposed) return;
          try {
            await _syncAccount(kind);
            _errors.remove(kind.name);
          } on CalendarConnectionException catch (error) {
            _errors[kind.name] = error.message;
          } catch (_) {
            _errors[kind.name] = 'Some account calendars could not sync.';
          }
        }
        if (_subscriptions.isNotEmpty) {
          await _save();
          await _saveCache();
        }
      });

  Future<void> _syncIcal(IcalSubscription s) async {
    if (_legacyUrls.isNotEmpty) await _save();
    final url = IcalSubscription.feedUri(
      await _secure.read(key: _feedKey(s.id)) ?? '',
    );
    if (url == null) throw StateError('Missing calendar address');
    final source = IcalSource(
      IcalSubscription(s.id, s.name, url, s.color, provider: s.provider),
      _client,
    );
    _events[s.id] = await _fetch(s.id, source);
    _lastSync[s.id] = _now();
  }

  Future<void> _syncGoogle({bool push = true}) async {
    if (!_connected || _disconnectPending || _disposed) return;
    final api = GoogleCalendarApi(_client, _oauth, await _credentials());
    _calendars = await api.calendars();
    final target = push ? _pushTarget : null;
    var failed = false;
    if (target != null) {
      if (!_calendars.any((c) => c.id == target && c.writable)) {
        failed = true;
      } else {
        try {
          await _push(api, target);
        } catch (_) {
          failed = true;
        }
      }
    }
    for (final calendar in _calendars) {
      if (_disposed) return;
      if (!isVisible(calendar.id)) continue;
      try {
        final source = GoogleCalendarSource(calendar, api);
        _events[_googleKey(source.id)] = await _fetch(
          _googleKey(source.id),
          source,
        );
      } catch (_) {
        failed = true;
      }
    }
    _events.removeWhere(
      (key, _) =>
          key.startsWith('google/') &&
          !_calendars.any((c) => _googleKey(c.id) == key),
    );
    if (!failed) _googleSyncedAt = _now();
    await _save();
    await _saveCache();
    if (failed) {
      throw const GoogleOAuthException(
        'Some Google calendars or tasks could not sync.',
      );
    }
  }

  Future<void> _push(GoogleCalendarApi api, String target) async {
    if (_disposed) return;
    final mapped = _mapping.putIfAbsent(target, () => {});
    final diff = taskPushDiff(_tasks(), mapped);
    for (final event in diff.upserts) {
      if (_disposed) return;
      final previous = mapped[event.key];
      // A new mapping needs a new ID even when a task was pushed and deleted
      // before. Google can retain a tombstone for its previous event ID.
      final id =
          previous?.eventId ?? taskEventId(oauthRandomString(), event.key);
      if (previous == null) {
        mapped[event.key] = TaskEventMapping(id, null);
        try {
          await _save();
        } catch (_) {
          mapped.remove(event.key);
          rethrow;
        }
      }
      await api.upsertTask(
        target,
        event,
        eventId: id,
        previouslyMapped: previous != null,
      );
      mapped[event.key] = TaskEventMapping(id, event.fingerprint);
      try {
        await _save();
      } catch (_) {
        mapped[event.key] = previous ?? TaskEventMapping(id, null);
        rethrow;
      }
    }
    for (final key in diff.deletes) {
      if (_disposed) return;
      final previous = mapped[key]!;
      await api.deleteTask(target, previous.eventId);
      mapped.remove(key);
      try {
        await _save();
      } catch (_) {
        mapped[key] = previous;
        rethrow;
      }
    }
  }

  /// Data reset clears local authorization and prevents the timer from
  /// writing preferences again while the application restarts.
  Future<void> clearForDataReset() async {
    _suspended = true;
    _updateTimer();
    cancelConnect();
    await _active?.future;
    for (final s in _subscriptions) {
      await _secure.delete(key: _feedKey(s.id));
    }
    if (_connected) {
      await _tokenStore.clear();
    }
    if (_connected || _clientId.isNotEmpty) {
      await _secure.delete(key: _secretKey);
    }
    for (final kind in _accounts.keys) {
      await _secure.delete(key: _accountCredentialKey(kind));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _navigation?.cancel();
    _timer?.cancel();
    cancelConnect();
    super.dispose();
  }
}
