import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_palette.dart';
import '../../theme/tokens.dart';
import 'pressable.dart';
import 'tooltip.dart';

/// One row of a [CascadeMenu]: an action, a submenu or a divider.
@immutable
class MenuEntry {
  const MenuEntry(
    this.label, {
    this.icon,
    this.shortcut,
    this.checked = false,
    this.onTap,
    this.children,
  }) : divider = false;

  const MenuEntry.divider()
    : label = '',
      icon = null,
      shortcut = null,
      checked = false,
      onTap = null,
      children = null,
      divider = true;

  final String label;
  final IconData? icon;
  final String? shortcut;
  final bool checked;

  /// Null shows the row as unavailable, unless it has [children].
  final VoidCallback? onTap;
  final List<MenuEntry>? children;
  final bool divider;

  bool get enabled => !divider && (children != null || onTap != null);
}

/// A menu whose submenus open beside their row as soon as the pointer rests
/// on it, with every level staying in view.
///
/// Fills its parent; the panels are placed around [anchor].
class CascadeMenu extends StatefulWidget {
  const CascadeMenu({
    super.key,
    required this.id,
    required this.entries,
    required this.anchor,
    required this.onSelect,
    this.onTapOutside,
    this.keyboard = false,
  });

  /// Prefix of the keys of the panels: `$id-menu`, `$id-submenu`…
  final String id;
  final List<MenuEntry> entries;

  /// Top left corner of the first panel, if there is room for it.
  final Offset anchor;

  /// Called with the action of the chosen row.
  final ValueChanged<VoidCallback> onSelect;
  final VoidCallback? onTapOutside;

  /// Takes the focus, so the arrow keys and Enter work.
  final bool keyboard;

  @override
  State<CascadeMenu> createState() => _CascadeMenuState();
}

class _CascadeMenuState extends State<CascadeMenu> {
  static const _minWidth = 200.0;
  static const _maxWidth = 340.0;
  static const _rowHeight = 30.0;
  static const _gap = 9.0;
  static const _pad = Sp.xs;
  static const _maxDepth = 4;

  /// Index of the open submenu row at each level, outermost first.
  List<int> _path = const [];

  /// The row under the pointer or picked with the arrow keys.
  int _level = 0;
  int? _row;

  Timer? _hover;
  final _scrolls = List.generate(_maxDepth, (_) => ScrollController());

  @override
  void dispose() {
    _hover?.cancel();
    for (final scroll in _scrolls) {
      scroll.dispose();
    }
    super.dispose();
  }

  /// The rows of every level in view.
  List<List<MenuEntry>> get _levels {
    final levels = [widget.entries];
    for (final index in _path) {
      final parent = levels.last;
      final children = index < parent.length ? parent[index].children : null;
      if (children == null) break;
      levels.add(children);
    }
    return levels;
  }

  /// Keeps the submenus open up to [level] and opens [index] below it.
  void _openAt(int level, int? index) {
    final next = [
      ..._path.take(level),
      if (index != null && level + 1 < _maxDepth) index,
    ];
    if (next.join('/') != _path.join('/')) setState(() => _path = next);
  }

  void _enter(int level, int index, MenuEntry entry) {
    setState(() {
      _level = level;
      _row = index;
    });
    _hover?.cancel();
    // Going to an open submenu can cross the rows below its own; those only
    // take over when the pointer stays on them.
    final switching = _path.length > level && _path[level] != index;
    _hover = Timer(Duration(milliseconds: switching ? 180 : 60), () {
      if (mounted) _openAt(level, entry.children == null ? null : index);
    });
  }

