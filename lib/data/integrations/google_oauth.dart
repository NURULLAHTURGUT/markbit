import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'calendar_source.dart';

const googleReadScope = 'https://www.googleapis.com/auth/calendar.readonly';
const googleCalendarScope = 'openid email $googleReadScope';
const googleEventsScope = 'https://www.googleapis.com/auth/calendar.events';
final _tokenUrl = Uri.https('oauth2.googleapis.com', '/token');

String oauthRandomString() {
  final random = Random.secure();
  return base64UrlEncode(
    List.generate(32, (_) => random.nextInt(256)),
  ).replaceAll('=', '');
}

String pkceChallenge(String verifier) => base64UrlEncode(
  sha256.convert(ascii.encode(verifier)).bytes,
).replaceAll('=', '');

Uri googleAuthorizationUrl({
  required String clientId,
  required Uri redirect,
  required String state,
  required String verifier,
  bool pushTasks = false,
  String? loginHint,
}) => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
  'client_id': clientId,
  'redirect_uri': redirect.toString(),
  'response_type': 'code',
  'scope': pushTasks
      ? '$googleCalendarScope $googleEventsScope'
      : googleCalendarScope,
  'access_type': 'offline',
  'prompt': loginHint == null ? 'select_account consent' : 'consent',
  'login_hint': ?loginHint,
  'state': state,
  'code_challenge': pkceChallenge(verifier),
  'code_challenge_method': 'S256',
});

class GoogleCredentials {
  const GoogleCredentials(this.clientId, this.clientSecret);
  final String clientId, clientSecret;
  Map<String, String> get fields => {
    'client_id': clientId,
    if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
  };
}

class GoogleTokens {
  const GoogleTokens(
    this.accessToken,
    this.refreshToken,
    this.expiresAt, {
    this.scope,
  });
  final String accessToken, refreshToken;
  final DateTime expiresAt;
  final String? scope;

  Map<String, Object> toJson() => {
    'access': accessToken,
    'refresh': refreshToken,
    'expires': expiresAt.toIso8601String(),
    'scope': ?scope,
  };

  factory GoogleTokens.fromJson(Map<String, dynamic> json) => GoogleTokens(
    json['access'] as String,
    json['refresh'] as String,
    DateTime.parse(json['expires'] as String),
    scope: json['scope'] as String?,
  );
}

abstract interface class GoogleTokenStore {
  Future<GoogleTokens?> read();
  Future<void> write(GoogleTokens tokens);
  Future<void> clear();
}

class SecureGoogleTokenStore implements GoogleTokenStore {
  const SecureGoogleTokenStore([
    this.secure = const FlutterSecureStorage(),
    this.key = 'calendar_google_tokens_v1',
  ]);
  final FlutterSecureStorage secure;
  final String key;

