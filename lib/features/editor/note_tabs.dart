import '../../core/widgets/app_menu_item.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../application/persistence_coordinator.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../application/actions.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/tooltip.dart';
import '../../core/widgets/window_frame.dart';

/// Matches the window caption buttons, which sit at the end of the strip.
const _stripHeight = WindowFrame.buttonsHeight;
const _tabHeight = 34.0;
const _tabWidth = 220.0;

/// Narrowest a tab gets before the strip starts to scroll instead.
const _minTabWidth = 56.0;

/// Width a slot adds around its tab: drop marker and separator.
const _slotExtra = 3.0;

/// Corner radius of the active tab and the size of its flared foot.
const _tabRadius = Rad.md;

Color _stripColor(AppPalette p) => Color.alphaBlend(
  p.isDark ? const Color(0x12FFFFFF) : const Color(0x0A000000),
  p.editorBg,
);

class NoteTabs extends ConsumerStatefulWidget {
  const NoteTabs({super.key, this.reserveCaption = true});

  /// The strip runs to the window's right edge, under the window controls.
  final bool reserveCaption;

  @override
  ConsumerState<NoteTabs> createState() => _NoteTabsState();
}

class _NoteTabsState extends ConsumerState<NoteTabs> {
  final _scroll = ScrollController();
  final _activeKey = GlobalKey();
  String? _revealed;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    final pos = _scroll.position;
    if (pos.maxScrollExtent <= pos.minScrollExtent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      final target = (p.pixels + dy).clamp(
        p.minScrollExtent,
        p.maxScrollExtent,
      );
      if (target != p.pixels) _scroll.jumpTo(target);
    });
  }

  /// Scrolls a newly activated tab into view when the strip overflows.
  void _reveal(String? id) {
    if (id == _revealed) return;
    _revealed = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _activeKey.currentContext;
      if (target == null || !_scroll.hasClients) return;
      Scrollable.ensureVisible(
        target,
        duration: Motion.fast,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      Scrollable.ensureVisible(
        target,
        duration: Motion.fast,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(openNoteProvider), p = context.palette;
    // Titles and locks of the open tabs only, so a body edit does not
    // rebuild the strip.
    final info = ref
        .watch(
          libraryProvider.select(
            (l) => _TabInfo([
              for (final id in state.tabs)
                if (l.notes[id] case final n?) (id, n.displayTitle, n.isLocked),
            ]),
          ),
        )
        .byId;
    final tabs = [...info.keys];
    // One open note needs no tab strip; a separate note window shows a
    // single note without tabs.
    if (tabs.length < 2 || ref.watch(noteWindowProvider) != null) {
      return const SizedBox.shrink();
    }
    final unsaved = ref.watch(unsavedNotesProvider);
    final persistence = ref.watch(persistenceProvider);
    // Obsidian-style tabs: the strip is a shade lighter than the page and
    // the active tab is cut out of it in the page colour, with flared bottom
    // corners so it flows into the editor below.
    final activeIndex = tabs.indexOf(state.current ?? '');
    _reveal(state.current);

    void open(String id) {
      ref.read(persistenceProvider).flushEditors();
      ref.read(openNoteProvider.notifier).open(id);
    }

    return WindowDragArea(
      child: Container(
        height: _stripHeight,
        color: _stripColor(p),
        padding: const EdgeInsets.only(
          left: Sp.md,
          top: _stripHeight - _tabHeight,
        ),
        child: ListenableBuilder(
          listenable: persistence,
          builder: (context, _) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Tabs share the room left of the + and list buttons and shrink
              // together as more open, like Obsidian; past the minimum width
              // the strip scrolls. The buttons and the window controls never
              // move.
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final share =
                              constraints.maxWidth / tabs.length - _slotExtra;
                          final width = share.clamp(_minTabWidth, _tabWidth);
                          return Listener(
                            onPointerSignal: _onWheel,
                            child: SingleChildScrollView(
                              controller: _scroll,
                              scrollDirection: Axis.horizontal,
                              clipBehavior: Clip.none,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (var i = 0; i < tabs.length; i++)
                                    _TabSlot(
                                      key: i == activeIndex ? _activeKey : null,
                                      id: tabs[i],
                                      title: info[tabs[i]]!.$1,
                                      // Separators sit between idle tabs only,
                                      // never beside the active card.
                                      divider:
                                          i != activeIndex &&
                                          i + 1 != activeIndex &&
                                          i != tabs.length - 1,
                                      onDrop: (dragged) => ref
                                          .read(openNoteProvider.notifier)
                                          .moveTab(dragged, i),
                                      child: _NoteTab(
                                        width: width,
                                        title: info[tabs[i]]!.$1,
                                        locked: info[tabs[i]]!.$2,
                                        saveFailed: persistence.hasFailed(
                                          'note:${tabs[i]}',
                                        ),
                                        unsaved:
                                            unsaved.contains(tabs[i]) ||
                                            persistence.isPending(
                                              'note:${tabs[i]}',
                                            ),
                                        active: i == activeIndex,
                                        onOpen: () => open(tabs[i]),
                                        onClose: () {
                                          ref
                                              .read(persistenceProvider)
                                              .flushEditors();
                                          ref
                                              .read(openNoteProvider.notifier)
                                              .closeTab(tabs[i]);
                                        },
                                        onCloseOthers: tabs.length < 2
                                            ? null
                                            : () {
                                                ref
                                                    .read(persistenceProvider)
                                                    .flushEditors();
                                                ref
                                                    .read(
                                                      openNoteProvider.notifier,
                                                    )
                                                    .closeOtherTabs(tabs[i]);
                                              },
                                        onCloseRight: i == tabs.length - 1
                                            ? null
                                            : () {
                                                ref
                                                    .read(persistenceProvider)
                                                    .flushEditors();
                                                ref
                                                    .read(
                                                      openNoteProvider.notifier,
                                                    )
                                                    .closeTabsToRight(tabs[i]);
                                              },
                                        onSplit: i == activeIndex
                                            ? null
                                            : () {
                                                ref
                                                    .read(persistenceProvider)
                                                    .flushEditors();
                                                ref
                                                    .read(
                                                      openNoteProvider.notifier,
                                                    )
                                                    .split(tabs[i]);
                                              },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: Sp.xs, top: 3),
                      child: _StripButton(
                        key: const ValueKey('note-tabs-new'),
                        icon: LucideIcons.plus,
                        tooltip: context.tr('New note'),
                        onPressed: () {
                          ref.read(persistenceProvider).flushEditors();
                          createNoteInContext(
                            ProviderScope.containerOf(context),
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 2, top: 3),
                      child: _TabListButton(
                        tabs: [for (final id in tabs) (id, info[id]!.$1)],
                        current: state.current,
                        onOpen: open,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.reserveCaption)
                const CaptionSpace()
              else
                const SizedBox(width: Sp.md),
            ],
          ),
        ),
      ),
    );
  }
}

/// A plain icon button in the tab strip (new note, tab list).
class _StripButton extends StatelessWidget {
  const _StripButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppTooltip(
      message: tooltip,
      child: AppPressable(
        onTap: onPressed,
        semanticLabel: tooltip,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: st.hovered ? p.menuHover : p.menuHover.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: Icon(
            icon,
            size: 17,
            color: st.hovered ? p.text : p.iconSecondary,
          ),
        ),
      ),
    );
  }
}

/// Lists every open tab, so tabs squeezed to a sliver or scrolled away stay
/// one click away.
class _TabListButton extends StatelessWidget {
  const _TabListButton({
    required this.tabs,
    required this.current,
    required this.onOpen,
  });

  final List<(String, String)> tabs;
  final String? current;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) => _StripButton(
      key: const ValueKey('note-tabs-list'),
      icon: LucideIcons.chevronDown,
      tooltip: context.tr('All tabs'),
      onPressed: () async {
        final box = context.findRenderObject() as RenderBox;
        final overlay =
            Overlay.of(context).context.findRenderObject() as RenderBox;
        final origin = box.localToGlobal(
          Offset(0, box.size.height + 4),
          ancestor: overlay,
        );
        final p = context.palette;
        final id = await showMenu<String>(
          context: context,
          position: RelativeRect.fromRect(
            origin & const Size(1, 1),
            Offset.zero & overlay.size,
          ),
          constraints: const BoxConstraints(minWidth: 220, maxWidth: 320),
          items: [
            for (final (id, title) in tabs)
              AppMenuItem(
                value: id,
                height: 34,
                child: Row(
                  spacing: Sp.sm,
                  children: [
                    Icon(
                      LucideIcons.fileText,
                      size: 15,
                      color: id == current ? p.text : p.textMuted,
                    ),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: id == current
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (id == current)
                      Icon(LucideIcons.check, size: 15, color: p.accent),
                  ],
                ),
              ),
          ],
        );
        if (id != null) onOpen(id);
      },
    ),
  );
}

