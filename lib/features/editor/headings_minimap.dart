import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../domain/markdown_utils.dart';
import 'editor_popover.dart';
import 'heading_bookmark_button.dart';
import 'note_column.dart';

class HeadingsMinimap extends StatefulWidget {
  const HeadingsMinimap({
    super.key,
    required this.body,
    this.enabled = true,
    this.noteId,
    required this.scrollChanges,
    required this.activeHeading,
    required this.pinned,
    this.onDismiss,
    this.tapRegionGroupId,
    this.column = NoteColumn.of,
    required this.onJump,
    required this.child,
  });

  final ValueNotifier<String> body;
  final bool enabled;
  final String? noteId;
  final Listenable scrollChanges;
  final int? Function(List<Heading>) activeHeading;
  final bool pinned;
  final VoidCallback? onDismiss;
  final Object? tapRegionGroupId;

  /// Where the text starts in a pane of a given width. The marks at the edge
  /// only show where they do not cover the text, its line numbers or its
  /// block buttons; the pinned list opens either way.
  final NoteColumn Function(double width) column;
  final ValueChanged<int> onJump;
  final Widget child;

  @override
  State<HeadingsMinimap> createState() => _HeadingsMinimapState();
}

class _HeadingsMinimapState extends State<HeadingsMinimap> {
  static const _dashHeight = 9.0;
  static const _railWidth = 24.0;
  static const _left = Sp.md;
  static const _cardGap = Sp.xs;
  static const _maximumDashes = 40;
  static const _minCardWidth = 160.0;

  final _rows = ScrollController();
  final _active = ValueNotifier<int?>(null);
  final _defaultTapGroup = Object();
  List<Heading> _headings = const [];
  String? _parsed;
  bool _scheduled = false;
  bool _retainCard = false;
  bool _overlaps = false;
  int? _openingLine;
  Timer? _timer;
  double? _pointerY;

  Object get _tapGroup => widget.tapRegionGroupId ?? _defaultTapGroup;

  /// Pointer position over the rail, for the dock-style magnification.
  final _hoverY = ValueNotifier<double?>(null);

  @override
  void initState() {
    super.initState();
    widget.scrollChanges.addListener(_scheduleActive);
    HardwareKeyboard.instance.addHandler(_handleKey);
    _retainCard = widget.pinned;
  }

