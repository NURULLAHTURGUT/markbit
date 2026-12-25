import 'tooltip.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import 'pressable.dart';
import 'spinner.dart';

enum AppButtonVariant { primary, secondary, ghost, danger, link }

enum AppButtonSize { medium, small, xs }

/// Compact action button with shared palette and density tokens.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    this.label,
    this.child,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.size = AppButtonSize.medium,
    this.leadingIcon,
    this.trailingIcon,
    this.busy = false,
    this.expand = false,
    this.tooltip,
    this.autofocus = false,
    this.focusNode,
  });

  /// Primary call to action.
  const AppButton.primary({
    Key? key,
    String? label,
    Widget? child,
    required VoidCallback? onPressed,
    AppButtonSize size = AppButtonSize.medium,
    IconData? leadingIcon,
    IconData? trailingIcon,
    bool busy = false,
    bool expand = false,
    bool autofocus = false,
  }) : this(
         key: key,
         label: label,
         onPressed: onPressed,
         size: size,
         leadingIcon: leadingIcon,
         trailingIcon: trailingIcon,
         busy: busy,
         expand: expand,
         autofocus: autofocus,
         child: child,
       );

  /// White bordered secondary action.
  const AppButton.secondary({
    Key? key,
    String? label,
    Widget? child,
    required VoidCallback? onPressed,
    AppButtonSize size = AppButtonSize.medium,
    IconData? leadingIcon,
    IconData? trailingIcon,
    bool expand = false,
    bool autofocus = false,
  }) : this(
         key: key,
         label: label,
         onPressed: onPressed,
         variant: AppButtonVariant.secondary,
         size: size,
         leadingIcon: leadingIcon,
         trailingIcon: trailingIcon,
         expand: expand,
         autofocus: autofocus,
         child: child,
       );

  final String? label;

  /// Custom content in place of [label].
  final Widget? child;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final AppButtonSize size;
  final IconData? leadingIcon;
  final IconData? trailingIcon;

  /// Shows a spinner in the icon slot and ignores presses, keeping the
  /// button's colour so the spinner stays legible.
  final bool busy;

  /// Fill the available width.
  final bool expand;
  final String? tooltip;
  final bool autofocus;
  final FocusNode? focusNode;

  bool get _iconOnly => label == null && child == null;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onPressed != null;
    final (
      height,
      radius,
      padX,
      labelPad,
      iconSize,
      fontSize,
      weight,
    ) = switch (size) {
      AppButtonSize.medium => (
        Density.control,
        Rad.btn,
        Sp.md,
        0.0,
        Density.icon,
        Fs.small,
        500,
      ),
      AppButtonSize.small => (
        Density.controlSm,
        Rad.md,
        Sp.sm,
        0.0,
        Density.icon,
        Fs.small,
        500,
      ),
      AppButtonSize.xs => (24.0, 4.0, 8.0, 2.0, 14.0, 12.0, 600),
    };
    Widget result = AppPressable(
      onTap: busy ? () {} : onPressed,
      autofocus: autofocus,
      focusNode: focusNode,
      semanticLabel: label ?? tooltip,
      builder: (context, s) {
        final disabled = !enabled;
        final link = variant == AppButtonVariant.link;
        // Foreground.
        final Color fg = switch (variant) {
          AppButtonVariant.primary =>
            disabled
                ? (p.isDark ? const Color(0xFF737373) : const Color(0xFFA1A1A1))
                : p.onAccent,
          AppButtonVariant.danger =>
            disabled
                ? (p.isDark ? const Color(0xFFFF6467) : const Color(0xFFFFA2A2))
                : Colors.white,
          AppButtonVariant.secondary => disabled ? p.textDisabled : p.text,
          AppButtonVariant.ghost =>
            disabled
                ? p.textDisabled
                : s.hover
                ? p.text
                : p.textMuted,
          AppButtonVariant.link =>
            disabled
                ? p.textDisabled
                : (s.press
                      ? p.accentShade(800)
                      : s.hover
                      ? p.accentText
                      : p.accentShade(600)),
        };
        final style = TextStyle(
          fontFamily: AppTheme.uiFont,
          fontSize: fontSize,
          height: Fs.lineHeight(fontSize),
          letterSpacing: Fs.tracking(fontSize),
          fontWeight: FontWeight.values[weight ~/ 100 - 1],
          color: fg,
          decoration: TextDecoration.none,
        );
        final leading = busy
            ? AppSpinner(size: iconSize - 4, color: fg, track: false)
            : (leadingIcon == null
                  ? null
                  : Icon(leadingIcon, size: iconSize, color: fg));
        final content = Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: Sp.xs,
          children: [
            ?leading,
            if (!_iconOnly)
              Flexible(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: link ? 2 : labelPad,
                  ),
                  child: DefaultTextStyle(
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: child ?? Text(label!),
                  ),
                ),
              ),
            if (!_iconOnly && trailingIcon != null)
              Icon(trailingIcon, size: iconSize, color: fg),
          ],
        );
        if (link) {
          return AppFocusRing(
            visible: s.focused,
            radius: Rad.xs,
            color: p.focusRing,
            child: content,
          );
        }

        final box = _iconOnly
            ? BoxConstraints.tightFor(width: height, height: height)
            : BoxConstraints(minHeight: height, maxHeight: height);
        final padding = _iconOnly
            ? EdgeInsets.zero
            : EdgeInsets.symmetric(horizontal: padX);
        final shape = RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        );

        Widget surface;
        switch (variant) {
          case AppButtonVariant.primary:
            surface = AnimatedContainer(
              duration: Motion.fast,
              constraints: box,
              padding: padding,
              decoration: ShapeDecoration(
                color: disabled
                    ? p.fill
                    : Color.alphaBlend(
                        Colors.black.withValues(
                          alpha: s.press
                              ? .12
                              : s.hover
                              ? .06
                              : 0,
                        ),
                        p.accent,
                      ),
                shape: shape,
              ),
              child: Center(widthFactor: 1, child: content),
            );
          case AppButtonVariant.danger:
            surface = AnimatedContainer(
              duration: Motion.fast,
              constraints: box,
              padding: padding,
              decoration: ShapeDecoration(
                gradient: _vertical(
                  p.dangerGradient(
                    hovered: s.hover,
                    pressed: s.press,
                    disabled: disabled,
                  ),
                ),
                shape: shape,
              ),
              child: Center(widthFactor: 1, child: content),
            );
          case AppButtonVariant.secondary:
            final bg = disabled
                ? p.bgSecondary
                : s.press
                ? p.bgPrimaryActive
                : s.hover
                ? Color.alphaBlend(p.hover, p.surface)
                : p.surface;
            final border = disabled
                ? p.borderBtn
                : s.press
                ? p.borderBtnActive
                : s.hover
                ? p.borderBtnHover
                : p.borderBtn;
            surface = AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              constraints: box,
              padding: padding,
              alignment: _iconOnly ? Alignment.center : null,
              decoration: ShapeDecoration(
                color: bg,
                shape: shape.copyWith(side: BorderSide(color: border)),
              ),
              child: Center(widthFactor: 1, child: content),
            );
          case AppButtonVariant.ghost || AppButtonVariant.link:
            final bg = s.press
                ? p.elevated
                : s.hover
                ? p.hover
                : Colors.transparent;
            surface = AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              constraints: box,
              padding: padding,
              decoration: ShapeDecoration(color: bg, shape: shape),
              child: Center(widthFactor: 1, child: content),
            );
        }
        return AppFocusRing(
          visible: s.focused,
          radius: radius,
          color: p.focusRing,
          child: surface,
        );
      },
    );
    if (tooltip != null) result = AppTooltip(message: tooltip!, child: result);
    return result;
  }

  static LinearGradient _vertical(List<Color> c) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: c,
  );
}

