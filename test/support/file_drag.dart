import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// One message of the drop plugin, as the platform sends it.
Future<void> dragFiles(WidgetTester t, String method, Object? arguments) =>
    t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'desktop_drop',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );

/// How the plugin reports dropped files on each platform.
enum DropPayload { windows, macos, linux }

/// Drags [paths] in from the file manager and lets go at [at].
Future<void> dropFiles(
  WidgetTester t,
  List<String> paths, {
  Offset at = const Offset(700, 400),
  DropPayload payload = DropPayload.windows,
  bool Function()? until,
}) async {
  // Windows reports pixels of the screen, the others logical ones.
  final point = Platform.isWindows ? at * t.view.devicePixelRatio : at;
  await dragFiles(t, 'entered', [point.dx, point.dy]);
  await dragFiles(t, 'updated', [point.dx, point.dy]);
  await t.pump();
  switch (payload) {
    case DropPayload.windows:
      await dragFiles(t, 'performOperation', paths);
    case DropPayload.macos:
      await dragFiles(t, 'performOperation_macos', [
        for (final path in paths)
          {
            'path': path,
            'apple-bookmark': Uint8List(0),
            'isDirectory': FileSystemEntity.isDirectorySync(path),
            'fromPromise': false,
          },
      ]);
    case DropPayload.linux:
      // GTK says the files left before it hands them over. The plugin only
      // allows for that on Linux itself.
      if (Platform.isLinux) await dragFiles(t, 'exited', null);
      await dragFiles(t, 'performOperation_linux', [
        [for (final path in paths) '${Uri.file(path)}\r\n'].join(),
        [point.dx, point.dy],
      ]);
  }
  // Reading the files needs real time.
  for (var i = 0; i < 200; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump(const Duration(milliseconds: 10));
    if (i > 5 && (until?.call() ?? true)) break;
  }
  await t.pumpAndSettle();
}
