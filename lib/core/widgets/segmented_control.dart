// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import 'kit/pressable.dart';

/// One option of a [SegmentedControl]: a label, an icon, or both.
class Segment<T> {
  const Segment({
    required this.value,
    this.label,
    this.icon,
    this.tooltip,
    this.count,
    this.enabled = true,
  }) : assert(label != null || icon != null);
  final T value;
  final String? label;
  final IconData? icon;
  final int? count;
  final bool enabled;

  /// Accessible name and hover text; defaults to [label].
  final String? tooltip;
}

/// Compact tabs with an animated thumb and optional nonzero counts.
class SegmentedControl<T> extends StatefulWidget {
  const SegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = Density.controlSm,
    this.expand = false,
  });

  final List<Segment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// Outer height, track padding included.
  final double height;

  /// Stretch the segments to fill the available width.
  final bool expand;

  @override
  State<SegmentedControl<T>> createState() => _SegmentedControlState<T>();
}

class _SegmentedControlState<T> extends State<SegmentedControl<T>> {
  final _track = GlobalKey();
  final List<GlobalKey> _keys = [];
  Rect? _thumb;

  void _measure() {
    if (!mounted) return;
    final i = widget.segments.indexWhere((s) => s.value == widget.selected);
    final track = _track.currentContext?.findRenderObject() as RenderBox?;
    if (i < 0 || i >= _keys.length || track == null) {
      if (_thumb != null) setState(() => _thumb = null);
      return;
    }
    final box = _keys[i].currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final offset = box.localToGlobal(Offset.zero, ancestor: track);
    final rect = offset & box.size;
    if (rect != _thumb) setState(() => _thumb = rect);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    while (_keys.length < widget.segments.length) {
      _keys.add(GlobalKey());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final inner = widget.height - 4;
    final children = <Widget>[
      for (var i = 0; i < widget.segments.length; i++) ...[
        if (i > 0) const SizedBox(width: 2),
        _wrap(
          _SegmentButton<T>(
            key: _keys[i],
            segment: widget.segments[i],
            selected: widget.segments[i].value == widget.selected,
            height: inner,
            onTap: () => widget.onChanged(widget.segments[i].value),
          ),
        ),
      ],
    ];
    final thumb = _thumb;
    return Semantics(
      container: true,
      child: Container(
        key: _track,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.fill,
          borderRadius: BorderRadius.circular(Rad.btn),
        ),
        child: Stack(
          children: [
            if (thumb != null)
              AnimatedPositioned(
                duration: Motion.normal,
                curve: Motion.curve,
                left: thumb.left - 2,
                top: thumb.top - 2,
                width: thumb.width,
                height: thumb.height,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.isDark ? p.elevated : p.surface,
                    borderRadius: BorderRadius.circular(Rad.sm),
                    border: p.isDark ? null : Border.all(color: p.border),
                  ),
                ),
              ),
            widget.expand
                ? Row(children: children)
                : Row(mainAxisSize: MainAxisSize.min, children: children),
          ],
        ),
      ),
    );
  }

  Widget _wrap(Widget w) => widget.expand ? Expanded(child: w) : w;
}

class _SegmentButton<T> extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.segment,
    required this.selected,
    required this.height,
    required this.onTap,
  });

  final Segment<T> segment;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final label = segment.label;
    final iconOnly = label == null;
    Widget child = AppPressable(
      onTap: segment.enabled ? onTap : null,
      pressScale: 1,
      selected: selected,
      semanticLabel: [
        segment.tooltip ?? label,
        if ((segment.count ?? 0) > 0) '${segment.count}',
      ].nonNulls.join(' '),
      builder: (context, s) {
        final fg = !segment.enabled
            ? p.textFaint.withValues(alpha: .5)
            : selected || s.hover
            ? p.text
            : p.textMuted;
        return Container(
          height: height,
          constraints: BoxConstraints(minWidth: iconOnly ? height + 4 : 0),
          padding: EdgeInsets.symmetric(horizontal: iconOnly ? Sp.xs : Sp.sm),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (segment.icon != null) Icon(segment.icon, size: 16, color: fg),
              if (segment.icon != null && label != null)
                const SizedBox(width: 6),
              if (label != null)
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.normal,
                    style: TextStyle(
                      fontFamily: AppTheme.uiFont,
                      color: fg,
                      fontSize: Fs.caption,
                      height: Fs.lineHeight(Fs.caption),
                      fontWeight: FontWeight.w500,
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if ((segment.count ?? 0) > 0) ...[
                const SizedBox(width: Sp.xs),
                Text(
                  '${segment.count}',
                  style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                ),
              ],
            ],
          ),
        );
      },
    );
    final tip = iconOnly ? segment.tooltip : null;
    return tip == null ? child : Tooltip(message: tip, child: child);
  }
}
