import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markbit/application/update_check.dart';

void main() {
  const api = 'api.github.com';
  const page = '/NURULLAHTURGUT/markbit/releases/latest';

  test('reads the newest release from the API', () async {
    final client = MockClient((request) async {
      expect(request.url.host, api);
      return http.Response(
        jsonEncode({
          'tag_name': 'v2.1.0',
          'html_url':
              'https://github.com/NURULLAHTURGUT/markbit/releases/tag/v2.1.0',
        }),
        200,
      );
    });
    final info = await checkForUpdates(client: client);
    expect(info.latest, 'v2.1.0');
    expect(info.available, isTrue);
    expect(info.url, endsWith('/releases/tag/v2.1.0'));
  });

  test('falls back to the release page when the API is rate limited', () async {
    final seen = <String>[];
    final client = MockClient((request) async {
      seen.add(request.url.host);
      if (request.url.host == api) {
        return http.Response('{"message":"API rate limit exceeded"}', 403);
      }
      expect(request.url.path, page);
      expect(request.followRedirects, isFalse);
      return http.Response(
        '',
        302,
        headers: {
          'location':
              'https://github.com/NURULLAHTURGUT/markbit/releases/tag/v2.0.3',
        },
      );
    });
    final info = await checkForUpdates(client: client);
    expect(seen, [api, 'github.com']);
    expect(info.latest, 'v2.0.3');
    expect(info.available, isTrue);
    expect(info.url, endsWith('/releases/tag/v2.0.3'));
  });

  test('a release page without a tag means nothing newer', () async {
    final client = MockClient((request) async {
      if (request.url.host == api) return http.Response('', 503);
      return http.Response(
        '',
        302,
        headers: {'location': '/NURULLAHTURGUT/markbit/releases'},
      );
    });
    final info = await checkForUpdates(client: client);
    expect(info.available, isFalse);
    expect(info.url, isEmpty);
  });

  test('fails when neither the API nor the page answers', () async {
    final client = MockClient((request) async => http.Response('', 500));
    expect(
      checkForUpdates(client: client),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('compares dotted versions', () {
    expect(compareVersions('v2.0.0', '1.9.9'), greaterThan(0));
    expect(compareVersions('2.0.0', 'v2.0.0'), 0);
    expect(compareVersions('2.0.0+3', '2.0.1'), lessThan(0));
  });
}
