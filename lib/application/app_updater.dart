import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'persistence_coordinator.dart';
import 'update_check.dart';

enum UpdatePhase { idle, checking, downloading, ready, failed }

/// Checks for a new release and, where Markbit can update itself (a copy
/// installed on Windows with the setup program), downloads the installer in
/// the background, verifies it, and installs it when the user restarts.
/// Elsewhere [check] only reports the release so the user can open its page.
class AppUpdater extends ChangeNotifier {
  AppUpdater({
    required this.canInstall,
    required this.downloadDir,
    required this.launch,
    required this.prepareClose,
    required this.quit,
    this.allUsers = false,
    http.Client Function()? client,
  }) : _client = client ?? http.Client.new;

  /// Whether this copy can run an installer to update itself.
  final bool canInstall;

  /// Installed for all users (Program Files); setup then asks Windows for
  /// administrator rights.
  final bool allUsers;
  final Future<Directory> Function() downloadDir;
  final Future<void> Function(String exe, List<String> args) launch;

  /// Saves everything; false when something could not be saved.
  final Future<bool> Function() prepareClose;
  final void Function() quit;
  final http.Client Function() _client;

  static const _stallTimeout = Duration(seconds: 30);

  UpdatePhase _phase = UpdatePhase.idle;
  UpdatePhase get phase => _phase;

  UpdateInfo? _info;

  /// The release found by the last check.
  UpdateInfo? get info => _info;

  double? _progress;

  /// Download progress from 0 to 1; null when the size is unknown.
  double? get progress => _progress;

  String? _installerPath;
  String? get installerPath => _installerPath;

  bool get busy =>
      _phase == UpdatePhase.checking || _phase == UpdatePhase.downloading;

  void _set(UpdatePhase phase) {
    _phase = phase;
    notifyListeners();
  }

  /// Asks GitHub for the newest release. When this copy can install it, the
  /// download starts in the background: [phase] moves to
  /// [UpdatePhase.downloading], then to [UpdatePhase.ready] or
  /// [UpdatePhase.failed]. Throws when GitHub cannot be reached.
  Future<UpdateInfo> check() {
    final known = _info;
    if (known != null &&
        (_phase == UpdatePhase.downloading || _phase == UpdatePhase.ready)) {
      return Future.value(known);
    }
    return _checking ??= _check().whenComplete(() => _checking = null);
  }

  Future<UpdateInfo>? _checking;

  Future<UpdateInfo> _check() async {
    _set(UpdatePhase.checking);
    final UpdateInfo info;
    final client = _client();
    try {
      info = await checkForUpdates(client: client);
    } catch (_) {
      _set(UpdatePhase.idle);
      rethrow;
    } finally {
      client.close();
    }
    _info = info;
    final asset = info.installer;
    if (!info.available || !canInstall || asset == null) {
      _set(UpdatePhase.idle);
      return info;
    }
    _progress = 0;
    _set(UpdatePhase.downloading);
    unawaited(_download(asset));
    return info;
  }

  Future<void> _download(UpdateAsset asset) async {
    try {
      final dir = await downloadDir();
      await dir.create(recursive: true);
      final target = File(p.join(dir.path, asset.name));
      if (!await target.exists() || await _hash(target) != asset.sha256) {
        await _fetch(asset, target);
      }
      await _removeOthers(dir, keep: asset.name);
      _installerPath = target.path;
      _progress = 1;
      _set(UpdatePhase.ready);
    } catch (e) {
      debugPrint('Update download failed: $e');
      _progress = null;
      _set(UpdatePhase.failed);
    }
  }

  Future<void> _fetch(UpdateAsset asset, File target) async {
    final part = File('${target.path}.part');
    final client = _client();
    IOSink? out;
    try {
      final res = await client
          .send(http.Request('GET', Uri.parse(asset.url)))
          .timeout(_stallTimeout);
      if (res.statusCode != 200) {
        throw HttpException(
          'HTTP ${res.statusCode}',
          uri: Uri.parse(asset.url),
        );
      }
      final total = res.contentLength ?? asset.size;
      final digest = _DigestSink();
      final hasher = sha256.startChunkedConversion(digest);
      out = part.openWrite();
      var received = 0;
      var shown = -1;
      await for (final chunk in res.stream.timeout(_stallTimeout)) {
        out.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (total != null && total > 0) {
          final percent = (received * 100 ~/ total).clamp(0, 100);
          if (percent != shown) {
            shown = percent;
            _progress = percent / 100;
            notifyListeners();
          }
        }
      }
      hasher.close();
      await out.close();
      out = null;
      if (digest.value.toString() != asset.sha256) {
        throw const FormatException('The download does not match its digest');
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
    } finally {
      await out?.close();
      client.close();
      if (await part.exists()) await part.delete();
    }
  }

  static Future<String> _hash(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  /// Installers of earlier updates are no longer needed.
  static Future<void> _removeOthers(
    Directory dir, {
    required String keep,
  }) async {
    await for (final entity in dir.list()) {
      if (entity is File && p.basename(entity.path) != keep) {
        try {
          await entity.delete();
        } catch (_) {
          // Still open somewhere; the next update tries again.
        }
      }
    }
  }

  /// Saves everything, starts the downloaded installer and closes Markbit.
  /// Setup replaces the files and opens the new version. Returns false, and
  /// keeps Markbit open, when a note could not be saved.
  Future<bool> install() async {
    final path = _installerPath;
    if (_phase != UpdatePhase.ready || path == null) return false;
    if (!await prepareClose()) return false;
    await launch(path, [
      '/SILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
      allUsers ? '/ALLUSERS' : '/CURRENTUSER',
      // Read by installer/markbit.iss to open Markbit when setup finishes.
      '/RELAUNCH=1',
    ]);
    quit();
    return true;
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Setup leaves its uninstaller next to the program; a portable copy has
/// none and is updated by hand.
bool _installedWithSetup(String exe) =>
    Platform.isWindows &&
    File(p.join(p.dirname(exe), 'unins000.exe')).existsSync();

bool _inProgramFiles(String exe) {
  final lower = exe.toLowerCase();
  for (final name in const ['ProgramFiles', 'ProgramW6432']) {
    final dir = Platform.environment[name];
    if (dir != null && p.isWithin(dir.toLowerCase(), lower)) return true;
  }
  return false;
}

final appUpdaterProvider = Provider<AppUpdater>((ref) {
  final exe = Platform.resolvedExecutable;
  final updater = AppUpdater(
    canInstall: _installedWithSetup(exe),
    allUsers: _inProgramFiles(exe),
    downloadDir: () async =>
        Directory(p.join(Directory.systemTemp.path, 'Markbit-update')),
    launch: (exe, args) async {
      await Process.start(exe, args, mode: ProcessStartMode.detached);
    },
    prepareClose: () => ref.read(persistenceProvider).prepareClose(),
    quit: () => exit(0),
  );
  ref.onDispose(updater.dispose);
  return updater;
});
