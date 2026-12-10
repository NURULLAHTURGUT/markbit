import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Shows the system "Save as" dialog and writes [bytes] to the chosen place.
///
/// Since file_picker 12 the plugin writes the bytes itself on every platform
/// and answers with a [Uri]. Returns the chosen file's path (or the URI for
/// non-file locations such as Android content URIs), or null when cancelled.
///
/// With an [extension] the dialog filters on it and makes sure the name ends
/// with it.
Future<String?> saveBytesAs({
  required String fileName,
  required Uint8List bytes,
  String? dialogTitle,
  String? extension,
  String mimeType = 'application/octet-stream',
}) async {
  final extensions = extension == null ? null : [extension];
  final uri = await FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
    windowsOptions: WindowsOptions(saveExtensions: extensions),
    darwinOptions: DarwinOptions(saveExtensions: extensions),
    linuxOptions: LinuxOptions(saveExtensions: extensions),
  );
  if (uri == null) return null;
  return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
}

/// Shows the system folder picker; returns the folder's path or null.
Future<String?> pickFolder({
  String? dialogTitle,
  String? initialDirectory,
}) async {
  final uri = await FilePicker.pickDirectory(
    dialogTitle: dialogTitle,
    initialDirectory: initialDirectory,
  );
  if (uri == null) return null;
  return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
}

extension PickedFileSize on PlatformFile {
  /// The file's size in bytes: the size the picker reported, else read from
  /// disk; 0 when it cannot be told.
  Future<int> byteLength() async => lengthSync() ?? await length() ?? 0;
}
