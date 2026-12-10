// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import 'pressable.dart';

enum AppToggleSize { sm, md, lg }

/// A compact switch with a bordered off track and an accent on track.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = AppToggleSize.md,
    this.label,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final AppToggleSize size;

  /// Optional Body/Medium label after the switch.
  final String? label;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      label: semanticLabel ?? label,
      child: AppPressable(
        pressScale: 1,
        onTap: enabled ? () => onChanged!(!value) : null,
        builder: (context, s) {
          Widget track = AppFocusRing(
            visible: s.focused,
            radius: Rad.pill,
            color: p.focusRing,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: value ? 1 : 0),
              duration: Motion.normal,
              curve: Motion.curve,
              builder: (context, t, _) => CustomPaint(
                size: switch (size) {
                  AppToggleSize.sm => const Size(28, 16),
                  AppToggleSize.md => const Size(36, 20),
                  AppToggleSize.lg => const Size(56, 32),
                },
                painter: _SwitchPainter(p, t),
              ),
            ),
          );
          if (!enabled) track = Opacity(opacity: .5, child: track);
          if (label == null) return track;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              track,
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label!,
                  style: TextStyle(
                    fontFamily: AppTheme.uiFont,
                    fontSize: Fs.body,
                    height: Fs.lineHeight(Fs.body),
                    fontWeight: FontWeight.w500,
                    color: p.text,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SwitchPainter extends CustomPainter {
  _SwitchPainter(this.p, this.t);
  final AppPalette p;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final pad = h == 32 ? 4.0 : 2.0;
    final radius = h / 2 - pad;
    final rect = Offset.zero & size;
    final track = RRect.fromRectAndRadius(rect, Radius.circular(h / 2));
    final off = Color.alphaBlend(
      p.text.withValues(alpha: p.isDark ? .06 : .08),
      p.fill,
    );
    canvas.drawRRect(track, Paint()..color = Color.lerp(off, p.accent, t)!);
    canvas.drawRRect(
      track.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Color.lerp(p.borderBtnHover, p.accent, t)!,
    );
    canvas.drawCircle(
      Offset(h / 2 + (size.width - h) * t, h / 2),
      radius,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_SwitchPainter old) => old.t != t || old.p != p;
}

/// Checkbox: 16px (or 14px) box, radius 4. Unchecked: white with a
/// 1px border that darkens on hover. Checked: the accent gradient with an
/// inner highlight, and a white tick that draws itself on in 200 ms.
class AppCheckbox extends StatelessWidget {
  const AppCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.small = false,
    this.label,
    this.semanticLabel,
  });

  /// `null` shows the indeterminate dash.
  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final bool small;
  final String? label;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onChanged != null;
    final box = small ? 14.0 : 16.0;
    return Semantics(
      checked: value ?? false,
      mixed: value == null,
      label: semanticLabel ?? label,
      child: AppPressable(
        pressScale: 1,
        onTap: enabled ? () => onChanged!(!(value ?? false)) : null,
        builder: (context, s) {
          final marked = value != false;
          Widget glyph = AppFocusRing(
            visible: s.focused,
            radius: Rad.xs,
            color: p.focusRing,
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              width: box,
              height: box,
              decoration: marked
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(Rad.xs),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: s.hover
                            ? [p.accentShade(400), p.accentShade(500)]
                            : [p.accentShade(500), p.accentShade(600)],
                      ),
                    )
                  : BoxDecoration(
                      color: p.bgPrimary,
                      borderRadius: BorderRadius.circular(Rad.xs),
                      border: Border.all(
                        color: s.hover
                            ? p.borderBtnHover
                            : (p.isDark
                                  ? const Color(0xFF404040)
                                  : const Color(0xFFD4D4D4)),
                      ),
                      boxShadow: p.shadowXs,
                    ),
              foregroundDecoration: marked
                  ? _InsetHighlight(p.accentShade(500))
                  : null,
              child: value == null
                  ? CustomPaint(painter: _DashPainter())
                  : value!
                  ? _DrawnTick(key: const ValueKey('tick'))
                  : null,
            ),
          );
          if (!enabled) glyph = Opacity(opacity: .5, child: glyph);
          if (label == null) return glyph;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              glyph,
              SizedBox(width: small ? 6 : 8),
              Flexible(
                child: Text(
                  label!,
                  style: TextStyle(
                    fontFamily: AppTheme.uiFont,
                    fontSize: small ? Fs.small : Fs.body,
                    height: Fs.lineHeight(small ? Fs.small : Fs.body),
                    fontWeight: FontWeight.w500,
                    color: p.text,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// `inset 0 2px 0 white/25%, inset 0 0 0 1px accent-500`.
class _InsetHighlight extends Decoration {
  const _InsetHighlight(this.ring);
  final Color ring;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _InsetHighlightPainter(ring);
}

class _InsetHighlightPainter extends BoxPainter {
  _InsetHighlightPainter(this.ring);
  final Color ring;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & configuration.size!;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(Rad.xs));
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      Rect.fromLTWH(rect.left, rect.top, rect.width, 2),
      Paint()..color = Colors.white.withValues(alpha: .25),
    );
    canvas.restore();
    canvas.drawRRect(
      rrect.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ring,
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 16;
    canvas.drawLine(
      Offset(4.5 * s, 8 * s),
      Offset(11.5 * s, 8 * s),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2 * s
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// The tick, drawn on like a pen stroke.
class _DrawnTick extends StatelessWidget {
  const _DrawnTick({super.key});

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduce ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: const Cubic(.65, 0, .35, 1),
      builder: (context, t, _) => CustomPaint(painter: _TickPainter(t)),
    );
  }
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 16;
    final path = Path()
      ..moveTo(4 * s, 7.7 * s)
      ..lineTo(6.65 * s, 10.35 * s)
      ..quadraticBezierTo(7 * s, 10.7 * s, 7.35 * s, 10.35 * s)
      ..lineTo(12 * s, 5.7 * s);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white
        ..strokeWidth = 2 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t;
}

/// The bare radio glyph, also used to mark the chosen row in menus.
class AppRadioDot extends StatelessWidget {
  const AppRadioDot({
    super.key,
    required this.selected,
    this.hovered = false,
    this.size = 16,
  });

  final bool selected;
  final bool hovered;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedContainer(
      duration: Motion.fast,
      curve: Motion.curve,
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: selected
          ? BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: hovered
                    ? [p.accentShade(400), p.accentShade(500)]
                    : [p.accentShade(500), p.accentShade(600)],
              ),
              border: Border.all(color: p.accentShade(500)),
            )
          : BoxDecoration(
              shape: BoxShape.circle,
              color: p.bgPrimary,
              border: Border.all(
                color: hovered
                    ? p.borderBtnHover
                    : (p.isDark
                          ? const Color(0xFF404040)
                          : const Color(0xFFD4D4D4)),
              ),
              boxShadow: p.shadowXs,
            ),
      child: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: Motion.normal,
        curve: Curves.easeOutBack,
        child: Container(
          width: size * .375,
          height: size * .375,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
