import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';

/// Spinner: an orbiting light drawn in three layers (a crisp arc
/// with a rounded head, a tight glow and a wide bloom) over a faint track,
/// one turn every 900 ms.
///
/// Sizes: 12, 16, 20 (default), 24 or 32 px.
class AppSpinner extends StatefulWidget {
  const AppSpinner({
    super.key,
    this.size = 20,
    this.color,
    this.track = true,
    this.inheritColor = false,
  });

  final double size;

  /// Defaults to the accent colour.
  final Color? color;

  /// Take the surrounding icon colour (e.g. a button's foreground) instead
  /// of the accent.
  final bool inheritColor;

  /// Draw the faint full circle under the light.
  final bool track;

  @override
  State<AppSpinner> createState() => _AppSpinnerState();
}

class _AppSpinnerState extends State<AppSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ??
        (widget.inheritColor ? IconTheme.of(context).color : null) ??
        context.palette.accent;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _c.duration = Duration(milliseconds: reduce ? 2400 : 900);
    return Semantics(
      label: 'Loading',
      child: SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => CustomPaint(
              painter: _SpinnerPainter(
                turn: _c.value,
                color: color,
                track: widget.track,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter({
    required this.turn,
    required this.color,
    required this.track,
  });

  final double turn;
  final Color color;
  final bool track;

  @override
  void paint(Canvas canvas, Size size) {
    final box = size.width;
    final line = switch (box) {
      <= 12 => 1.5,
      <= 20 => 2.0,
      <= 24 => 2.5,
      _ => 3.0,
    };
    final center = size.center(Offset.zero);
    final r = box / 2 - line / 2;
    if (track) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = line
          ..color = color.withValues(alpha: .15),
      );
    }
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(turn * 2 * math.pi);
    void arc(
      double width,
      double blur,
      double opacity,
      double sweep,
      double lag,
    ) {
      final sweepRad = sweep * math.pi / 180;
      final head = -math.pi / 2 - lag * math.pi / 180;
      final start = head - sweepRad;
      final rect = Rect.fromCircle(center: Offset.zero, radius: r);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: sweepRad,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: opacity),
          ],
          transform: GradientRotation(start),
        ).createShader(rect);
      if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.drawArc(rect, start, sweepRad, false, paint);
    }

    arc(line * 4, line * 1.6, .32, 110, 22);
    arc(line * 2, line * .6, .6, 200, 9);
    arc(line, 0, 1, 290, 0);
    // The crisp line's rounded head at 12 o'clock.
    canvas.drawCircle(Offset(0, -r), line / 2, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.turn != turn || old.color != color || old.track != track;
}