  @override
  void didUpdateWidget(covariant HeadingsMinimap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollChanges != oldWidget.scrollChanges) {
      oldWidget.scrollChanges.removeListener(_scheduleActive);
      widget.scrollChanges.addListener(_scheduleActive);
    }
    if (oldWidget.pinned != widget.pinned) {
      _timer?.cancel();
      if (widget.pinned) {
        _pointerY = null;
        _openingLine = _active.value;
        _retainCard = true;
        _alignRows();
      }
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    widget.scrollChanges.removeListener(_scheduleActive);
    _timer?.cancel();
    _active.dispose();
    _hoverY.dispose();
    _rows.dispose();
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        widget.pinned &&
        _overlaps &&
        widget.onDismiss != null &&
        mounted &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      widget.onDismiss!();
      return true;
    }
    return false;
  }

  void _scheduleActive() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _active.value = widget.activeHeading(_headings);
    });
  }

  void _alignRows() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_rows.hasClients) return;
      final active = _headings.indexWhere(
        (heading) => heading.line == _active.value,
      );
      if (active < 0) return;
      final position = _rows.position;
      _rows.jumpTo(
        (active * Density.row - (position.viewportDimension - Density.row) / 2)
            .clamp(0.0, position.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: widget.body,
    child: widget.child,
    builder: (context, body, child) {
      if (body != _parsed) {
        _parsed = body;
        _headings = extractHeadings(body);
      }

      return LayoutBuilder(
        builder: (context, constraints) {
          _scheduleActive();
          final size = constraints.biggest;
          return Stack(
            fit: StackFit.expand,
            children: [
              child!,
              if (widget.enabled && _headings.length >= 2)
                ValueListenableBuilder<int?>(
                  valueListenable: _active,
                  builder: (context, active, _) =>
                      _overlay(context, size, active),
                ),
            ],
          );
        },
      );
    },
  );

  Widget _overlay(BuildContext context, Size size, int? active) {
    final dashCount = _headings.length.clamp(2, _maximumDashes);
    final sample = [
      for (var i = 0; i < dashCount; i++)
        ((i * (_headings.length - 1)) / (dashCount - 1)).round(),
    ];
    final activeIndex = _headings.indexWhere(
      (heading) => heading.line == active,
    );
    if (activeIndex >= 0 && !sample.contains(activeIndex)) {
      var closest = 1;
      for (var i = 2; i < sample.length - 1; i++) {
        if ((sample[i] - activeIndex).abs() <
            (sample[closest] - activeIndex).abs()) {
          closest = i;
        }
      }
      sample[closest] = activeIndex;
    }

    final open = widget.pinned;
    final column = widget.column(size.width);
    final rail = column.fitsRail;
    final cardLeft = rail ? _left + _railWidth + _cardGap : _left;
    final cardHeight = (size.height * .6).clamp(
      0.0,
      _headings.length * Density.row + 2 * Rad.sm,
    );
    // Beside the text when it fits there, over the block buttons that only
    // show on hover. Over the text, Esc or clicking outside dismisses the
    // pinned card.
    final beside = column.left - Sp.md - cardLeft;
    _overlaps = beside < _minCardWidth;
    final cardWidth = (_overlaps ? size.width - cardLeft - Sp.sm : beside)
        .clamp(0.0, 280.0);
    final dismissible = open && _overlaps && widget.onDismiss != null;
    final railHeight = (dashCount * _dashHeight).clamp(0.0, size.height);
    final railTop = (size.height - railHeight) / 2;
    final pointer = railTop + (_pointerY ?? railHeight / 2);
    final openingIndex = _headings.indexWhere(
      (heading) => heading.line == _openingLine,
    );
    final targetRow =
        ((openingIndex < 0 ? 0 : openingIndex) * Density.row +
                Density.row / 2 +
                Rad.sm)
            .clamp(
              Density.row / 2,
              (cardHeight / 2).clamp(Density.row / 2, double.infinity),
            );
    final cardTop = (pointer - targetRow).clamp(0.0, size.height - cardHeight);

    return Stack(
      children: [
        if (cardWidth > 0 && cardHeight >= Density.row)
          Positioned(
            left: cardLeft,
            top: cardTop,
            width: cardWidth,
            height: cardHeight,
            child: IgnorePointer(
              ignoring: !open,
              child: ExcludeFocus(
                excluding: !open,
                child: ExcludeSemantics(
                  excluding: !open,
                  child: AnimatedOpacity(
                    opacity: open ? 1 : 0,
                    duration: Motion.fast,
                    curve: Motion.out,
                    onEnd: () {
                      if (!widget.pinned && _retainCard) {
                        setState(() => _retainCard = false);
                      }
                    },
                    child: _retainCard
                        ? TapRegion(
                            groupId: _tapGroup,
                            onTapOutside: dismissible
                                ? (_) => widget.onDismiss!()
                                : null,
                            child: EditorPopoverSurface(
                              key: const ValueKey('headings-minimap-card'),
                              radius: Rad.lg,
                              child: ScrollConfiguration(
                                behavior: ScrollConfiguration.of(
                                  context,
                                ).copyWith(scrollbars: false),
                                child: Scrollbar(
                                  controller: _rows,
                                  thickness: 3,
                                  child: ListView.builder(
                                    controller: _rows,
                                    primary: false,
                                    padding: EdgeInsets.zero,
                                    itemExtent: Density.row,
                                    itemCount: _headings.length,
                                    itemBuilder: (context, index) =>
                                        _row(context, _headings[index], active),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        if (rail)
          Positioned(
            key: const ValueKey('headings-minimap'),
            left: _left,
            top: railTop,
            width: _railWidth,
            height: railHeight,
            child: TapRegion(
              groupId: _tapGroup,
              child: MouseRegion(
                onEnter: (event) {
                  if (!open) _pointerY = event.localPosition.dy;
                  _hoverY.value = event.localPosition.dy;
                },
                onHover: (event) {
                  if (!open) _pointerY = event.localPosition.dy;
                  _hoverY.value = event.localPosition.dy;
                },
                onExit: (_) {
                  _hoverY.value = null;
                },
                child: ValueListenableBuilder<double?>(
                  valueListenable: _hoverY,
                  builder: (context, hoverY, _) => ListView(
                    padding: EdgeInsets.zero,
                    primary: false,
                    physics: railHeight < dashCount * _dashHeight
                        ? const ClampingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    children: [
                      for (var i = 0; i < sample.length; i++)
                        _dash(context, sample[i], i, hoverY, active),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (rail && !open)
          ValueListenableBuilder<double?>(
            valueListenable: _hoverY,
            builder: (context, hoverY, _) {
              if (hoverY == null) return const SizedBox.shrink();
              final position = (hoverY / _dashHeight).floor().clamp(
                0,
                sample.length - 1,
              );
              final heading = _headings[sample[position]];
              const height = 26.0;
              final top = (railTop + (position + .5) * _dashHeight - height / 2)
                  .clamp(
                    0.0,
                    (size.height - height).clamp(0.0, double.infinity),
                  );
              return Positioned(
                left: _left + _railWidth + _cardGap,
                top: top,
                height: height,
                child: IgnorePointer(
                  child: _label(context, heading, heading.line == active),
                ),
              );
            },
          ),
      ],
    );
  }

  /// One rail dash. At rest every dash has the same short length; under the
  /// pointer the dashes swell like a dock, the hovered one the most and its
  /// neighbours a little less the further away they are.
  Widget _dash(
    BuildContext context,
    int index,
    int position,
    double? hoverY,
    int? active,
  ) {
    final p = context.palette;
    final heading = _headings[index];
    final selected = heading.line == active;
    var width = 10.0;
    if (hoverY != null) {
      final distance = (hoverY - (position + .5) * _dashHeight) / _dashHeight;
      width += 12 * math.exp(-distance * distance / 3);
    }
    return AppPressable(
      key: ValueKey('heading-dash-${heading.line}'),
      semanticLabel: context.tr('Jump to {heading}', {'heading': heading.text}),
      selected: selected,
      pressScale: 1,
      onTap: () => widget.onJump(heading.line),
      builder: (context, state) => Container(
        height: _dashHeight,
        alignment: Alignment.centerLeft,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          height: 2,
          width: width,
          decoration: BoxDecoration(
            color: selected || state.focused
                ? p.text
                : p.textFaint.withValues(alpha: .8),
            borderRadius: BorderRadius.circular(1),
          ),
        ),
      ),
    );
  }

  /// The single heading name shown next to the hovered dash.
  Widget _label(BuildContext context, Heading heading, bool selected) {
    final p = context.palette;
    return ConstrainedBox(
      key: const ValueKey('headings-minimap-label'),
      constraints: const BoxConstraints(maxWidth: 260),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm + 2),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: p.elevated,
          borderRadius: BorderRadius.circular(Rad.sm),
          border: Border.all(color: p.border),
          boxShadow: p.shadowDropdown,
        ),
        child: Text(
          heading.text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? p.text : p.textMuted,
            fontSize: Fs.small,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, Heading heading, int? active) {
    final p = context.palette;
    final selected = heading.line == active;
    final emphasized = selected || heading.level == 1;
    return AppPressable(
      selected: selected,
      onTap: () => widget.onJump(heading.line),
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Rad.sm),
          color: state.hover || state.focused ? p.menuHover : null,
        ),
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            if (selected)
              Positioned(
                left: 0,
                top: Sp.xs,
                bottom: Sp.xs,
                child: Container(
                  width: 2,
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.only(
                left: Sp.sm + (heading.level - 1) * 14.0,
                right: widget.noteId == null ? Sp.sm : 32,
              ),
              child: Text(
                heading.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: emphasized ? p.text : p.textMuted,
                  fontSize: Fs.small,
                  fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (widget.noteId case final id?)
              Positioned(
                right: 2,
                child: HeadingBookmarkButton(
                  noteId: id,
                  heading: heading,
                  headings: _headings,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
