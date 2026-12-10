import 'dart:async';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Theme reveal: when the theme changes, the next theme is revealed
/// from the exact interaction point as a soft-edged circle that grows over
/// 820 ms (cubic-bezier(0.16, 1, 0.3, 1)) until it covers the window.
///
/// Wrap the app once; then change the theme through [ThemeReveal.run]:
///
///   ThemeReveal.run(() => settings.update(...));
///
/// Under reduced motion, or before the first frame, the change is instant.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});
  final Widget child;

  static _ThemeRevealState? _active;

  /// Snapshots the current frame, applies [change], then reveals the new
  /// theme from the last pointer position.
  static Future<void> run(VoidCallback change) async {
    final state = _active;
    if (state == null || !state.mounted) {
      change();
      return;
    }
    await state._run(change);
  }

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  );
  ui.Image? _old;
  Offset? _pointer;
  Offset _origin = Offset.zero;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    ThemeReveal._active = this;
  }

  @override
  void dispose() {
    if (ThemeReveal._active == this) ThemeReveal._active = null;
    _old?.dispose();
    _c.dispose();
    super.dispose();
  }

  Future<void> _run(VoidCallback change) async {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final boundary =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (reduce || _running || boundary == null || !boundary.hasSize) {
      change();
      return;
    }
    _running = true;
    try {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      final image = await boundary.toImage(pixelRatio: ratio);
      if (!mounted) {
        image.dispose();
        change();
        return;
      }
      final size = boundary.size;
      setState(() {
        _old?.dispose();
        _old = image;
        _origin = _pointer ?? size.center(Offset.zero);
      });
      change();
      await _c.forward(from: 0);
    } finally {
      if (mounted) {
        setState(() {
          _old?.dispose();
          _old = null;
        });
      }
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _pointer = e.localPosition,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundary, child: widget.child),
          if (old != null)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => CustomPaint(
                  painter: _RevealPainter(
                    image: old,
                    origin: _origin,
                    t: const Cubic(.16, 1, .3, 1).transform(_c.value),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Paints the previous frame with a growing, blurred-edge hole at [origin]
/// through which the new theme shows.
class _RevealPainter extends CustomPainter {
  _RevealPainter({required this.image, required this.origin, required this.t});
  final ui.Image image;
  final Offset origin;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final far = [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ].map((c) => (c - origin).distance).reduce((a, b) => a > b ? a : b);
    // The mask circle is 84% of its box and grows to 2.5× the far radius,
    // so its soft edge clears every corner.
    final radius = far * 1.05 * t;
    canvas.saveLayer(rect, Paint());
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
    if (radius > 0) {
      final edge = (radius * .08).clamp(2.0, 24.0);
      canvas.drawCircle(
        origin,
        radius,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, edge),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RevealPainter old) => old.t != t || old.image != image;
}

/// Convenience for callers in widget code.
void revealTheme(VoidCallback change) => unawaited(ThemeReveal.run(change));
