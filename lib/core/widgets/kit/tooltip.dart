import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';

/// Tooltip: the light card of the app theme (radius 8, 1px border,
/// dropdown shadow) with a small caret that points at its target. The caret
/// follows the target even when the card is pushed sideways by the window
/// edge, and flips when there is no room below.
///
/// It is a regular [Tooltip] underneath, so `find.byTooltip` and
/// accessibility keep working.
class AppTooltip extends StatefulWidget {
  const AppTooltip({
    super.key,
    required this.message,
    required this.child,
    this.triggerMode,
  });
  final String message;
  final Widget child;

  /// How touch opens it; a long press by default.
  final TooltipTriggerMode? triggerMode;

  /// Longer texts wrap instead of running across the window.
  static const constraints = BoxConstraints(minHeight: 24, maxWidth: 340);

  @override
  State<AppTooltip> createState() => _AppTooltipState();
}

class _AppTooltipState extends State<AppTooltip> {
  final _geom = _Caret();

  Offset _position(TooltipPositionContext c) {
    const gap = 8.0, margin = 8.0;
    final half = c.targetSize.height / 2;
    final fitsBelow =
        c.target.dy + half + gap + c.tooltipSize.height + margin <=
        c.overlaySize.height;
    final fitsAbove = c.target.dy - half - gap - c.tooltipSize.height >= margin;
    final below = c.preferBelow ? (fitsBelow || !fitsAbove) : !fitsAbove;
    final y = below
        ? c.target.dy + half + gap
        : c.target.dy - half - gap - c.tooltipSize.height;
    final maxX = math.max(
      margin,
      c.overlaySize.width - c.tooltipSize.width - margin,
    );
    final x = (c.target.dx - c.tooltipSize.width / 2).clamp(margin, maxX);
    _geom
      ..below = below
      ..x = c.target.dx - x;
    return Offset(x, y);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: widget.message,
      triggerMode: widget.triggerMode,
      constraints: AppTooltip.constraints,
      positionDelegate: _position,
      decoration: ShapeDecoration(
        color: p.bgPrimary,
        shadows: p.shadowDropdown,
        shape: _CaretBorder(_geom, p.borderBtn),
      ),
      textStyle: AppTheme.ts(
        Fs.caption,
        weight: FontWeight.w500,
        color: p.text,
      ),
      child: widget.child,
    );
  }
}

/// A small "i" that explains the title or control next to it on hover, or
/// on a tap.
class InfoTip extends StatelessWidget {
  const InfoTip(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => AppTooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    child: MouseRegion(
      cursor: SystemMouseCursors.help,
      child: SizedBox.square(
        dimension: Density.controlSm,
        child: Icon(
          LucideIcons.info,
          size: Density.iconSm,
          color: context.palette.textMuted,
        ),
      ),
    ),
  );
}

/// Written by the position delegate during layout, read during paint.
class _Caret {
  bool below = true;
  double x = 0;
}

class _CaretBorder extends ShapeBorder {
  const _CaretBorder(this.geom, this.edge);
  final _Caret geom;
  final Color edge;

  static const _w = 6.0, _h = 5.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  Path _path(Rect r) {
    final body = Path()
      ..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(Rad.md)));
    final cx = (r.left + geom.x).clamp(r.left + 12, r.right - 12);
    final caret = Path();
    if (geom.below) {
      caret
        ..moveTo(cx - _w, r.top + .5)
        ..quadraticBezierTo(cx - 1.5, r.top - _h + 1, cx, r.top - _h)
        ..quadraticBezierTo(cx + 1.5, r.top - _h + 1, cx + _w, r.top + .5)
        ..close();
    } else {
      caret
        ..moveTo(cx - _w, r.bottom - .5)
        ..quadraticBezierTo(cx - 1.5, r.bottom + _h - 1, cx, r.bottom + _h)
        ..quadraticBezierTo(cx + 1.5, r.bottom + _h - 1, cx + _w, r.bottom - .5)
        ..close();
    }
    return Path.combine(PathOperation.union, body, caret);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    canvas.drawPath(
      _path(rect.deflate(.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = edge,
    );
  }

  @override
  ShapeBorder scale(double t) => this;
}