/// Close Button: the round grey dismiss control with a hand-drawn X.
///
///   xs2 16px · xs 20px · sm 24px · md 32px
class AppCloseButton extends StatelessWidget {
  const AppCloseButton({
    super.key,
    required this.onPressed,
    this.size = 24,
    this.tooltip = 'Close',
  });

  final VoidCallback? onPressed;

  /// 16, 20, 24 or 32.
  final double size;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (glyph, stroke, inset) = switch (size) {
      16 => (6.8, 1.6, .57),
      20 => (10.8, 2.0, 2.0),
      32 => (16.2, 2.5, 2.0),
      _ => (12.6, 2.0, 2.0),
    };
    return AppTooltip(
      message: tooltip,
      child: AppPressable(
        onTap: onPressed,
        pressScale: 1,
        semanticLabel: tooltip,
        builder: (context, s) => AnimatedContainer(
          duration: Motion.fast,
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: s.hover ? p.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: CustomPaint(
            size: Size.square(glyph),
            painter: _XPainter(
              color: s.hover ? p.text : p.iconSecondary,
              stroke: stroke,
              inset: inset,
            ),
          ),
        ),
      ),
    );
  }
}

class _XPainter extends CustomPainter {
  _XPainter({required this.color, required this.stroke, required this.inset});
  final Color color;
  final double stroke;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final g = size.width;
    canvas.drawLine(Offset(inset, inset), Offset(g - inset, g - inset), paint);
    canvas.drawLine(Offset(g - inset, inset), Offset(inset, g - inset), paint);
  }

  @override
  bool shouldRepaint(_XPainter old) => old.color != color;
}
