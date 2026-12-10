// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/tokens.dart';

/// Interaction state handed to an [AppPressable] builder.
@immutable
class PressState {
  const PressState({
    this.hovered = false,
    this.pressed = false,
    this.focused = false,
    this.disabled = false,
  });

  final bool hovered;
  final bool pressed;
  final bool focused;
  final bool disabled;

  /// Hovered and not disabled.
  bool get hover => hovered && !disabled;

  /// Pressed and not disabled.
  bool get press => pressed && !disabled;
}

/// The press recipe: hover / press / keyboard focus states for a
/// custom surface. The optional press scale is off by default: shrinking on
/// press made icons look like they jitter.
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.builder,
    this.onTap,
    this.onDoubleTap,
    this.onSecondaryTapUp,
    this.pressScale = 1,
    this.cursor,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
    this.selected,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget Function(BuildContext context, PressState state) builder;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  /// Scale while pressed; 1 turns the press motion off.
  final double pressScale;
  final MouseCursor? cursor;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? semanticLabel;
  final bool? selected;
  final HitTestBehavior behavior;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.onTap != null || widget.onDoubleTap != null;

  void _set({bool? hovered, bool? pressed, bool? focused}) {
    if (!mounted) return;
    setState(() {
      _hovered = hovered ?? _hovered;
      _pressed = pressed ?? _pressed;
      _focused = focused ?? _focused;
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    final state = PressState(
      hovered: _hovered,
      pressed: _pressed,
      focused: _focused,
      disabled: !enabled,
    );
    final scaled = widget.pressScale != 1 && enabled && _pressed;
    Widget child = widget.builder(context, state);
    if (widget.pressScale != 1) {
      child = AnimatedScale(
        scale: scaled ? widget.pressScale : 1,
        duration: scaled ? Motion.fast : Motion.release,
        curve: Motion.press,
        child: child,
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: enabled,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        mouseCursor: enabled
            ? (widget.cursor ?? SystemMouseCursors.click)
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => _set(hovered: v),
        onShowFocusHighlight: (v) => _set(focused: v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: widget.behavior,
          onTapDown: enabled ? (_) => _set(pressed: true) : null,
          onTapUp: enabled ? (_) => _set(pressed: false) : null,
          onTapCancel: enabled ? () => _set(pressed: false) : null,
          onTap: widget.onTap,
          onDoubleTap: widget.onDoubleTap,
          onSecondaryTapUp: widget.onSecondaryTapUp,
          // Inside a SelectionArea, labels would otherwise show the text
          // cursor over the control.
          child: enabled
              ? DefaultSelectionStyle.merge(
                  mouseCursor: widget.cursor ?? SystemMouseCursors.click,
                  child: child,
                )
              : child,
        ),
      ),
    );
  }
}

/// A 2px focus ring drawn 2px outside a focused control.
class AppFocusRing extends StatelessWidget {
  const AppFocusRing({
    super.key,
    required this.visible,
    required this.radius,
    required this.color,
    required this.child,
  });

  final bool visible;
  final double radius;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: visible ? _RingPainter(radius, color) : null,
    child: child,
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.radius, this.color);
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).inflate(3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius + 3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.radius != radius || old.color != color;
}
