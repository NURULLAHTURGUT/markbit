// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// A menu row: a 32px row (px 8, py 6) whose hover highlight is a
/// 10px rounded shape inset from the menu edge.
///
/// With [checked] set, a check mark column is shown in front of [child]
/// (replaces `CheckedPopupMenuItem`).
class AppMenuItem<T> extends PopupMenuItem<T> {
  const AppMenuItem({
    super.key,
    super.value,
    super.onTap,
    super.enabled,
    super.height = Density.row,
    super.padding = const EdgeInsets.symmetric(horizontal: Sp.sm),
    super.textStyle,
    super.labelTextStyle,
    super.mouseCursor,
    this.checked,
    required super.child,
  });

  /// Null: a plain item. Otherwise shows a check mark when true.
  final bool? checked;

  @override
  PopupMenuItemState<T, AppMenuItem<T>> createState() => _AppMenuItemState<T>();
}

class _AppMenuItemState<T> extends PopupMenuItemState<T, AppMenuItem<T>> {
  @override
  Widget? buildChild() {
    final child = super.buildChild() ?? const SizedBox.shrink();
    final checked = widget.checked;
    if (checked == null) return child;
    return Row(
      children: [
        SizedBox(
          width: 26,
          child: checked
              ? Icon(
                  LucideIcons.check,
                  size: 16,
                  color: context.palette.accentText,
                )
              : null,
        ),
        Expanded(child: child),
      ],
    );
  }

  // Menu row: radius 10, the dropdown hover fill, rows 4px apart.
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Material(
      type: MaterialType.transparency,
      shape: Squircle.border(Rad.md),
      clipBehavior: Clip.antiAlias,
      child: super.build(context),
    ),
  );
}