  @override
  Future<GoogleTokens?> read() async {
    final json = await secure.read(key: key);
    return json == null
        ? null
        : GoogleTokens.fromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  @override
  Future<void> write(GoogleTokens tokens) =>
      secure.write(key: key, value: jsonEncode(tokens.toJson()));

  @override
  Future<void> clear() => secure.delete(key: key);
}

class GoogleOAuthException implements Exception {
  const GoogleOAuthException(this.message);
  final String message;
}

class GoogleOAuth {
  GoogleOAuth(this.client, this.store, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final http.Client client;
  final GoogleTokenStore store;
  final DateTime Function() _now;
  Future<String>? _refreshing;

  Future<GoogleTokens> _exchange(
    Map<String, String> fields, {
    String? refreshToken,
  }) async {
    final response = await client
        .post(_tokenUrl, body: fields)
        .timeout(calendarRequestTimeout);
    if (response.statusCode != 200) {
      try {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        if (body['error'] == 'invalid_grant') {
          throw const GoogleOAuthException(
            'Google authorization expired. Disconnect and connect again.',
          );
        }
      } on FormatException {
        // The response can also be an HTML error from a proxy.
      } on TypeError {
        // A non-object response cannot identify an OAuth error.
      }
      throw const GoogleOAuthException('Google authorization failed.');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final access = json['access_token'] as String;
    final refresh = json['refresh_token'] as String? ?? refreshToken;
    if (access.isEmpty || refresh == null || refresh.isEmpty) {
      throw const GoogleOAuthException(
        'Google did not provide offline access.',
      );
    }
    final life = json['expires_in'] as num;
    return GoogleTokens(
      access,
      refresh,
      _now().add(Duration(seconds: life.toInt())),
      scope: json['scope'] as String?,
    );
  }

  Future<GoogleTokens> exchangeCode(
    GoogleCredentials credentials,
    String code,
    Uri redirect,
    String verifier,
  ) => _exchange({
    ...credentials.fields,
    'grant_type': 'authorization_code',
    'code': code,
    'redirect_uri': redirect.toString(),
    'code_verifier': verifier,
  });

  /// Pass the rejected token after a 401. If another request already refreshed
  /// it, reuse the replacement. Concurrent refresh callers share one exchange.
  Future<String> accessToken(
    GoogleCredentials credentials, {
    String? rejected,
  }) {
    final pending = _refreshing;
    if (pending != null) {
      return pending.then(
        (token) => token == rejected
            ? accessToken(credentials, rejected: rejected)
            : token,
      );
    }
    return _refreshing = _accessToken(
      credentials,
      rejected,
    ).whenComplete(() => _refreshing = null);
  }

  Future<String> _accessToken(
    GoogleCredentials credentials,
    String? rejected,
  ) async {
    final tokens = await store.read();
    if (tokens == null) {
      throw const GoogleOAuthException('Connect Google Calendar first.');
    }
    if (tokens.expiresAt.isAfter(_now().add(const Duration(minutes: 1))) &&
        tokens.accessToken != rejected) {
      return tokens.accessToken;
    }
    final refreshed = await _exchange({
      ...credentials.fields,
      'grant_type': 'refresh_token',
      'refresh_token': tokens.refreshToken,
    }, refreshToken: tokens.refreshToken);
    await store.write(refreshed);
    return refreshed.accessToken;
  }

  Future<void> revoke(String refreshToken) async {
    final response = await client
        .post(
          Uri.https('oauth2.googleapis.com', '/revoke'),
          body: {'token': refreshToken},
        )
        .timeout(calendarRequestTimeout);
    if (response.statusCode == 400) {
      try {
        if ((jsonDecode(response.body) as Map)['error'] == 'invalid_token') {
          return;
        }
      } on FormatException {
        // Other failures are retryable.
      } on TypeError {
        // Other failures are retryable.
      }
    }
    if (response.statusCode != 200) {
      throw const GoogleOAuthException('Could not revoke Google access.');
    }
  }
}

class DesktopLoopback {
  DesktopLoopback({this.timeout = const Duration(minutes: 3)});
  final Duration timeout;
  final _cancelled = Completer<void>();
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<({String code, Uri redirect, String verifier})?> receive(
    Uri Function(Uri redirect, String state, String verifier) authorizationUrl,
    Future<bool> Function(Uri) launch, {
    required String successPage,
    required String failedPage,
    String host = '127.0.0.1',
    String path = '/oauth2/callback',
  }) async {
    final state = oauthRandomString();
    final verifier = oauthRandomString();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = Uri(
      scheme: 'http',
      host: host,
      port: server.port,
      path: path,
    );
    final result = Completer<({String? code, bool denied})>();
    server.listen((request) async {
      final query = request.uri.queryParameters;
      final valid =
          request.method == 'GET' &&
          request.uri.path == redirect.path &&
          query['state'] == state;
      final code = query['code'];
      final accepted = valid && code != null && code.isNotEmpty;
      final response = request.response;
      response
        ..statusCode = accepted ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..write(accepted ? successPage : failedPage);
      try {
        await response.close();
      } catch (_) {
        // A browser can close the tab before receiving the status page.
      }
      if (valid && !result.isCompleted) {
        result.complete((code: accepted ? code : null, denied: !accepted));
      }
    });
    try {
      final answer =
          await Future.any([
            _cancelled.future.then((_) => null),
            () async {
              if (_cancelled.isCompleted) return null;
              if (!await launch(authorizationUrl(redirect, state, verifier))) {
                throw const DesktopAuthorizationException(
                  'Could not open the browser.',
                );
              }
              return result.future;
            }(),
          ]).timeout(
            timeout,
            onTimeout: () {
              throw const DesktopAuthorizationException('Sign-in timed out.');
            },
          );
      if (answer == null) return null;
      if (answer.denied) {
        throw const DesktopAuthorizationException('Sign-in was declined.');
      }
      return (code: answer.code!, redirect: redirect, verifier: verifier);
    } finally {
      await server.close(force: true);
    }
  }
}

class DesktopAuthorizationException implements Exception {
  const DesktopAuthorizationException(this.message);
  final String message;
}

class GoogleLoopback extends DesktopLoopback {
  GoogleLoopback({super.timeout});

  Future<({String code, Uri redirect, String verifier})?> authorize(
    GoogleCredentials credentials,
    Future<bool> Function(Uri) launch, {
    required String successPage,
    required String failedPage,
    bool pushTasks = false,
    String? loginHint,
  }) => receive(
    (redirect, state, verifier) => googleAuthorizationUrl(
      clientId: credentials.clientId,
      redirect: redirect,
      state: state,
      verifier: verifier,
      pushTasks: pushTasks,
      loginHint: loginHint,
    ),
    launch,
    successPage: successPage,
    failedPage: failedPage,
  );
}
