import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'mcp_client.dart';

const _approved =
    'This server only allows approved apps. Try a personal access token if the server supports one.';
const _discoveryFailed =
    'OAuth discovery failed. Check the connector URL or try a personal access token.';
typedef OpenMcpBrowser = Future<bool> Function(Uri uri);

class McpOAuthMetadata {
  const McpOAuthMetadata(
    this.resource,
    this.issuer,
    this.authorization,
    this.token,
    this.registration,
    this.scope,
    this.issuerInResponse,
    this.supportsRefresh,
  );
  final Uri resource;
  final String issuer;
  final Uri authorization;
  final Uri token;
  final Uri? registration;
  final String? scope;
  final bool issuerInResponse;
  final bool supportsRefresh;
}

class McpRegistration {
  const McpRegistration(this.clientId, this.issuer, this.redirect);
  factory McpRegistration.fromJson(Map json) => McpRegistration(
    json['id'] as String,
    json['issuer'] as String,
    Uri.parse(json['redirect'] as String),
  );
  final String clientId;
  final String issuer;
  final Uri redirect;
  Map<String, dynamic> toJson() => {
    'id': clientId,
    'issuer': issuer,
    'redirect': redirect.toString(),
  };
}

class McpTokens {
  const McpTokens(
    this.access,
    this.tokenEndpoint,
    this.resource,
    this.refresh,
    this.expiration,
  );
  factory McpTokens.fromJson(Map json) => McpTokens(
    json['access'] as String,
    Uri.parse(json['tokenEndpoint'] as String),
    Uri.parse(json['resource'] as String),
    json['refresh'] as String?,
    DateTime.tryParse(json['expiration'] as String? ?? ''),
  );
  final String access;
  final Uri tokenEndpoint;
  final Uri resource;
  final String? refresh;
  final DateTime? expiration;

  bool get expiring =>
      expiration?.isBefore(DateTime.now().add(const Duration(seconds: 30))) ??
      false;

  Map<String, dynamic> toJson() => {
    'access': access,
    'tokenEndpoint': tokenEndpoint.toString(),
    'resource': resource.toString(),
    'refresh': refresh,
    'expiration': expiration?.toIso8601String(),
  };
}

