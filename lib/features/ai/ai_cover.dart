import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../domain/ai/ai_note_edit.dart';

/// Paint the same artwork in the review card and in the note's PNG.
/// Model output only selects a preset, never a path or remote image.
class AiCoverArt {
  static const size = ui.Size(1600, 400);

  static Future<String> png(AiCover cover, {String? attachment}) async {
    final ui.Image image;
    if (cover == AiCover.attachment) {
      if (attachment == null) {
        throw const FormatException('Missing cover image');
      }
      final codec = await ui.instantiateImageCodec(
        base64Decode(attachment),
        targetWidth: 1600,
        allowUpscaling: false,
      );
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } else {
      final recorder = ui.PictureRecorder();
      paint(ui.Canvas(recorder), cover);
      final picture = recorder.endRecording();
      try {
        image = await picture.toImage(size.width.toInt(), size.height.toInt());
      } finally {
        picture.dispose();
      }
    }
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException('Invalid cover image');
      return base64Encode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  }

  static void paint(ui.Canvas canvas, AiCover cover) {
    final random = math.Random(31 + cover.index);
    final colors = switch (cover) {
      AiCover.mountains => [
        0xff475389,
        0xffffd7ae,
        0xff877594,
        0xff464a77,
        0xff202e51,
      ],
      AiCover.sunset => [
        0xffab4472,
        0xffffbc77,
        0xffbe5364,
        0xff833e60,
        0xff46274a,
      ],
      AiCover.forest => [
        0xff477c84,
        0xffe6edb1,
        0xff58918a,
        0xff286460,
        0xff103b40,
      ],
      AiCover.ocean => [
        0xff195c9b,
        0xff8ce4d4,
        0xff359dc2,
        0xff156897,
        0xff19355c,
      ],
      AiCover.orbit => [
        0xff151b41,
        0xff664ca2,
        0xffd5b6ff,
        0xff9669d3,
        0xff393a8b,
      ],
      _ => throw ArgumentError.value(cover),
    };
    final c = colors.map(ui.Color.new).toList();
    final brush = ui.Paint();
    final rect = ui.Offset.zero & size;
    canvas.drawRect(
      rect,
      brush
        ..shader = ui.Gradient.linear(ui.Offset.zero, const ui.Offset(0, 305), [
          c[0],
          c[1],
        ]),
    );
    brush.shader = null;
    if (cover == AiCover.orbit) {
      for (var i = 0; i < 320; i++) {
        canvas.drawCircle(
          ui.Offset(random.nextDouble() * 1600, random.nextDouble() * 400),
          random.nextDouble() * 2,
          brush..color = c[2].withValues(alpha: .3 + random.nextDouble() * .65),
        );
      }
      canvas.save();
      canvas.translate(1180, 186);
      canvas.rotate(-.21);
      for (var i = 0; i < 5; i++) {
        canvas.drawOval(
          ui.Rect.fromCenter(
            center: ui.Offset.zero,
            width: 550.0 + i * 186,
            height: 86.0 + i * 50,
          ),
          brush
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = c[2].withValues(alpha: .44 - i * .06),
        );
      }
      canvas.drawCircle(
        ui.Offset.zero,
        137,
        brush
          ..style = ui.PaintingStyle.fill
          ..shader = ui.Gradient.radial(
            const ui.Offset(-86, -78),
            250,
            [c[2], c[3], c[4]],
            const [0, .55, 1],
          ),
      );
      canvas.drawArc(
        ui.Rect.fromCenter(center: ui.Offset.zero, width: 550, height: 86),
        0,
        math.pi,
        false,
        brush
          ..shader = null
          ..color = c[2]
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 6,
      );
      canvas.restore();
      return;
    }
    const sun = ui.Offset(1180, 147);
    canvas.drawCircle(
      sun,
      150,
      brush
        ..shader = ui.Gradient.radial(sun, 150, [
          const ui.Color(0xbffff6cc),
          const ui.Color(0x00fff6cc),
        ]),
    );
    canvas.drawCircle(
      sun,
      65,
      brush
        ..shader = null
        ..color = const ui.Color(0xffffefd0),
    );
    for (var layer = 0; layer < 3; layer++) {
      final path = ui.Path()..moveTo(0, 400);
      final ocean = cover == AiCover.ocean;
      var ridge = 0.0;
      for (var x = 0.0; x <= 1600; x += 4) {
        ridge = ridge * .94 + (random.nextDouble() - .5) * 9;
        final y =
            185 +
            layer * 60 +
            math.sin(x / 125 + layer * 1.7) * 40 +
            math.sin(x / 59 - layer) * 15 +
            (ocean ? 0 : ridge);
        path.lineTo(x, y);
        if (cover == AiCover.forest) {
          final h = 12 + random.nextDouble() * (20 + layer * 14);
          path
            ..lineTo(x + 6, y - h)
            ..lineTo(x + 12, y + 4);
        }
      }
      path
        ..lineTo(1600, 400)
        ..close();
      canvas.drawPath(path, brush..color = c[layer + 2]);
      if (ocean) {
        canvas.drawPath(
          path,
          brush
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = const ui.Color(0x77d5ffff),
        );
        brush.style = ui.PaintingStyle.fill;
      }
    }
  }
}
