import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markbit/data/mcp/mcp_client.dart';
import 'package:markbit/data/mcp/mcp_connectors.dart';
import 'package:markbit/data/mcp/mcp_oauth.dart';
import 'package:http/http.dart' as http;

Future<Map<String, dynamic>> _read(HttpRequest request) async =>
    jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;

void _json(HttpResponse response, Map<String, dynamic> body) {
  response.headers.contentType = ContentType.json;
  response.write(jsonEncode(body));
}

Map<String, dynamic> _rpc(Map request, Map<String, dynamic> result) => {
  'jsonrpc': '2.0',
  'id': request['id'],
  'result': result,
};

Map<String, dynamic> _tool(String name, {Map<String, dynamic>? properties}) => {
  'name': name,
  'description': 'Fixture tool',
  'inputSchema': {'type': 'object', 'properties': ?properties},
  'annotations': {'readOnlyHint': name == 'lookup'},
};

void main() {
  late HttpServer server;
  late String base;
  late Uri endpoint;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    base = 'http://127.0.0.1:$port';
    endpoint = Uri.parse('$base/mcp');
    addTearDown(() => server.close(force: true));
  });

  test(
    'legacy initialize, session and version headers, cursor, SSE, and DELETE',
    () async {
      final methods = <String>[];
      server.listen((request) async {
        final response = request.response;
        expect(
          request.headers.value('authorization'),
          'Bearer local-test-token',
        );
        if (request.method == 'DELETE') {
          expect(request.headers.value('mcp-session-id'), 'fixture-session');
          methods.add('DELETE');
          response.statusCode = 204;
          await response.close();
          return;
        }
        final json = await _read(request);
        final method = json['method'] as String;
        methods.add(method);
        switch (method) {
          case 'server/discover':
            response.statusCode = 400;
          case 'initialize':
            expect((json['params'] as Map)['protocolVersion'], '2025-11-25');
            response.headers.set('Mcp-Session-Id', 'fixture-session');
            _json(response, _rpc(json, {'protocolVersion': '2025-06-18'}));
          case 'notifications/initialized':
            expect(request.headers.value('mcp-session-id'), 'fixture-session');
            expect(request.headers.value('mcp-protocol-version'), '2025-06-18');
            response.statusCode = 202;
          case 'tools/list':
            expect(request.headers.value('mcp-session-id'), 'fixture-session');
            final cursor = (json['params'] as Map?)?['cursor'];
            _json(
              response,
              _rpc(json, {
                'tools': [_tool(cursor == null ? 'lookup' : 'update')],
                if (cursor == null) 'nextCursor': 'page 2',
              }),
            );
            if (cursor != null) expect(cursor, 'page 2');
          case 'tools/call':
            expect(request.headers.value('mcp-protocol-version'), '2025-06-18');
            expect(json['params'], {
              'name': 'lookup',
              'arguments': {'query': 'hello'},
            });
            response.headers.contentType = ContentType('text', 'event-stream');
            final id = json['id'];
            response.write(
              ': keepalive\r\n\r\ndata: {"jsonrpc":"2.0","method":"notifications/progress"}\r\n\r\n',
            );
            response.write(
              'data: {"jsonrpc":"2.0","id":$id,\r\ndata: "result":{"content":[{"type":"text","text":"found"}]}}\r\n\r\n',
            );
        }
        await response.close();
      });
      final client = McpClient(endpoint, token: 'local-test-token');
      addTearDown(client.close);
      final tools = await client.listTools();
      expect(tools.map((tool) => tool.name), ['lookup', 'update']);
      expect(tools.map((tool) => tool.readOnly), [true, false]);
      expect((await client.call(tools.first, {'query': 'hello'}))['content'], [
        {'type': 'text', 'text': 'found'},
      ]);
      await client.endSession();
      expect(methods, [
        'server/discover',
        'initialize',
        'notifications/initialized',
        'tools/list',
        'tools/list',
        'tools/call',
        'DELETE',
      ]);
    },
  );

  test(
    'refresh, reconnect and activity preserve only valid grants and never store payloads',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      var changed = false;
      var failure = false;
      server.listen((request) async {
        final json = await _read(request);
        if (failure) {
          request.response.statusCode = 503;
        } else {
          final result = switch (json['method']) {
            'tools/list' => {
              'tools': [
                _tool('lookup'),
                _tool(
                  'update',
                  properties: changed
                      ? {
                          'newField': {'type': 'string'},
                        }
                      : null,
                ),
                _tool('off'),
              ],
            },
            'tools/call' => {
              'content': [
                {'type': 'text', 'text': 'private-result'},
              ],
            },
            _ => <String, dynamic>{},
          };
          _json(request.response, _rpc(json, result));
        }
        await request.response.close();
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final controller = c.read(mcpProvider.notifier);
      final s = McpServer.custom(endpoint);
      McpConnection current() =>
          c.read(mcpProvider).requireValue.connections[s.id]!;
      Future<void> connect(String token) => controller.connect(
        s,
        bearer: token,
        reconnect: true,
        openBrowser: (_) async => false,
        operation: McpOperation(),
      );
      await connect('original');
      final initial = current();
      await controller.setLabel(initial, 'Work');
      await controller.alwaysAllow(initial, 'lookup');
      await controller.alwaysAllow(initial, 'update');
      await controller.enable(s.id, 'off', false);
      changed = true;
      await controller.refreshTools(initial, McpOperation());
      expect(current().always, {'lookup'});
      expect(current().disabled, {'off'});
      expect(current().label, 'Work');
      await expectLater(
        controller.call(initial, initial.tools.first, {}, McpOperation()),
        throwsA(isA<McpException>()),
      );
      final refreshed = current();
      for (var i = 0; i < 9; i++) {
        await controller.call(refreshed, refreshed.tools.first, {
          'query': 'private-input',
        }, McpOperation());
      }
      final stored = await c.read(mcpStoreProvider).read();
      expect(stored.connections[s.id]!.activity.length, 8);
      expect(jsonEncode(stored.toJson()), isNot(contains('private-')));
      failure = true;
      await expectLater(
        controller.refreshTools(current(), McpOperation()),
        throwsA(isA<McpException>()),
      );
      expect(current().failed, isTrue);
      await expectLater(connect('invalid'), throwsA(isA<McpException>()));
      expect(current().bearer, 'original');
      failure = false;
      await connect('replacement');
      expect(current().bearer, 'replacement');
      expect(current().always, isEmpty);
      expect(current().label, isEmpty);
      expect(current().disabled, {'off'});
      expect(current().failed, isFalse);
    },
  );

  test('modern metadata and exact parameter header encoding', () async {
    server.listen((request) async {
      final json = await _read(request);
      final method = json['method'];
      final metadata = (json['params'] as Map)['_meta'] as Map;
      expect(metadata['io.modelcontextprotocol/protocolVersion'], '2026-07-28');
      expect(request.headers.value('mcp-protocol-version'), '2026-07-28');
      expect(request.headers.value('mcp-method'), method);
      final result = switch (method) {
        'tools/list' => {
          'tools': [
            _tool(
              'résumé',
              properties: {
                'project': {
                  'type': 'object',
                  'properties': {
                    'region': {'type': 'string', 'x-mcp-header': 'Region'},
                  },
                },
              },
            ),
            _tool(
              'invalid',
              properties: {
                'first': {'x-mcp-header': 'A'},
                'second': {'x-mcp-header': 'a'},
              },
            ),
          ],
        },
        'tools/call' => {
          'structuredContent': {'answer': 42},
        },
        _ => <String, dynamic>{},
      };
      if (method == 'tools/call') {
        expect(request.headers.value('mcp-name'), '=?base64?csOpc3Vtw6k=?=');
        expect(
          request.headers.value('mcp-param-region'),
          '=?base64?IHVzLXdlc3Qg?=',
        );
      }
      _json(request.response, _rpc(json, result));
      await request.response.close();
    });
    final client = McpClient(endpoint);
    addTearDown(client.close);
    final tools = await client.listTools();
    expect(tools.single.name, 'résumé');
    expect(
      await client.call(tools.single, {
        'project': {'region': ' us-west '},
      }),
      {
        'structuredContent': {'answer': 42},
      },
    );
  });

  test(
    '401 discovery, native DCR, callback validation, PKCE, cache, and refresh',
    () async {
      var registrations = 0;
      var tokenExchanges = 0;
      var refreshes = 0;
      String? redirect;
      String? challenge;
      final issuer = '$base/tenant';
      server.listen((request) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/mcp':
            if (request.headers.value('authorization') !=
                'Bearer fixture-access') {
              response
                ..statusCode = 401
                ..headers.set(
                  'WWW-Authenticate',
                  'Basic realm="other", Bearer realm="MCP", resource_metadata="$base/metadata", scope="items:read"',
                );
              await request.drain<void>();
            } else {
              final json = await _read(request);
              _json(response, _rpc(json, {}));
            }
          case '/metadata':
            _json(response, {
              'resource': endpoint.toString(),
              'authorization_servers': [issuer],
              'scopes_supported': ['items:read', 'items:write'],
            });
          case '/.well-known/openid-configuration/tenant':
            _json(response, {
              'issuer': issuer,
              'authorization_endpoint': '$base/authorize',
              'token_endpoint': '$base/token',
              'registration_endpoint': '$base/register',
              'code_challenge_methods_supported': ['S256'],
              'authorization_response_iss_parameter_supported': true,
            });
          case '/register':
            registrations++;
            final json = await _read(request);
            expect(json['client_name'], 'Markbit');
            expect(json['application_type'], 'native');
            expect(json['token_endpoint_auth_method'], 'none');
            redirect = (json['redirect_uris'] as List).single as String;
            expect(Uri.parse(redirect!).host, '127.0.0.1');
            _json(response, {
              'client_id': 'public.fixture',
              'token_endpoint_auth_method': 'none',
            });
          case '/token':
            final form = Uri.splitQueryString(
              await utf8.decoder.bind(request).join(),
            );
            expect(form['client_id'], 'public.fixture');
            expect(form['resource'], endpoint.toString());
            if (form['grant_type'] == 'authorization_code') {
              tokenExchanges++;
              expect(form['redirect_uri'], redirect);
              expect(form['code'], 'fixture-code');
              final digest = sha256.convert(
                ascii.encode(form['code_verifier']!),
              );
              expect(
                base64UrlEncode(digest.bytes).replaceAll('=', ''),
                challenge,
              );
              _json(response, {
                'token_type': 'Bearer',
                'access_token': 'fixture-access',
                'refresh_token': 'fixture-refresh',
              });
            } else {
              refreshes++;
              expect(form['grant_type'], 'refresh_token');
              expect(form['refresh_token'], 'fixture-refresh');
              _json(response, {
                'token_type': 'Bearer',
                'access_token': 'rotated-access',
              });
            }
          default:
            response.statusCode = 404;
        }
        await response.close();
      });

      final client = McpClient(endpoint);
      final oauth = McpOAuth();
      addTearDown(client.close);
      addTearDown(oauth.close);
      final McpException unauthorized;
      try {
        await client.initialize();
        fail('Expected initial 401');
      } on McpException catch (error) {
        unauthorized = error;
      }
      expect(unauthorized.status, 401);
      final metadata = await oauth.discover(endpoint, unauthorized.challenge);
      expect(metadata.issuer, issuer);
      expect(metadata.scope, 'items:read');
      McpRegistration? cached;
      Future<bool> openBrowser(Uri uri) async {
        final params = uri.queryParameters;
        expect(uri.path, '/authorize');
        expect(params['scope'], 'items:read');
        expect(params['resource'], endpoint.toString());
        expect(params['code_challenge_method'], 'S256');
        challenge = params['code_challenge'];
        final callback = Uri.parse(params['redirect_uri']!);
        final fields = {
          'state': params['state']!,
          'iss': issuer,
          'code': 'fixture-code',
        };
        expect(
          (await http.get(
            callback.replace(
              queryParameters: {...fields, 'state': 'incorrect'},
            ),
          )).statusCode,
          400,
        );
        expect(
          (await http.get(
            callback.replace(
              queryParameters: {...fields, 'iss': '$issuer/incorrect'},
            ),
          )).statusCode,
          400,
        );
        expect(
          (await http.get(
            callback.replace(queryParameters: fields),
          )).statusCode,
          200,
        );
        return true;
      }

      Future<void> save(McpRegistration registration) async =>
          cached = registration;

      final tokens = await oauth.authorize(
        metadata,
        openBrowser,
        saveRegistration: save,
      );
      expect(tokens.access, 'fixture-access');
      final authenticated = McpClient(endpoint, token: tokens.access);
      addTearDown(authenticated.close);
      await authenticated.initialize();
      final renewed = await oauth.refresh(tokens, cached!);
      expect(renewed.access, 'rotated-access');
      expect(renewed.refresh, 'fixture-refresh');
      await oauth.authorize(
        metadata,
        openBrowser,
        cached: cached,
        saveRegistration: save,
      );
      expect((registrations, tokenExchanges, refreshes), (1, 2, 1));
    },
  );

  test('validates HTTPS, loopback and rejects embedded credentials', () {
    expect(mcpUrl(' http://[::1]:8080/mcp ').host, '::1');
    for (final bad in [
      'http://example.com/mcp',
      'https://user:pass@example.com/mcp',
      'https://example.com/mcp#token',
    ]) {
      expect(() => mcpUrl(bad), throwsA(isA<McpException>()));
    }
  });

  test(
    'stores bearer credentials and tool preferences in secure storage',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      const store = SecureMcpStore(storage);
      final connector = McpServer.custom(endpoint);
      await store.write(
        McpSettings(
          autoReadOnly: true,
          connections: {
            connector.id: McpConnection(
              connector,
              const [
                McpTool('lookup', 'Find issues', {'type': 'object'}, true),
              ],
              bearer: 'fixture-only',
              always: const {'lookup'},
            ),
          },
        ),
      );

      final restored = await store.read();
      expect(restored.autoReadOnly, isTrue);
      expect(restored.connections[connector.id]!.bearer, 'fixture-only');
      expect(restored.connections[connector.id]!.always, {'lookup'});
      expect(restored.connections[connector.id]!.tools.single.readOnly, isTrue);
    },
  );
}