class McpOAuth {
  McpOAuth({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  HttpServer? _callback;
  Completer<String>? _code;
  bool _closed = false;

  void close() {
    _closed = true;
    _client.close();
    unawaited(_callback?.close(force: true));
    final code = _code;
    if (code != null && !code.isCompleted) code.complete('');
  }

  static String? bearerParameter(String? challenge, String parameter) {
    if (challenge == null) return null;
    final bearer = RegExp(
      r'(?:^|,\s*)Bearer\s+',
      caseSensitive: false,
    ).firstMatch(challenge);
    if (bearer == null) return null;
    final parameters = RegExp(
      r'([A-Za-z_][\w-]*)\s*=\s*(?:"((?:[^"\\]|\\.)*)"|([^,\s]+))',
    );
    var remaining = challenge.substring(bearer.end);
    while (remaining.isNotEmpty) {
      final match = parameters.matchAsPrefix(remaining);
      if (match == null) return null;
      if (match[1]!.toLowerCase() == parameter) {
        return match[2]?.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!) ??
            match[3];
      }
      remaining = remaining.substring(match.end).trimLeft();
      if (!remaining.startsWith(',')) return null;
      remaining = remaining.substring(1).trimLeft();
    }
    return null;
  }

  Future<McpOAuthMetadata> discover(Uri endpoint, String? challenge) async {
    final metadataUrl = bearerParameter(challenge, 'resource_metadata');
    final resourcePath = endpoint.path == '/' ? '' : endpoint.path;
    Uri wellKnown(String path) => Uri(
      scheme: endpoint.scheme,
      host: endpoint.host,
      port: endpoint.hasPort ? endpoint.port : null,
      path: path,
    );
    final locations = <Uri>{
      if (metadataUrl != null) _discoveredUrl(metadataUrl, endpoint),
      wellKnown('/.well-known/oauth-protected-resource$resourcePath'),
      wellKnown('/.well-known/oauth-protected-resource'),
    };
    for (final location in locations) {
      final protected = await _document(location);
      final servers = protected?['authorization_servers'];
      final rawResource = protected?['resource'];
      if (servers is! List || rawResource is! String) continue;
      final resource = _discoveredUrl(rawResource, endpoint);
      if (_canonicalResource(resource) != _canonicalResource(endpoint)) {
        continue;
      }
      for (final issuer in servers.whereType<String>()) {
        final server = _discoveredUrl(issuer, endpoint);
        if (server.hasQuery) continue;
        final path = server.path.replaceFirst(RegExp(r'/$'), '');
        final discovery = {
          server.replace(path: '/.well-known/oauth-authorization-server$path'),
          server.replace(path: '/.well-known/openid-configuration$path'),
          server.replace(path: '$path/.well-known/openid-configuration'),
        };
        for (final url in discovery) {
          final metadata = await _document(url);
          if (metadata == null || metadata['issuer'] != issuer) continue;
          final algorithms = metadata['code_challenge_methods_supported'];
          if (algorithms is! List || !algorithms.contains('S256')) {
            throw const McpException(
              'The authorization server does not advertise PKCE S256.',
            );
          }
          final registration = metadata['registration_endpoint'];
          final authorization = metadata['authorization_endpoint'];
          final token = metadata['token_endpoint'];
          if (authorization is! String || token is! String) continue;
          final scopes = protected?['scopes_supported'];
          final grants = metadata['grant_types_supported'];
          return McpOAuthMetadata(
            resource,
            issuer,
            _discoveredUrl(authorization, endpoint),
            _discoveredUrl(token, endpoint),
            registration is String
                ? _discoveredUrl(registration, endpoint)
                : null,
            bearerParameter(challenge, 'scope') ??
                (scopes is List ? scopes.whereType<String>().join(' ') : null),
            metadata['authorization_response_iss_parameter_supported'] == true,
            grants is! List || grants.contains('refresh_token'),
          );
        }
      }
    }
    throw const McpException(_discoveryFailed);
  }

  static Uri _discoveredUrl(String value, Uri endpoint) {
    final uri = mcpUrl(value);
    if (uri.scheme != 'https' &&
        (endpoint.scheme != 'http' || endpoint.host != uri.host)) {
      throw const McpException('The authorization server must use HTTPS.');
    }
    return uri;
  }

  static String _canonicalResource(Uri url) {
    final value = url.toString();
    return value.endsWith('/') && url.path == '/' && !url.hasQuery
        ? value.substring(0, value.length - 1)
        : value;
  }

  Future<McpTokens> authorize(
    McpOAuthMetadata metadata,
    OpenMcpBrowser openBrowser, {
    McpRegistration? cached,
    required Future<void> Function(McpRegistration) saveRegistration,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final registrationUrl = metadata.registration;
    if (registrationUrl == null) throw const McpException(_approved);
    final usable =
        cached != null &&
        cached.issuer == metadata.issuer &&
        cached.redirect.scheme == 'http' &&
        cached.redirect.host == '127.0.0.1' &&
        cached.redirect.path == '/callback' &&
        cached.redirect.hasPort;
    HttpServer server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        usable ? cached.redirect.port : 0,
      );
    } on SocketException {
      if (!usable) rethrow;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    _callback = server;
    try {
      if (_closed) throw const McpException('Connector sign-in was cancelled.');
      final redirect = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.port,
        path: '/callback',
      );
      var registration = usable && cached.redirect == redirect ? cached : null;
      if (registration == null) {
        final response = await _request(
          'POST',
          registrationUrl,
          json: {
            'client_name': 'Markbit',
            'application_type': 'native',
            'redirect_uris': [redirect.toString()],
            'token_endpoint_auth_method': 'none',
            'grant_types': [
              'authorization_code',
              if (metadata.supportsRefresh) 'refresh_token',
            ],
            'response_types': ['code'],
          },
        );
        final clientId = response.data?['client_id'];
        final authMethod = response.data?['token_endpoint_auth_method'];
        if (response.status >= 500 || response.status == 429) {
          throw const McpException(
            'The authorization server could not register Markbit. Try again later.',
          );
        }
        if (response.status >= 300 ||
            clientId is! String ||
            clientId.isEmpty ||
            (authMethod != null && authMethod != 'none')) {
          throw const McpException(_approved);
        }
        registration = McpRegistration(clientId, metadata.issuer, redirect);
        await saveRegistration(registration);
      }
      final verifier = _random();
      final state = _random();
      final code = Completer<String>();
      _code = code;
      final authorization = metadata.authorization.replace(
        queryParameters: {
          ...metadata.authorization.queryParameters,
          'response_type': 'code',
          'client_id': registration.clientId,
          'redirect_uri': redirect.toString(),
          'code_challenge': _base64(
            sha256.convert(ascii.encode(verifier)).bytes,
          ),
          'code_challenge_method': 'S256',
          'state': state,
          'resource': metadata.resource.toString(),
          if (metadata.scope case final scope? when scope.isNotEmpty)
            'scope': scope,
        },
      );
      server.listen((request) async {
        final query = request.uri.queryParametersAll;
        final valid =
            request.method == 'GET' &&
            request.headers.value(HttpHeaders.hostHeader) ==
                redirect.authority &&
            request.uri.path == '/callback' &&
            query['state']?.length == 1 &&
            query['state']!.single == state &&
            (query['iss'] == null
                ? !metadata.issuerInResponse
                : query['iss']!.length == 1 &&
                      query['iss']!.single == metadata.issuer) &&
            !code.isCompleted;
        final values = query['code'];
        final value =
            valid && values?.length == 1 && !query.containsKey('error')
            ? values!.single
            : '';
        request.response
          ..statusCode = valid ? 200 : 400
          ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
          ..headers.set('Referrer-Policy', 'no-referrer')
          ..headers.contentType = ContentType.text
          ..write(
            valid ? 'Return to Markbit to continue.' : 'Invalid callback.',
          );
        if (valid) code.complete(value);
        try {
          await request.response.close();
        } on IOException {
          // The browser may have closed its connection already.
        }
      });
      if (_closed || !await openBrowser(authorization)) {
        throw const McpException(
          'Could not open the browser for connector sign-in.',
        );
      }
      final authorizationCode = await code.future.timeout(
        timeout,
        onTimeout: () =>
            throw const McpException('Connector sign-in timed out.'),
      );
      if (authorizationCode.isEmpty) {
        throw const McpException('Connector sign-in was cancelled.');
      }
      return await _exchange(metadata.token, metadata.resource, {
        'grant_type': 'authorization_code',
        'client_id': registration.clientId,
        'code': authorizationCode,
        'redirect_uri': redirect.toString(),
        'code_verifier': verifier,
      });
    } finally {
      _code = null;
      _callback = null;
      await server.close(force: true);
    }
  }

