import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/ai/ai_client.dart';
import 'google_oauth.dart' show oauthRandomString, pkceChallenge;

Uri openRouterAuthorizationUrl({
  required Uri callback,
  required String verifier,
  required String state,
}) => Uri.https('openrouter.ai', '/auth', {
  'callback_url': callback.toString(),
  'code_challenge': pkceChallenge(verifier),
  'code_challenge_method': 'S256',
  'state': state,
});

class OpenRouterOAuth {
  OpenRouterOAuth(this.client, {this.timeout = const Duration(minutes: 3)});

  final http.Client client;
  final Duration timeout;
  final _cancelled = Completer<void>();

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  Future<String> exchange(String code, String verifier) async {
    final response = await client
        .post(
          Uri.https('openrouter.ai', '/api/v1/auth/keys'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'code': code,
            'code_verifier': verifier,
            'code_challenge_method': 'S256',
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw AiException(
        'OpenRouter could not exchange the authorization code.',
      );
    }
    final body = jsonDecode(response.body);
    final key = body is Map ? body['key'] : null;
    if (key is! String || key.trim().isEmpty) {
      throw AiException('OpenRouter did not return an API key.');
    }
    return key;
  }

  Future<String?> authorize(
    Future<bool> Function(Uri) launch, {
    required String successPage,
    required String failedPage,
  }) async {
    final verifier = oauthRandomString();
    final state = oauthRandomString();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final callback = Uri(
      scheme: 'http',
      host: 'localhost',
      port: server.port,
      path: '/callback',
    );
    final received = Completer<String>();
    server.listen((request) async {
      final query = request.uri.queryParameters;
      final code = query['code'];
      final valid =
          code != null &&
          code.isNotEmpty &&
          request.method == 'GET' &&
          request.uri.path == callback.path &&
          query['state'] == state &&
          !_cancelled.isCompleted &&
          !received.isCompleted;
      final response = request.response
        ..statusCode = valid ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..write(valid ? successPage : failedPage);
      if (valid) received.complete(code);
      try {
        await response.close();
      } on IOException {
        // The callback was received even if the browser closes the tab.
      }
    });
    try {
      final code =
          await Future.any([
            _cancelled.future.then<String?>((_) => null),
            () async {
              if (_cancelled.isCompleted) return null;
              final url = openRouterAuthorizationUrl(
                callback: callback,
                verifier: verifier,
                state: state,
              );
              if (!await launch(url)) {
                throw AiException('Could not open the browser.');
              }
              return received.future;
            }(),
          ]).timeout(
            timeout,
            onTimeout: () => throw AiException('OpenRouter sign-in timed out.'),
          );
      if (code == null || _cancelled.isCompleted) return null;
      final key = await exchange(code, verifier);
      return _cancelled.isCompleted ? null : key;
    } finally {
      await server.close(force: true);
    }
  }
}

/// OpenRouter's models endpoint is public. Check the key separately.
Future<void> checkOpenRouterKey(http.Client client, String key) async {
  final response = await client
      .get(
        Uri.https('openrouter.ai', '/api/v1/key'),
        headers: {'Authorization': 'Bearer $key'},
      )
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) {
    throw AiException('OpenRouter could not verify the API key.');
  }
}
