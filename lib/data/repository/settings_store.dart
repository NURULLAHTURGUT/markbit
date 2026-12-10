import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/app_settings.dart';

/// Persists [AppSettings] and secrets.
///
/// Secrets live behind their own methods so the backing store can later be
/// swapped for the OS keychain (e.g. `flutter_secure_storage`) without
/// touching any caller.
class SettingsStore {
  SettingsStore(this._prefs, {FlutterSecureStorage? secure})
    : _secure = secure ?? const FlutterSecureStorage();

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;
  final Map<String, String> _secrets = {};
  final Map<String, String> _aiKeys = {};
  static String endpointKey(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return url.trim();
    return uri
        .replace(
          scheme: uri.scheme.toLowerCase(),
          host: uri.host.toLowerCase(),
          path: uri.path.replaceAll(RegExp(r'/+$'), ''),
        )
        .removeFragment()
        .toString();
  }

  Future<void> _tail = Future.value();

  /// Remove legacy plaintext only after the secure write has succeeded.
  Future<void> initialize() async {
    await _migrateLiveMode();
    final map = await _secure.read(key: _aiKeysKey);
    if (map != null) {
      // A damaged entry must not keep the app from starting; the keys can
      // be entered again in Settings.
      try {
        _aiKeys.addAll({
          for (final MapEntry(:key, :value) in (jsonDecode(map) as Map).entries)
            if (key is String && value is String) key: value,
        });
      } on Object {
        // Unreadable; start without stored keys.
      }
    }
    final old =
        await _secure.read(key: _aiKeyKey) ?? _prefs.getString(_aiKeyKey);
    if (old != null) {
      _aiKeys.putIfAbsent(endpointKey(load().aiBaseUrl), () => old);
      await _secure.write(key: _aiKeysKey, value: jsonEncode(_aiKeys));
      await _secure.delete(key: _aiKeyKey);
      if (_prefs.containsKey(_aiKeyKey) && !await _prefs.remove(_aiKeyKey)) {
        throw StateError('Could not remove the legacy API key');
      }
    }
    for (final key in [_remoteKeyKey]) {
      final stored = await _secure.read(key: key);
      final legacy = _prefs.getString(key);
      final value = stored ?? legacy ?? '';
      if (stored == null && legacy != null) {
        await _secure.write(key: key, value: value);
      }
      if (legacy != null && !await _prefs.remove(key)) {
        throw StateError('Could not remove the legacy API key');
      }
      _secrets[key] = value;
    }
  }

  Future<void> _setSecret(String key, String value) {
    _secrets[key] = value;
    final task = _tail.then(
      (_) => value.isEmpty
          ? _secure.delete(key: key)
          : _secure.write(key: key, value: value),
    );
    _tail = task.catchError((Object _) {});
    return task;
  }

  static const _settingsKey = 'settings_v1';
  static const _aiKeysKey = 'secret_ai_keys_v2';
  static const _aiKeyKey = 'secret_ai_api_key';
  static const _remoteKeyKey = 'secret_remote_exec_key';

  /// Whether settings were ever saved (false on a first launch).
  bool get hasSaved => _prefs.containsKey(_settingsKey);

  AppSettings load() {
    final raw = _prefs.getString(_settingsKey);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> _migrateLiveMode() async {
    final raw = _prefs.getString(_settingsKey);
    if (raw == null) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['liveModeMigrated'] == true) {
      return;
    }
    decoded['defaultViewMode'] = ViewMode.live.name;
    decoded['liveModeMigrated'] = true;
    if (!await _prefs.setString(_settingsKey, jsonEncode(decoded))) {
      throw StateError('Could not migrate the editor view');
    }
  }

  Future<void> save(AppSettings s) async {
    if (!await _prefs.setString(_settingsKey, jsonEncode(s.toJson()))) {
      throw StateError('Could not save settings');
    }
  }

  String get aiApiKey => aiApiKeyFor(load().aiBaseUrl);
  String aiApiKeyFor(String baseUrl) => _aiKeys[endpointKey(baseUrl)] ?? '';
  Future<void> setAiApiKey(String v, {String? baseUrl}) {
    final id = endpointKey(baseUrl ?? load().aiBaseUrl);
    final task = _tail.then((_) async {
      final keys = Map.of(_aiKeys);
      if (v.isEmpty) {
        keys.remove(id);
      } else {
        keys[id] = v;
      }
      await _secure.write(key: _aiKeysKey, value: jsonEncode(keys));
      _aiKeys
        ..clear()
        ..addAll(keys);
    });
    _tail = task.catchError((Object _) {});
    return task;
  }

  String? aiConnectionMethodFor(String baseUrl) =>
      _prefs.getString('ai_method:${endpointKey(baseUrl)}');

  Future<void> setAiConnectionMethod(String baseUrl, String method) async {
    if (!await _prefs.setString('ai_method:${endpointKey(baseUrl)}', method)) {
      throw StateError('Could not save provider connection');
    }
  }

  Future<void> clearAiConnectionMethod(String baseUrl) async {
    if (!await _prefs.remove('ai_method:${endpointKey(baseUrl)}')) {
      throw StateError('Could not clear provider connection');
    }
  }

  String get lastCustomAiEndpoint =>
      _prefs.getString('ai_custom_endpoint') ?? '';

  Future<void> setLastCustomAiEndpoint(String endpoint) async {
    if (!await _prefs.setString('ai_custom_endpoint', endpoint)) {
      throw StateError('Could not save custom provider endpoint');
    }
  }

  /// Models chosen per provider; an unreadable entry counts as empty.
  Map<String, dynamic> _aiModels() {
    final raw = _prefs.getString('ai_models_v1');
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // Fall through.
    }
    return {};
  }

  String aiModelFor(String baseUrl) {
    final map = _aiModels();
    final chosen = map[endpointKey(baseUrl)];
    return (chosen is String ? chosen : null) ??
        (endpointKey(load().aiBaseUrl) == endpointKey(baseUrl)
            ? load().aiModel
            : '');
  }

  Future<void> setAiModelFor(String baseUrl, String model) async {
    final map = _aiModels();
    map[endpointKey(baseUrl)] = model;
    if (!await _prefs.setString('ai_models_v1', jsonEncode(map))) {
      throw StateError('Could not save provider model');
    }
  }

  /// Removes every setting, preference and stored secret (API keys).
  Future<void> clearAll() async {
    await _tail;
    _aiKeys.clear();
    _secrets.clear();
    for (final key in [_aiKeysKey, _aiKeyKey, _remoteKeyKey]) {
      await _secure.delete(key: key);
    }
    if (!await _prefs.clear()) {
      throw StateError('Could not clear preferences');
    }
  }

  String get remoteExecKey => _secrets[_remoteKeyKey] ?? '';
  Future<void> setRemoteExecKey(String v) => _setSecret(_remoteKeyKey, v);
}
