import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/app_palette.dart';
import 'kit/pressable.dart';
import 'tag_glyph.dart';

/// Small rounded label tinted with the tag colour.
class TagChip extends StatefulWidget {
  const TagChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.onTap,
    this.onRemove,
    this.dense = true,
    this.property = false,
  });

  final String label;
  final Color color;

  /// The tag's mark (see `TagIconSpec`); null shows no mark.
  final String? icon;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final bool dense;
  final bool property;

  @override
  State<TagChip> createState() => _TagChipState();
}

class _TagChipState extends State<TagChip> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = widget.color;
    final bg = color.withValues(alpha: .14);
    final backdrop = Color.alphaBlend(bg, p.editorBg);
    final target = p.isDark ? Colors.white : Colors.black;
    double contrast(Color candidate) {
      final a = candidate.computeLuminance();
      final b = backdrop.computeLuminance();
      return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    }

    var fg = color.withValues(alpha: 1);
    for (var step = 1; step <= 10 && contrast(fg) < 4.5; step++) {
      fg = Color.lerp(color.withValues(alpha: 1), target, step / 10)!;
    }
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final reveal = _hover || _focused || touch;

    if (widget.property) fg = p.textMuted;

    Widget chip = Container(
      height: widget.property || !widget.dense ? 26 : 22,
      padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
      decoration: Squircle.decoration(
        Rad.sm,
        color: widget.property ? (_hover || _focused ? p.hover : null) : bg,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.icon != null) ...[
            TagGlyph(
              spec: widget.icon,
              color: widget.property ? color : fg,
              size: Density.iconSm,
            ),
            const SizedBox(width: Sp.xs),
          ] else if (widget.property) ...[
            Icon(LucideIcons.tag, size: Density.iconSm, color: fg),
            const SizedBox(width: Sp.xs),
          ],
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: Fs.caption,
                fontWeight: widget.property ? FontWeight.w400 : FontWeight.w500,
              ),
            ),
          ),
          if (widget.onRemove case final remove?)
            SizedBox(
              width: reveal ? Sp.xs + Density.iconSm : 0,
              child: Focus(
                canRequestFocus: false,
                onFocusChange: (value) => setState(() => _focused = value),
                child: AppPressable(
                  onTap: remove,
                  semanticLabel: MaterialLocalizations.of(
                    context,
                  ).deleteButtonTooltip,
                  builder: (context, state) => AppFocusRing(
                    visible: state.focused,
                    radius: Rad.xs,
                    color: p.focusRing,
                    child: Opacity(
                      opacity: reveal ? 1 : 0,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Icon(
                          LucideIcons.x,
                          size: Density.iconSm,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (widget.onTap != null) {
      final content = chip;
      chip = AppPressable(
        onTap: widget.onTap,
        pressScale: 1,
        builder: (_, _) => content,
      );
    }
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: chip,
    );
  }
}
