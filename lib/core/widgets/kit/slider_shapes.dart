// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';

/// Slider pieces for [SliderThemeData]: a 6px tertiary rail with an
/// accent gradient fill, and a 20px white thumb with a 1px border, a soft
/// drop shadow and an 8px accent dot at its centre. The value bubble is a
/// white bordered card with a caret.
SliderThemeData appSliderTheme(AppPalette p) => SliderThemeData(
  trackHeight: 6,
  activeTrackColor: p.accent,
  inactiveTrackColor: p.bgTertiary,
  thumbColor: Colors.white,
  overlayColor: Colors.transparent,
  overlayShape: SliderComponentShape.noOverlay,
  trackShape: _AppTrack(p),
  thumbShape: _AppThumb(p),
  showValueIndicator: ShowValueIndicator.onDrag,
  valueIndicatorShape: _AppBubble(p),
  valueIndicatorTextStyle: AppTheme.ts(
    Fs.caption,
    weight: FontWeight.w500,
    color: p.text,
  ),
);

class _AppTrack extends RoundedRectSliderTrackShape {
  const _AppTrack(this.p);
  final AppPalette p;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final r = Radius.circular(rect.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, r),
      Paint()..color = p.bgTertiary,
    );
    // inset 0 1px 1px black/6%
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.left, rect.top, rect.width, 1),
        r,
      ),
      Paint()..color = Colors.black.withValues(alpha: .06),
    );
    final fill = Rect.fromLTRB(
      rect.left,
      rect.top,
      thumbCenter.dx,
      rect.bottom,
    );
    if (fill.width <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(fill, r),
      Paint()
        ..shader = LinearGradient(
          colors: [p.accentShade(500), p.accentShade(600)],
        ).createShader(fill),
    );
  }
}

class _AppThumb extends SliderComponentShape {
  const _AppThumb(this.p);
  final AppPalette p;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(20);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final t = activationAnimation.value;
    final radius = 10 * (1 + .1 * t);
    canvas.drawCircle(
      center.translate(0, 2),
      radius,
      Paint()
        ..color = Colors.black.withValues(alpha: .10 + .06 * t)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(center, radius, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      radius - .5,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Color.lerp(p.borderBtn, p.accentShade(500), t)!,
    );
    final dot = Rect.fromCircle(center: center, radius: 4);
    canvas.drawCircle(
      center,
      4,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.accentShade(500), p.accentShade(600)],
        ).createShader(dot),
    );
  }
}

class _AppBubble extends SliderComponentShape {
  const _AppBubble(this.p);
  final AppPalette p;

  @override
  Size getPreferredSize(
    bool isEnabled,
    bool isDiscrete, {
    TextPainter? labelPainter,
    double? textScaleFactor,
  }) => Size((labelPainter?.width ?? 16) + 16, 28);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final t = activationAnimation.value;
    if (t == 0) return;
    final w = labelPainter.width + 16;
    final bottom = center.dy - 10 - 9 - 2 * t;
    final rect = Rect.fromLTWH(center.dx - w / 2, bottom - 28, w, 28);
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(Rad.md));
    canvas.saveLayer(
      rect.inflate(12),
      Paint()..color = Colors.white.withValues(alpha: t),
    );
    for (final s in p.shadowDropdown) {
      canvas.drawRRect(
        rr.shift(s.offset),
        Paint()
          ..color = s.color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s.blurSigma),
      );
    }
    final caret = Path()
      ..moveTo(center.dx - 5, rect.bottom - 1)
      ..lineTo(center.dx, rect.bottom + 4.5)
      ..lineTo(center.dx + 5, rect.bottom - 1)
      ..close();
    final fill = Paint()..color = p.bgPrimary;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..color = p.borderBtn;
    canvas.drawRRect(rr, fill);
    canvas.drawRRect(rr.deflate(.5), edge);
    canvas.drawPath(caret, edge);
    canvas.drawPath(caret, fill);
    labelPainter.paint(
      canvas,
      Offset(
        rect.center.dx - labelPainter.width / 2,
        rect.center.dy - labelPainter.height / 2,
      ),
    );
    canvas.restore();
  }
}