/// One editor tab. The close button only appears on the active or hovered
/// tab so a row of tabs stays calm; middle-click closes and right-click
/// offers the remaining actions.
class _NoteTab extends StatefulWidget {
  const _NoteTab({
    required this.width,
    required this.title,
    required this.active,
    required this.onOpen,
    this.locked = false,
    this.unsaved = false,
    this.saveFailed = false,
    required this.onClose,
    required this.onSplit,
    this.onCloseOthers,
    this.onCloseRight,
  });
  final double width;
  final String title;
  final bool active;
  final bool locked;

  /// Edits not on disk yet (typing or saving) and a failed save.
  final bool unsaved;
  final bool saveFailed;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final VoidCallback? onSplit, onCloseOthers, onCloseRight;

  @override
  State<_NoteTab> createState() => _NoteTabState();
}

class _NoteTabState extends State<_NoteTab> {
  bool _hover = false;

  Future<void> _menu(Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(at) & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        AppMenuItem(
          value: 'split',
          enabled: widget.onSplit != null,
          height: 38,
          child: Text(context.tr('Open side by side')),
        ),
        AppMenuItem(
          value: 'close',
          height: 38,
          child: Text(context.tr('Close tab')),
        ),
        AppMenuItem(
          value: 'others',
          enabled: widget.onCloseOthers != null,
          height: 38,
          child: Text(context.tr('Close other tabs')),
        ),
        AppMenuItem(
          value: 'right',
          enabled: widget.onCloseRight != null,
          height: 38,
          child: Text(context.tr('Close tabs to the right')),
        ),
      ],
    );
    if (!mounted) return;
    switch (choice) {
      case 'split':
        widget.onSplit?.call();
      case 'close':
        widget.onClose();
      case 'others':
        widget.onCloseOthers?.call();
      case 'right':
        widget.onCloseRight?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final active = widget.active;
    final showClose = active || _hover;
    // A squeezed idle tab gives its close button's room to the title and
    // only shows the button while hovered.
    final narrow = widget.width < 96;
    final keepCloseSpace = !narrow || showClose;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        // Middle click closes, as in browsers and code editors.
        onPointerDown: (e) {
          if (e.buttons == kMiddleMouseButton) widget.onClose();
        },
        child: GestureDetector(
          onSecondaryTapDown: (d) => _menu(d.globalPosition),
          onLongPressStart: (d) => _menu(d.globalPosition),
          child: Tooltip(
            message: widget.title,
            waitDuration: const Duration(milliseconds: 800),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpen,
              // The active tab is painted in the page colour with flared
              // feet; an idle tab only shows a rounded fill on hover.
              child: CustomPaint(
                painter: _TabPainter(
                  active: active,
                  color: active
                      ? p.editorBg
                      : p.menuHover.withValues(
                          alpha: _hover ? p.menuHover.a : 0,
                        ),
                ),
                child: SizedBox(
                  width: widget.width,
                  height: _tabHeight,
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: narrow ? Sp.sm : Sp.md,
                      right: narrow ? Sp.xs : Sp.xs + 2,
                      bottom: 2,
                    ),
                    child: Row(
                      children: [
                        if (widget.locked) ...[
                          Icon(LucideIcons.lock, size: 12, color: p.textFaint),
                          const SizedBox(width: Sp.xs),
                        ],
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: active || _hover ? p.text : p.textMuted,
                              fontSize: Fs.small,
                              fontWeight: active
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if ((widget.unsaved || widget.saveFailed) &&
                            !narrow) ...[
                          const SizedBox(width: Sp.xs + 2),
                          Tooltip(
                            message: context.tr(
                              widget.saveFailed
                                  ? 'Not saved'
                                  : 'Unsaved changes',
                            ),
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: widget.saveFailed ? p.danger : p.warning,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ],
                        if (keepCloseSpace) ...[
                          const SizedBox(width: Sp.xs),
                          // Space is kept while hidden so tabs do not shift
                          // when the pointer moves across them.
                          Opacity(
                            opacity: showClose ? 1 : 0,
                            child: IgnorePointer(
                              ignoring: !showClose,
                              child: Padding(
                                padding: EdgeInsets.zero,
                                child: AppCloseButton(
                                  size: 16,
                                  tooltip: context.tr('Close tab'),
                                  onPressed: widget.onClose,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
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

/// Makes a tab draggable and a drop position for other tabs: dropping a tab
/// here places it at this tab's position.
class _TabSlot extends StatelessWidget {
  const _TabSlot({
    super.key,
    required this.id,
    required this.title,
    required this.onDrop,
    required this.child,
    this.divider = false,
  });

  final String id;
  final String title;
  final bool divider;
  final ValueChanged<String> onDrop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DragTarget<_TabDrag>(
      onWillAcceptWithDetails: (d) => d.data.id != id,
      onAcceptWithDetails: (d) => onDrop(d.data.id),
      builder: (context, candidates, _) => Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: candidates.isEmpty ? Colors.transparent : p.accent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Draggable<_TabDrag>(
              data: _TabDrag(id),
              axis: Axis.horizontal,
              feedback: Material(
                color: p.surface.withValues(alpha: 1),
                elevation: 6,
                borderRadius: BorderRadius.circular(Rad.md),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.md,
                    vertical: Sp.sm,
                  ),
                  child: Text(
                    title,
                    style: TextStyle(color: p.text, fontSize: Fs.small),
                  ),
                ),
              ),
              childWhenDragging: Opacity(opacity: .4, child: child),
              child: child,
            ),
            // Thin separator between idle tabs, kept as space when hidden so
            // tabs do not shift when the active one changes.
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.only(top: (_tabHeight - 16) / 2 - 2),
              color: divider ? p.border : Colors.transparent,
            ),
          ],
        ),
      ),
    );
  }
}

class _TabDrag {
  const _TabDrag(this.id);
  final String id;
}

/// Paints a tab background. The active tab gets rounded shoulders and
/// concave feet that sweep out into the strip, the way browser and Obsidian
/// tabs join the page below; an idle tab is a plain rounded pill.
class _TabPainter extends CustomPainter {
  const _TabPainter({required this.active, required this.color});

  final bool active;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0) return;
    final paint = Paint()..color = color;
    if (!active) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          2,
          2,
          size.width - 2,
          size.height - 4,
          const Radius.circular(Rad.sm),
        ),
        paint,
      );
      return;
    }
    const r = _tabRadius;
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(-r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w + r, h)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_TabPainter old) =>
      old.active != active || old.color != color;
}

/// The open tabs' titles and lock state, compared by value.
class _TabInfo {
  _TabInfo(List<(String, String, bool)> items)
    : byId = {for (final (id, title, locked) in items) id: (title, locked)};
  final Map<String, (String, bool)> byId;
  @override
  bool operator ==(Object other) =>
      other is _TabInfo &&
      mapEquals(byId, other.byId) &&
      listEquals([...byId.keys], [...other.byId.keys]);
  @override
  int get hashCode => Object.hashAll(byId.keys);
}
