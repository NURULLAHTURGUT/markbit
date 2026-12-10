import 'kit/tooltip.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'kit/pressable.dart';

/// Compact icon button with a proper hit target (44dp on touch platforms,
/// 28dp with pointer input), hover/press feedback and a tooltip that doubles
/// as the accessibility label.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.size = Density.icon,
    this.color,
    this.boxSize,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;
  final Color? color;
  final double? boxSize;

  /// A quiet toolbar icon: no fill at rest, the menu hover fill (radius 6)
  /// on hover, a press to 94%, and the soft accent wash when [active].
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final box = boxSize ?? (touch ? 44.0 : Density.controlSm);

    return AppTooltip(
      message: tooltip,
      child: AppPressable(
        onTap: onPressed,
        pressScale: 1,
        semanticLabel: tooltip,
        builder: (context, s) {
          final fg =
              color ??
              (active
                  ? p.ghostFg
                  : s.disabled
                  ? p.iconQuaternary
                  : (s.hover ? p.iconPrimary : p.iconSecondary));
          return AppFocusRing(
            visible: s.focused,
            radius: Rad.sm,
            color: p.focusRing,
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              width: box,
              height: box,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Rad.sm),
                color: active
                    ? (s.hover ? p.ghostHover : p.ghostBg)
                    : s.press
                    ? p.bgTertiary
                    : s.hover
                    ? p.hover
                    : p.hover.withValues(alpha: 0),
              ),
              child: Icon(icon, size: size, color: fg),
            ),
          );
        },
      ),
    );
  }
}
