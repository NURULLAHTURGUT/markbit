import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Composer Loader: while [active], an iridescent light band orbits
/// the rim of [child] with a soft bloom bleeding inward. The band is drawn
/// at three scales (a wide bloom, a tight glow and a crisp leading line),
/// laps every 4.5 s, and the whole effect fades in and out over 450 ms.
///
/// Paint the composer's own surface *under* this widget's child; the light
/// is drawn over the child's background and clipped to [radius].
class AppComposerLoader extends StatefulWidget {
  const AppComposerLoader({
    super.key,
    required this.active,
    required this.radius,
    required this.child,
    this.colors = const [
      Color(0xFF5EEAD4),
      Color(0xFF46BAEC),
      Color(0xFFE633A4),
      Color(0xFF00FAA7),
    ],
  });

  final bool active;
  final double radius;
  final Widget child;
  final List<Color> colors;

  @override
  State<AppComposerLoader> createState() => _AppComposerLoaderState();
}

class _AppComposerLoaderState extends State<AppComposerLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4500),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _lap.repeat();
  }

  @override
  void didUpdateWidget(AppComposerLoader old) {
    super.didUpdateWidget(old);
    if (widget.active && !_lap.isAnimating) _lap.repeat();
  }

  @override
  void dispose() {
    _lap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: widget.active ? 1 : 0,
              duration: const Duration(milliseconds: 450),
              onEnd: () {
                if (!widget.active) _lap.stop();
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _lap,
                    builder: (context, _) => CustomPaint(
                      painter: _BandPainter(
                        t: _lap.value,
                        radius: widget.radius,
                        colors: widget.colors,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BandPainter extends CustomPainter {
  _BandPainter({required this.t, required this.radius, required this.colors});
  final double t;
  final double radius;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = radius.clamp(0, size.shortestSide / 2).toDouble();
    final metric =
        (Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r))))
            .computeMetrics()
            .first;
    final total = metric.length;
    final c1 = colors[1], c2 = colors[2];
    final mid = Color.lerp(c1, c2, .5)!;
    final shader = ui.Gradient.linear(
      rect.centerLeft,
      rect.centerRight,
      [colors[0], c1, mid, c2, colors[3]],
      [0, .3, .5, .7, 1],
    );
    const band = 120 / 360;

    void layer(
      double width,
      double blur,
      double opacity,
      double len,
      double backPx,
    ) {
      final segment = len * total;
      // The tip leads; soft layers sit a few px behind it.
      final head = (t * total - backPx) % total;
      final start = head - segment;
      final path = Path();
      if (start >= 0) {
        path.addPath(metric.extractPath(start, head), Offset.zero);
      } else {
        path.addPath(metric.extractPath(total + start, total), Offset.zero);
        path.addPath(metric.extractPath(0, head), Offset.zero);
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..shader = shader
        ..color = Colors.white.withValues(alpha: opacity * .7);
      if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.saveLayer(
        rect.inflate(40),
        Paint()..color = Colors.white.withValues(alpha: opacity * .7),
      );
      canvas.drawPath(path, paint..color = Colors.white);
      canvas.restore();
    }

    layer(32, 14, .3, band * .9, 32); // wide bloom bleeding inward
    layer(8, 6, .8, band * .95, 10); // tight glow
    layer(2.5, .5, 1, band, 0); // crisp line
  }

  @override
  bool shouldRepaint(_BandPainter old) => old.t != t;
}
