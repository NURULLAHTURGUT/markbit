// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../l10n/app_strings.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'kit/pressable.dart';

class SidebarRow extends StatefulWidget {
  const SidebarRow({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.dotColor,
    this.leading,
    this.count,
    this.countLabel = '{title}, {n} notes',
    this.alwaysShowCount = false,
    this.selected = false,
    this.depth = 0,
    this.expanded,
    this.onToggle,
    this.onMenu,
    this.dropActive = false,
  });

  final String label;

  /// Something droppable is hovering over this row.
  final bool dropActive;
  final IconData? icon;
  final Color? iconColor;
  final Color? dotColor;

  /// A custom mark in place of [icon] / [dotColor] (e.g. a tag's emoji).
  final Widget? leading;

  /// Shown at the end of the row while the pointer is over it; never for 0.
  final int? count;

  /// What a screen reader says for a row with a count.
  final String countLabel;

  /// Shows [count] without hovering.
  final bool alwaysShowCount;
  final bool selected;
  final int depth;

  /// `null` = no children; otherwise chevron state.
  final bool? expanded;
  final VoidCallback? onToggle;
  final VoidCallback onTap;
  final void Function(Offset globalPosition)? onMenu;

  @override
  State<SidebarRow> createState() => _SidebarRowState();
}

/// The row's "⋯" button: opens its menu just below the button.
class _MoreButton extends StatefulWidget {
  const _MoreButton({required this.onMenu});
  final void Function(Offset globalPosition) onMenu;

  @override
  State<_MoreButton> createState() => _MoreButtonState();
}

class _MoreButtonState extends State<_MoreButton> {
  bool _hover = false;

  void _open() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    widget.onMenu(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: context.tr('More'),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const ValueKey('sidebar-row-more'),
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          child: Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? p.fill2 : Colors.transparent,
              borderRadius: BorderRadius.circular(Rad.sm),
            ),
            child: Icon(
              LucideIcons.ellipsis,
              size: 14,
              color: _hover ? p.text : p.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarRowState extends State<SidebarRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final height = touch ? 44.0 : Density.row - 2;
    final selected = widget.selected;
    final count = widget.count;
    final fg = p.text;
    final iconFg =
        widget.iconColor ?? (selected ? p.iconPrimary : p.iconSecondary);
    final decoration = widget.dropActive
        ? BoxDecoration(
            color: p.ghostBg,
            borderRadius: BorderRadius.circular(Rad.btn),
            border: Border.all(color: p.accent, width: 1.5),
          )
        : BoxDecoration(
            borderRadius: BorderRadius.circular(Rad.btn),
            color: selected
                ? p.elevated
                : _hover
                ? p.hover
                : Colors.transparent,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.sm, vertical: 1.5),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          onLongPressStart: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          child: Semantics(
            button: true,
            selected: selected,
            label: count == null || count == 0
                ? widget.label
                : context.tr(widget.countLabel, {
                    'title': widget.label,
                    'n': count,
                  }),
            child: AppPressable(
              onTap: widget.onTap,
              pressScale: 1,
              builder: (context, state) => AppFocusRing(
                visible: state.focused,
                radius: Rad.md,
                color: p.focusRing,
                child: AnimatedContainer(
                  duration: Motion.fast,
                  curve: Motion.curve,
                  height: height,
                  decoration: decoration,
                  padding: EdgeInsets.only(
                    left: Sp.sm + widget.depth * Sp.lg,
                    right: Sp.sm,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: Density.icon,
                        height: Density.icon,
                        child: widget.expanded != null && (_hover || touch)
                            ? GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onToggle,
                                child: AnimatedRotation(
                                  turns: widget.expanded! ? .25 : 0,
                                  duration: Motion.normal,
                                  child: Icon(
                                    LucideIcons.chevronRight,
                                    size: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                              )
                            : widget.leading != null
                            ? Center(child: widget.leading)
                            : widget.dotColor != null
                            ? Center(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: widget.dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const SizedBox.square(
                                    dimension: Sp.sm,
                                  ),
                                ),
                              )
                            : Icon(
                                widget.icon,
                                size: Density.icon,
                                color: iconFg,
                              ),
                      ),
                      const SizedBox(width: Sp.sm),
                      Expanded(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg,
                            fontSize: Fs.small,
                            height: Fs.lineHeight(Fs.small),
                            fontWeight: selected
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (count != null &&
                          count > 0 &&
                          (widget.alwaysShowCount || _hover))
                        Text(
                          '$count',
                          style: TextStyle(
                            color: p.textFaint,
                            fontSize: Fs.caption,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      // The same actions as a right-click, for people who
                      // do not think to right-click; only while hovered.
                      if (widget.onMenu != null && _hover)
                        Padding(
                          padding: const EdgeInsets.only(left: Sp.xs),
                          child: _MoreButton(onMenu: widget.onMenu!),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