  void _exit(int level, int index) {
    if (_level != level || _row != index) return;
    _hover?.cancel();
    setState(() => _row = null);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // The keyboard takes over from a row the pointer just reached.
    _hover?.cancel();
    final key = event.logicalKey;
    final levels = _levels;
    if (_level >= levels.length) _level = levels.length - 1;
    final rows = levels[_level];
    final current = _row != null && _row! < rows.length ? rows[_row!] : null;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final step = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      var next = _row ?? (step > 0 ? -1 : rows.length);
      for (var i = 0; i < rows.length; i++) {
        next = (next + step) % rows.length;
        if (rows[next].enabled) break;
      }
      setState(() => _row = next);
      _openAt(_level, null);
      _reveal(rows, next);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.escape) {
      if (_level == 0) return KeyEventResult.ignored;
      final parent = _path[_level - 1];
      _openAt(_level - 1, null);
      setState(() {
        _level--;
        _row = parent;
      });
      return KeyEventResult.handled;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space;
    if (current?.children case final children?
        when enter || key == LogicalKeyboardKey.arrowRight) {
      final first = children.indexWhere((entry) => entry.enabled);
      _openAt(_level, _row);
      setState(() {
        _level++;
        _row = first < 0 ? null : first;
      });
      return KeyEventResult.handled;
    }
    if (enter) {
      if (current?.onTap case final action?) widget.onSelect(action);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Scrolls a panel that is taller than the window to its row [index].
  void _reveal(List<MenuEntry> rows, int index) {
    final scroll = _scrolls[_level];
    if (!scroll.hasClients) return;
    final top = _offsetOf(rows, index) - _pad;
    final view = scroll.position.viewportDimension;
    if (top < scroll.offset) {
      scroll.jumpTo(top);
    } else if (top + _rowHeight > scroll.offset + view) {
      scroll.jumpTo(top + _rowHeight - view);
    }
  }

  /// Wide enough for the longest row, so no language gets cut off.
  double _widthOf(BuildContext context, List<MenuEntry> entries) {
    final base = Theme.of(context).textTheme.bodyMedium;
    final scaler = MediaQuery.textScalerOf(context);
    double text(String value, double size) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: (base ?? const TextStyle()).copyWith(fontSize: size),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var width = 0.0;
    for (final entry in entries) {
      if (entry.divider) continue;
      final row =
          text(entry.label, Fs.small) +
          (entry.icon == null ? 0 : 25) +
          (entry.checked ? Sp.sm + 14 : 0) +
          (entry.shortcut == null
              ? 0
              : Sp.lg + text(entry.shortcut!, Fs.micro)) +
          (entry.children == null ? 0 : Sp.sm + 14);
      if (row > width) width = row;
    }
    return (width + 2 * (_pad + 1 + Sp.sm) + 2)
        .clamp(_minWidth, _maxWidth)
        .ceilToDouble();
  }

  double _height(List<MenuEntry> entries) =>
      (_pad + 1) * 2 +
      entries.fold(0.0, (h, e) => h + (e.divider ? _gap : _rowHeight));

  double _offsetOf(List<MenuEntry> entries, int index) {
    var y = _pad;
    for (var i = 0; i < index; i++) {
      y += entries[i].divider ? _gap : _rowHeight;
    }
    return y;
  }

  @override
  Widget build(BuildContext context) {
    final levels = _levels;
    final widths = [for (final level in levels) _widthOf(context, level)];
    // Rows are picked with the pointer or by [_onKey], not with Tab.
    final menu = ExcludeFocus(child: _placed(levels, widths));
    // Screen readers get the marked row as the focused one instead.
    return widget.keyboard
        ? Focus(
            autofocus: true,
            includeSemantics: false,
            onKeyEvent: _onKey,
            child: menu,
          )
        : menu;
  }

  Widget _placed(List<List<MenuEntry>> levels, List<double> widths) =>
      LayoutBuilder(
        builder: (context, constraints) {
          const margin = 8.0;
          const overlap = 4.0;
          final availableWidth = constraints.maxWidth - margin * 2;
          final availableHeight = constraints.maxHeight - margin * 2;
          if (availableWidth <= 0 || availableHeight <= 0) {
            return const SizedBox.shrink();
          }
          final maxBottom = constraints.maxHeight - margin;
          return TapRegion(
            onTapOutside: widget.onTapOutside == null
                ? null
                : (_) => widget.onTapOutside!(),
            child: ListenableBuilder(
              listenable: Listenable.merge(_scrolls),
              builder: (context, _) {
                final rects = <Rect>[];
                var toRight = true;
                for (var level = 0; level < levels.length; level++) {
                  final height = _height(
                    levels[level],
                  ).clamp(0.0, availableHeight);
                  final width = widths[level].clamp(0.0, availableWidth);
                  final maxLeft = constraints.maxWidth - margin - width;
                  if (level == 0) {
                    rects.add(
                      Rect.fromLTWH(
                        widget.anchor.dx.clamp(margin, maxLeft),
                        widget.anchor.dy.clamp(margin, maxBottom - height),
                        width,
                        height,
                      ),
                    );
                    continue;
                  }
                  // Each submenu opens beside its parent row, keeping the
                  // direction of the previous level until the window edge.
                  final parent = rects[level - 1];
                  final right = parent.right - overlap;
                  final left = parent.left - width + overlap;
                  if (toRight && right > maxLeft) {
                    toRight = false;
                  } else if (!toRight && left < margin) {
                    toRight = true;
                  }
                  final scroll = _scrolls[level - 1];
                  final top =
                      parent.top +
                      _offsetOf(levels[level - 1], _path[level - 1]) -
                      _pad -
                      (scroll.hasClients ? scroll.offset : 0.0);
                  rects.add(
                    Rect.fromLTWH(
                      (toRight ? right : left).clamp(margin, maxLeft),
                      top.clamp(margin, maxBottom - height),
                      width,
                      height,
                    ),
                  );
                }
                return Stack(
                  children: [
                    for (var level = 0; level < levels.length; level++)
                      Positioned.fromRect(
                        key: ValueKey('${widget.id}-level-$level'),
                        rect: rects[level],
                        child: _panel(context, levels[level], level),
                      ),
                  ],
                );
              },
            ),
          );
        },
      );

  Widget _panel(BuildContext context, List<MenuEntry> entries, int level) {
    final p = context.palette;
    return TweenAnimationBuilder<double>(
      key: ValueKey('panel-${_path.take(level).join('-')}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 120),
      curve: Motion.out,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * -4),
          child: child,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          key: ValueKey(switch (level) {
            0 => '${widget.id}-menu',
            1 => '${widget.id}-submenu',
            _ => '${widget.id}-submenu-$level',
          }),
          padding: const EdgeInsets.all(_pad),
          decoration: BoxDecoration(
            color: p.isDark
                ? Color.alphaBlend(
                    Colors.white.withValues(alpha: .04),
                    p.bgPrimary,
                  )
                : p.bgPrimary,
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(color: p.border),
            boxShadow: p.shadowDropdown,
          ),
          child: SingleChildScrollView(
            controller: _scrolls[level],
            primary: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, entry) in entries.indexed)
                  entry.divider
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: Sp.xs,
                          ),
                          child: Container(height: 1, color: p.separator),
                        )
                      : _rowOf(context, entry, i, level),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowOf(BuildContext context, MenuEntry entry, int index, int level) {
    final p = context.palette;
    final opens = entry.children != null;
    final open = opens && level < _path.length && _path[level] == index;
    final enabled = entry.enabled;
    final marked = enabled && _level == level && _row == index;
    final row = MouseRegion(
      onEnter: (_) => _enter(level, index, entry),
      onExit: (_) => _exit(level, index),
      child: AppPressable(
        onTap: opens
            ? () {
                _hover?.cancel();
                _openAt(level, index);
              }
            : entry.onTap == null
            ? null
            : () => widget.onSelect(entry.onTap!),
        builder: (context, state) => Container(
          height: _rowHeight,
          padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
          decoration: BoxDecoration(
            color: marked || open ? p.menuHover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.btn),
          ),
          child: Row(
            children: [
              if (entry.icon != null) ...[
                Icon(
                  entry.icon,
                  size: 15,
                  color: enabled ? p.iconSecondary : p.textDisabled,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: enabled ? p.text : p.textDisabled,
                    fontSize: Fs.small,
                  ),
                ),
              ),
              if (entry.checked) ...[
                const SizedBox(width: Sp.sm),
                Icon(LucideIcons.check, size: 14, color: p.accentText),
              ],
              if (entry.shortcut != null) ...[
                const SizedBox(width: Sp.lg),
                Text(
                  entry.shortcut!,
                  style: TextStyle(color: p.textFaint, fontSize: Fs.micro),
                ),
              ],
              if (opens) ...[
                const SizedBox(width: Sp.sm),
                Icon(LucideIcons.chevronRight, size: 14, color: p.textMuted),
              ],
            ],
          ),
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        focusable: widget.keyboard && enabled,
        focused: widget.keyboard && marked,
        expanded: opens ? open : null,
        checked: entry.checked ? true : null,
        child: row,
      ),
    );
  }
}