  Future<McpTokens> refresh(McpTokens tokens, McpRegistration registration) {
    if (tokens.refresh == null) {
      throw const McpException(
        'Your connector session expired. Disconnect and sign in again.',
      );
    }
    return _exchange(tokens.tokenEndpoint, tokens.resource, {
      'grant_type': 'refresh_token',
      'client_id': registration.clientId,
      'refresh_token': tokens.refresh!,
    }, previousRefresh: tokens.refresh);
  }

  Future<McpTokens> _exchange(
    Uri endpoint,
    Uri resource,
    Map<String, String> fields, {
    String? previousRefresh,
  }) async {
    final response = await _request(
      'POST',
      endpoint,
      form: {...fields, 'resource': resource.toString()},
    );
    final data = response.data;
    final access = data?['access_token'];
    final type = data?['token_type'];
    if (response.status >= 300 ||
        access is! String ||
        access.isEmpty ||
        type is! String ||
        type.toLowerCase() != 'bearer') {
      throw const McpException(
        'The authorization server rejected the token request. Sign in again.',
      );
    }
    final seconds = data?['expires_in'];
    return McpTokens(
      access,
      endpoint,
      resource,
      data?['refresh_token'] as String? ?? previousRefresh,
      seconds is num
          ? DateTime.now().add(Duration(seconds: seconds.toInt()))
          : null,
    );
  }

  Future<Map<String, dynamic>?> _document(Uri url) async {
    try {
      final result = await _request('GET', url);
      return result.status == 200 ? result.data : null;
    } on Exception {
      return null;
    }
  }

  Future<({int status, Map<String, dynamic>? data})> _request(
    String method,
    Uri url, {
    Map<String, dynamic>? json,
    Map<String, String>? form,
  }) async {
    final request = http.Request(method, url)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    if (json != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(json);
    }
    if (form != null) request.bodyFields = form;
    const timeout = Duration(seconds: 12);
    final response = await _client.send(request).timeout(timeout);
    final body = BytesBuilder(copy: false);
    await for (final bytes in response.stream.timeout(timeout)) {
      if (body.length + bytes.length > 1024 * 1024) {
        throw const McpException('The authorization response is too large.');
      }
      body.add(bytes);
    }
    try {
      final data = jsonDecode(utf8.decode(body.takeBytes()));
      return (
        status: response.statusCode,
        data: data is Map<String, dynamic> ? data : null,
      );
    } on FormatException {
      return (status: response.statusCode, data: null);
    }
  }

  static String _base64(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');

  static String _random() {
    final random = Random.secure();
    return _base64(List.generate(32, (_) => random.nextInt(256)));
  }
}
