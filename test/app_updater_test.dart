import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markbit/application/app_updater.dart';
import 'package:markbit/application/update_check.dart';
import 'package:path/path.dart' as p;

const _download =
    'https://github.com/NURULLAHTURGUT/markbit/releases/download/v9.0.0/'
    'Markbit-Setup-9.0.0-x64.exe';

Map<String, Object?> _release({String? digest, String url = _download}) => {
  'tag_name': 'v9.0.0',
  'html_url': 'https://github.com/NURULLAHTURGUT/markbit/releases/tag/v9.0.0',
  'assets': [
    {
      'name': 'Markbit-9.0.0-x64-portable.zip',
      'browser_download_url': '$url.zip',
      'digest': 'sha256:${'0' * 64}',
    },
    {
      'name': 'Markbit-Setup-9.0.0-x64.exe',
      'browser_download_url': url,
      'size': 11,
      'digest': ?digest,
    },
  ],
};

void main() {
  final installer = utf8.encode('new version');
  final digest = 'sha256:${sha256.convert(installer)}';
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('markbit-update'));
  tearDown(() => temp.deleteSync(recursive: true));

  MockClient github({
    String? releaseDigest,
    List<int>? body,
    String url = _download,
  }) => MockClient((request) async {
    if (request.url.host == 'api.github.com') {
      return http.Response(
        jsonEncode(_release(digest: releaseDigest, url: url)),
        200,
      );
    }
    expect(request.url.toString(), _download);
    return http.Response.bytes(body ?? installer, 200);
  });

  AppUpdater updater(
    http.Client client, {
    bool canInstall = true,
    bool allUsers = false,
    bool saved = true,
    List<List<String>>? launched,
    List<String>? quits,
  }) => AppUpdater(
    canInstall: canInstall,
    allUsers: allUsers,
    client: () => client,
    downloadDir: () async => Directory(p.join(temp.path, 'update')),
    launch: (exe, args) async => launched?.add([exe, ...args]),
    prepareClose: () async => saved,
    quit: () => quits?.add('quit'),
  );

  Future<void> settle(AppUpdater u) async {
    while (u.phase == UpdatePhase.downloading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  test('reads the Windows installer and its digest from the release', () async {
    final info = await checkForUpdates(client: github(releaseDigest: digest));
    expect(info.version, '9.0.0');
    expect(info.installer?.name, 'Markbit-Setup-9.0.0-x64.exe');
    expect(info.installer?.sha256, sha256.convert(installer).toString());
  });

  test('ignores an installer without a digest or from elsewhere', () async {
    var info = await checkForUpdates(client: github());
    expect(info.installer, isNull);
    info = await checkForUpdates(
      client: github(
        releaseDigest: digest,
        url: 'https://example.com/Markbit-Setup-9.0.0-x64.exe',
      ),
    );
    expect(info.installer, isNull);
  });

  test(
    'downloads and verifies the installer, then installs on restart',
    () async {
      final launched = <List<String>>[];
      final quits = <String>[];
      final u = updater(
        github(releaseDigest: digest),
        launched: launched,
        quits: quits,
      );
      final info = await u.check();
      expect(info.available, isTrue);
      expect(u.phase, UpdatePhase.downloading);
      await settle(u);

      expect(u.phase, UpdatePhase.ready);
      expect(u.progress, 1);
      final path = u.installerPath!;
      expect(File(path).readAsBytesSync(), installer);
      expect(File('$path.part').existsSync(), isFalse);

      expect(await u.install(), isTrue);
      expect(launched.single.first, path);
      expect(
        launched.single.skip(1),
        containsAll(['/SILENT', '/CURRENTUSER', '/RELAUNCH=1']),
      );
      expect(quits, ['quit']);
    },
  );

  test('a copy installed for all users asks setup for all users', () async {
    final launched = <List<String>>[];
    final u = updater(
      github(releaseDigest: digest),
      allUsers: true,
      launched: launched,
    );
    await u.check();
    await settle(u);
    await u.install();
    expect(launched.single, contains('/ALLUSERS'));
    expect(launched.single, isNot(contains('/CURRENTUSER')));
  });

  test('a download that does not match its digest is thrown away', () async {
    final u = updater(
      github(releaseDigest: digest, body: utf8.encode('tampered')),
    );
    await u.check();
    await settle(u);
    expect(u.phase, UpdatePhase.failed);
    expect(u.installerPath, isNull);
    expect(Directory(p.join(temp.path, 'update')).listSync(), isEmpty);
    expect(await u.install(), isFalse);
  });

  test('does not install when notes could not be saved', () async {
    final launched = <List<String>>[];
    final quits = <String>[];
    final u = updater(
      github(releaseDigest: digest),
      saved: false,
      launched: launched,
      quits: quits,
    );
    await u.check();
    await settle(u);
    expect(await u.install(), isFalse);
    expect(launched, isEmpty);
    expect(quits, isEmpty);
    expect(u.phase, UpdatePhase.ready);
  });

  test('portable copies only report the release', () async {
    final u = updater(github(releaseDigest: digest), canInstall: false);
    final info = await u.check();
    expect(info.available, isTrue);
    expect(u.phase, UpdatePhase.idle);
    expect(Directory(p.join(temp.path, 'update')).existsSync(), isFalse);
  });

  test('reuses an installer that was already downloaded', () async {
    var downloads = 0;
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        return http.Response(jsonEncode(_release(digest: digest)), 200);
      }
      downloads++;
      return http.Response.bytes(installer, 200);
    });
    final dir = Directory(p.join(temp.path, 'update'))..createSync();
    File(
      p.join(dir.path, 'Markbit-Setup-9.0.0-x64.exe'),
    ).writeAsBytesSync(installer);
    File(
      p.join(dir.path, 'Markbit-Setup-8.0.0-x64.exe'),
    ).writeAsStringSync('old');
    final u = updater(client);
    await u.check();
    await settle(u);
    expect(u.phase, UpdatePhase.ready);
    expect(downloads, 0);
    expect(dir.listSync().map((e) => p.basename(e.path)), [
      'Markbit-Setup-9.0.0-x64.exe',
    ]);
  });
}