/// A button that opens a [CascadeMenu] below itself.
class CascadeMenuButton extends StatefulWidget {
  const CascadeMenuButton({
    super.key,
    required this.id,
    required this.tooltip,
    required this.entries,
    required this.builder,
  });

  /// See [CascadeMenu.id].
  final String id;
  final String tooltip;
  final ValueGetter<List<MenuEntry>> entries;

  /// Draws the button; `open` while its menu shows.
  final Widget Function(BuildContext context, PressState state, bool open)
  builder;

  @override
  State<CascadeMenuButton> createState() => _CascadeMenuButtonState();
}

class _CascadeMenuButtonState extends State<CascadeMenuButton> {
  bool _open = false;

  Future<void> _show() async {
    final navigator = Navigator.of(context);
    final overlay = navigator.overlay?.context.findRenderObject() as RenderBox?;
    final box = context.findRenderObject() as RenderBox?;
    if (_open || overlay == null || box == null) return;
    setState(() => _open = true);
    final action = await navigator.push(
      _CascadeMenuRoute(
        id: widget.id,
        entries: widget.entries(),
        anchor: box.localToGlobal(
          Offset(0, box.size.height + Sp.xs),
          ancestor: overlay,
        ),
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    action?.call();
  }

  @override
  Widget build(BuildContext context) => AppTooltip(
    message: widget.tooltip,
    child: AppPressable(
      onTap: _show,
      semanticLabel: widget.tooltip,
      builder: (context, state) => AppFocusRing(
        visible: state.focused,
        radius: Rad.md,
        color: context.palette.focusRing,
        child: widget.builder(context, state, _open),
      ),
    ),
  );
}

class _CascadeMenuRoute extends PopupRoute<VoidCallback> {
  _CascadeMenuRoute({
    required this.id,
    required this.entries,
    required this.anchor,
    required this.themes,
    required this.barrierLabel,
  });

  final String id;
  final List<MenuEntry> entries;
  final Offset anchor;
  final CapturedThemes themes;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  // The panels fade in themselves.
  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 100);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    CascadeMenu(
      id: id,
      entries: entries,
      anchor: anchor,
      keyboard: true,
      onSelect: (action) {
        if (isCurrent) navigator?.pop(action);
      },
    ),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: animation, child: child);
}
