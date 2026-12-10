import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/data/note_image_service.dart';

/// A 2×2, 24-bit uncompressed BMP — what the Windows clipboard hands over.
Uint8List _bmp() {
  const width = 2, height = 2, rowSize = 8; // 6 bytes of pixels + 2 padding
  const pixels = rowSize * height, offset = 54, size = offset + pixels;
  final b = ByteData(size);
  b.setUint8(0, 0x42);
  b.setUint8(1, 0x4D);
  b.setUint32(2, size, Endian.little);
  b.setUint32(10, offset, Endian.little);
  b.setUint32(14, 40, Endian.little);
  b.setInt32(18, width, Endian.little);
  b.setInt32(22, height, Endian.little);
  b.setUint16(26, 1, Endian.little);
  b.setUint16(28, 24, Endian.little);
  b.setUint32(34, pixels, Endian.little);
  for (var i = offset; i < size; i++) {
    b.setUint8(i, 0x80);
  }
  return b.buffer.asUint8List();
}

void main() {
  testWidgets('clipboard BMP images are embedded as PNG', (tester) async {
    final uri = await tester.runAsync(() => NoteImageService.embed(_bmp()));
    expect(uri, startsWith('data:image/png;base64,'));
  });
}
