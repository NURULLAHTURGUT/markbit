import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import '../dialogs/calendar_view.dart';
import '../dialogs/task_dashboard.dart';
import '../graph/graph_view.dart';
import '../templates/templates_page.dart';
import '../today/today_page.dart';
import '../../core/l10n/app_strings.dart';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/actions.dart';
import '../../application/providers.dart';
import '../../application/shortcuts.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/ui_providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/resize_handle.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/note.dart';
import '../command_palette/command_palette.dart';
import '../editor/note_editor.dart';
import '../canvas/canvas_home.dart';
import '../canvas/canvas_note.dart' show canvasFocusProvider;
import '../notelist/note_list_pane.dart';
import '../notelist/notes_overview.dart';
import '../settings/settings_dialog.dart';
import '../backdrop/ascii_backdrop.dart';
import '../sidebar/sidebar.dart';
import 'library_host.dart';
import 'note_file_drop.dart';
import '../../core/widgets/motion.dart';

/// Root screen. Adapts between a three-pane desktop layout, a two-pane
/// tablet layout (sidebar in a drawer) and a single-pane phone layout.
class WorkspacePage extends ConsumerStatefulWidget {
  const WorkspacePage({super.key});

  @override
  ConsumerState<WorkspacePage> createState() => _WorkspacePageState();
}

class _WorkspacePageState extends ConsumerState<WorkspacePage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // Pane widths live in notifiers so a resize drag only re-lays out the
  // pane edge; the sidebar, list and editor widgets are not rebuilt.
  late final ValueNotifier<double> _sidebarW;
  late final ValueNotifier<double> _listW;

  /// The editor laid over the note list on narrow windows; completes when
  /// it closes.
  Future<void>? _editorRoute;
  final _scope = FocusScopeNode(debugLabel: 'workspace');
  Timer? _midnight;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _dayChanged);
    _waitForMidnight();
    // Starting with the last note on a narrow window opens it over the list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          !ref.read(notesOverviewProvider) &&
          ref.read(openNoteIdProvider) != null &&
          MediaQuery.sizeOf(context).width < Breakpoints.compact) {
        _openEditorRoute();
      }
    });
    final s = ref.read(settingsProvider);
    _sidebarW = ValueNotifier(s.sidebarWidth);
    _listW = ValueNotifier(s.listWidth);
    FocusManager.instance.addListener(_keepShortcutFocus);
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle.dispose();
    FocusManager.instance.removeListener(_keepShortcutFocus);
    _sidebarW.dispose();
    _listW.dispose();
    _scope.dispose();
    super.dispose();
  }

  void _waitForMidnight() {
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight?.cancel();
    _midnight = Timer(
      next.difference(now) + const Duration(seconds: 1),
      _dayChanged,
    );
  }

  void _dayChanged() {
    if (!mounted) return;
    ref.invalidate(todayProvider);
    _waitForMidnight();
  }

  /// Keeps keyboard focus at or below [_scope] while this page is on top,
  /// so the app shortcuts above it always receive key events — also after
  /// focus was dropped entirely or moved to the route's own scope.
  void _keepShortcutFocus() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && !_scope.ancestors.contains(primary)) return;
    scheduleMicrotask(() {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      final now = FocusManager.instance.primaryFocus;
      if (now == null || _scope.ancestors.contains(now)) {
        _scope.requestFocus();
      }
    });
  }

  Map<ShortcutActivator, VoidCallback> _bindings() {
    final container = ProviderScope.containerOf(context);
    final keys = ref.watch(shortcutsProvider);
    void Function() view(ViewMode m) =>
        () => ref.read(viewModeProvider.notifier).set(m);
    // Rebindable actions (Settings -> Keyboard shortcuts); editor-only
    // ones are handled by the editor itself.
    final actions = <AppShortcut, VoidCallback>{
      AppShortcut.newNote: _newNote,
      AppShortcut.newCodeNote: () => createNoteInContext(
        container,
        kind: NoteKind.code,
        language: 'python',
      ),
      AppShortcut.commandPalette: () =>
          showCommandPalette(context, mode: CommandPaletteMode.commands),
      AppShortcut.quickOpen: () =>
          showCommandPalette(context, mode: CommandPaletteMode.notes),
      AppShortcut.findNotes: () => _find(false),
      AppShortcut.replace: () => _find(true),
      AppShortcut.toggleSidebar: () => ref.read(layoutActionsProvider).cycle(),
      AppShortcut.focusMode: () =>
          ref.read(focusModeProvider.notifier).toggle(),
      AppShortcut.aiAssistant: () =>
          ref.read(aiPanelVisibleProvider.notifier).toggle(),
      AppShortcut.settings: () => showSettingsDialog(context),
      AppShortcut.viewEditor: view(ViewMode.live),
      AppShortcut.viewSplit: view(ViewMode.split),
      AppShortcut.viewPreview: view(ViewMode.preview),
      AppShortcut.viewSource: view(ViewMode.edit),
      AppShortcut.previousNote: () =>
          ref.read(openNoteProvider.notifier).back(),
      AppShortcut.nextNote: () => ref.read(openNoteProvider.notifier).forward(),
      AppShortcut.nextTab: () => _cycleTab(1),
      AppShortcut.previousTab: () => _cycleTab(-1),
      AppShortcut.closeTab: _closeTab,
      AppShortcut.reopenTab: () {
        ref.read(persistenceProvider).flushEditors();
        ref.read(openNoteProvider.notifier).reopenClosedTab();
      },
    };
    // Steps of 10%; null resets to 100%.
    void zoom(double? delta) => ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            uiScale: delta == null
                ? 1
                : (((s.uiScale + delta) * 10).round() / 10).clamp(.8, 1.5),
          ),
        );
    return {
      // Interface zoom (fixed; by character so it works on any layout).
      for (final key in FixedShortcut.zoomIn.activators) key: () => zoom(.1),
      for (final key in FixedShortcut.zoomOut.activators) key: () => zoom(-.1),
      FixedShortcut.resetZoom.activators.single: () => zoom(null),
      // Alt+1..9 jump to a tab (fixed).
      for (final (i, key) in FixedShortcut.goToTab.activators.indexed)
        key: () => _openTab(i),
      for (final e in actions.entries)
        if (keys[e.key] case final combo? when combo.isBound)
          combo.activator: e.value,
      FixedShortcut.escape.activators.single: () {
        if (ref.read(focusModeProvider)) {
          ref.read(focusModeProvider.notifier).set(false);
        }
      },
    };
  }

  /// Keeps the peeking sidebar open: shows it inline again.
  void _pinSidebar() {
    if (ref.read(noteListVisibleProvider)) {
      ref.read(focusModeProvider.notifier).set(false);
      ref.read(sidebarVisibleProvider.notifier).set(true);
    } else {
      ref.read(layoutActionsProvider).apply(WorkspaceLayout.sidebarNote);
    }
  }

  void _cycleTab(int delta) {
    ref.read(persistenceProvider).flushEditors();
    ref.read(openNoteProvider.notifier).cycleTab(delta);
  }

  void _openTab(int index) {
    ref.read(persistenceProvider).flushEditors();
    ref.read(openNoteProvider.notifier).openTabAt(index);
  }

  void _closeTab() {
    final id = ref.read(openNoteIdProvider);
    if (id == null) return;
    ref.read(persistenceProvider).flushEditors();
    ref.read(openNoteProvider.notifier).closeTab(id);
  }

  void _newNote() {
    createNoteInContext(ProviderScope.containerOf(context));
    if (MediaQuery.sizeOf(context).width < Breakpoints.compact) {
      _openEditorRoute();
    }
  }

  void _find(bool replace) {
    // Pages have no note search field of their own.
    if (ref.read(appPageProvider) != null) {
      showCommandPalette(context, mode: CommandPaletteMode.notes);
      return;
    }
    final open = ref.read(openNoteIdProvider);
    if (open == null ||
        ref.read(noteProvider(open))?.kind == NoteKind.canvas ||
        ref.read(notesOverviewProvider)) {
      ref.read(filterFocusProvider).requestFocus();
      return;
    }
    final id = ref.read(activeEditorNoteIdProvider);
    if (id == null) return;
    ref.read(noteUiProvider(id).notifier).showFind(replace: replace);
  }

  void _persistWidths() {
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            sidebarWidth: _sidebarW.value,
            listWidth: _listW.value,
          ),
        );
  }

  Future<void> _openEditorRoute() => _editorRoute ??= Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const _MobileEditorPage()))
      .whenComplete(() => _editorRoute = null);

  /// Narrow windows show one thing at a time: a note opened from a page lies
  /// over it, and closing the note leads back to the page.
  Future<void> _pageChanged(AppPage? previous, AppPage? page) async {
    // The note is set right after its page has made way.
    await Future<void>.microtask(() {});
    if (!mounted || MediaQuery.sizeOf(context).width >= Breakpoints.compact) {
      return;
    }
    if (page != null) {
      if (_editorRoute != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      return;
    }
    if (previous == null ||
        ref.read(notesOverviewProvider) ||
        ref.read(openNoteIdProvider) == null) {
      return;
    }
    await _openEditorRoute();
    if (mounted &&
        !ref.read(notesOverviewProvider) &&
        MediaQuery.sizeOf(context).width < Breakpoints.compact) {
      ref.read(appPageProvider.notifier).show(previous);
    }
  }

  Widget _page(AppPage page, VoidCallback onNavigation) => AppPageHost(
    onNavigation: onNavigation,
    child: switch (page) {
      AppPage.today => const TodayPage(),
      AppPage.tasks => const TaskDashboard(),
      AppPage.calendar => const CalendarView(),
      AppPage.graph => const GraphView(),
      AppPage.templates => const TemplatesPage(),
    },
  );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Closing (or trashing) the last open note leaves focus mode, so the
    // sidebar and note list come back.
    ref.listen<String?>(openNoteIdProvider, (_, id) {
      if (id == null && ref.read(focusModeProvider)) {
        ref.read(focusModeProvider.notifier).set(false);
      }
    });
    ref.listen<AppPage?>(appPageProvider, _pageChanged);

    return CallbackShortcuts(
      bindings: _bindings(),
      // A scope (not a plain Focus) so that when a text field gives up focus
      // — clicking outside it, closing a note — focus falls back here, below
      // the shortcuts, instead of to the route's scope above them. Otherwise
      // app shortcuts would only work while an editor has focus.
      child: FocusScope(
        node: _scope,
        autofocus: true,
        child: LibraryHost(
          child: TaskReminderHost(
            child: NoteFileDrop(
              onOpened: () {
                if (MediaQuery.sizeOf(context).width < Breakpoints.compact) {
                  _openEditorRoute();
                }
              },
              child: LayoutBuilder(
                builder: (context, cons) {
                  final w = cons.maxWidth;
                  if (w < Breakpoints.compact) return _buildCompact(context);

                  final overview = ref.watch(notesOverviewProvider);
                  final page = overview ? ref.watch(appPageProvider) : null;
                  final canvasHome =
                      overview &&
                      ref.watch(navFilterProvider).kind == NavKind.canvas;
                  void showNavigation() {
                    if (w >= Breakpoints.medium) {
                      ref.read(sidebarVisibleProvider.notifier).toggle();
                    } else {
                      _scaffoldKey.currentState?.openDrawer();
                    }
                  }

                  // Focus mode hides all navigation, so it only applies while
                  // a note is open in the editor; otherwise the user would be
                  // stuck with no way back.
                  final open = overview ? null : ref.watch(openNoteProvider);
                  final focus =
                      open?.current != null &&
                      (ref.watch(focusModeProvider) ||
                          [open!.current, open.secondaryId].nonNulls.any(
                            (id) => ref.watch(canvasFocusProvider(id)),
                          ));
                  final noteListVisible = ref.watch(noteListVisibleProvider);
                  final sidebarVisible = ref.watch(sidebarVisibleProvider);
                  final inline = w >= Breakpoints.medium;
                  final showSidebar = inline && sidebarVisible && !focus;

                  return Scaffold(
                    key: _scaffoldKey,
                    backgroundColor: p.sidebarBg,
                    drawer: inline
                        ? null
                        : Drawer(
                            width: 300,
                            backgroundColor: p.sidebarBg,
                            child: Sidebar(
                              onNavigate: () =>
                                  Navigator.of(context).maybePop(),
                            ),
                          ),
                    body: _SidebarPeek(
                      enabled: inline && !showSidebar,
                      width: _sidebarW,
                      onPin: _pinSidebar,
                      child: Row(
                        children: [
                          ValueListenableBuilder<double>(
                            valueListenable: _sidebarW,
                            builder: (context, width, child) => _Collapsible(
                              visible: showSidebar,
                              width: width,
                              child: child!,
                            ),
                            child: _ResizablePane(
                              onDrag: (dx) => _sidebarW.value =
                                  (_sidebarW.value + dx).clamp(200.0, 360.0),
                              onEnd: _persistWidths,
                              child: Sidebar(
                                onHide: () => ref
                                    .read(sidebarVisibleProvider.notifier)
                                    .set(false),
                              ),
                            ),
                          ),
                          Expanded(
                            // Flat layout (like VS Code): the content
                            // fills the window and a hairline separates it from
                            // the sidebar. No inset card, so the window controls
                            // sit on the same surface as the toolbars.
                            child: Container(
                              decoration: BoxDecoration(
                                color: p.editorBg,
                                border: showSidebar
                                    ? Border(left: BorderSide(color: p.border))
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  if (!overview)
                                    ValueListenableBuilder<double>(
                                      valueListenable: _listW,
                                      builder: (context, width, child) =>
                                          _Collapsible(
                                            visible: !focus && noteListVisible,
                                            width: width,
                                            child: child!,
                                          ),
                                      child: _ResizablePane(
                                        divider: true,
                                        onDrag: (dx) =>
                                            _listW.value = (_listW.value + dx)
                                                .clamp(260.0, 520.0),
                                        onEnd: _persistWidths,
                                        child: NoteListPane(
                                          onHide: () => ref
                                              .read(
                                                noteListVisibleProvider
                                                    .notifier,
                                              )
                                              .set(false),
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        // The card views (All notes, Starred,
                                        // notebooks…) count as content, like an
                                        // open note.
                                        WorkspaceBackdrop(
                                          noteOpen:
                                              overview ||
                                              ref.watch(openNoteIdProvider) !=
                                                  null,
                                        ),
                                        FadeIn(
                                          key: ValueKey((
                                            overview,
                                            canvasHome,
                                            page,
                                          )),
                                          offset: const Offset(0, .008),
                                          child: page != null
                                              ? _page(page, showNavigation)
                                              : canvasHome
                                              ? CanvasHome(
                                                  onNavigation: showNavigation,
                                                )
                                              : overview
                                              ? NotesOverview(
                                                  onNavigation: showNavigation,
                                                )
                                              : const EditorPane(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    final p = context.palette;
    final page = ref.watch(appPageProvider);
    void showNavigation() => _scaffoldKey.currentState?.openDrawer();
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: p.listBg,
      drawer: Drawer(
        width: 300,
        backgroundColor: p.sidebarBg,
        child: Sidebar(onNavigate: () => Navigator.of(context).maybePop()),
      ),
      body: ref.watch(notesOverviewProvider)
          ? page != null
                ? _page(page, showNavigation)
                : ref.watch(navFilterProvider).kind == NavKind.canvas
                ? CanvasHome(
                    onNavigation: showNavigation,
                    onOpen: _openEditorRoute,
                  )
                : NotesOverview(
                    onNavigation: showNavigation,
                    onOpen: _openEditorRoute,
                  )
          : NoteListPane(
              leading: AppIconButton(
                icon: LucideIcons.menu,
                tooltip: context.tr('Open navigation'),
                onPressed: showNavigation,
              ),
              onOpen: _openEditorRoute,
            ),
    );
  }
}

/// Layers the resize hit area over the pane edge so it takes no layout space.
class _ResizablePane extends StatelessWidget {
  const _ResizablePane({
    required this.child,
    required this.onDrag,
    required this.onEnd,
    this.divider = false,
  });

  final Widget child;
  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;
  final bool divider;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      PositionedDirectional(
        end: 0,
        top: 0,
        bottom: 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: divider
                ? Border(right: BorderSide(color: context.palette.separator))
                : null,
          ),
          child: ResizeHandle(onDrag: onDrag, onEnd: onEnd, showDivider: false),
        ),
      ),
    ],
  );
}

/// Animated show/hide of a fixed-width pane without re-laying out its child.
///
/// Only showing and hiding animate. Width changes (dragging the resize
/// handle) apply on the same frame, so the pane edge stays under the
/// pointer instead of easing after it.
class _Collapsible extends StatelessWidget {
  const _Collapsible({
    required this.visible,
    required this.width,
    required this.child,
  });
  final bool visible;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1 : 0),
      duration: Motion.normal,
      curve: Motion.curve,
      child: RepaintBoundary(child: child),
      builder: (context, t, child) => ClipRect(
        child: SizedBox(
          width: width * t,
          child: ExcludeFocus(
            excluding: !visible,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: width,
              maxWidth: width,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileEditorPage extends ConsumerWidget {
  const _MobileEditorPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<String?>(openNoteIdProvider, (prev, next) {
      if (next == null && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
    if (MediaQuery.sizeOf(context).width >= Breakpoints.compact) {
      // The window grew: the workspace below shows the note itself again.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final route = ModalRoute.of(context);
        if (route == null || !route.isActive) return;
        ref.read(persistenceProvider).flushEditors();
        Navigator.of(context).removeRoute(route);
      });
    }
    return Scaffold(
      backgroundColor: context.palette.editorBg,
      body: const SafeArea(
        child: NoteFileDrop(child: EditorPane(mobile: true)),
      ),
    );
  }
}

/// Notion-style edge peek: while the sidebar is hidden, touching the left
/// window edge slides it in over the note. It goes away when the pointer
/// leaves it, or stays for good with its » button.
class _SidebarPeek extends StatefulWidget {
  const _SidebarPeek({
    required this.enabled,
    required this.width,
    required this.onPin,
    required this.child,
  });

  final bool enabled;
  final ValueListenable<double> width;
  final VoidCallback onPin;
  final Widget child;

  @override
  State<_SidebarPeek> createState() => _SidebarPeekState();
}

class _SidebarPeekState extends State<_SidebarPeek> {
  bool _open = false;
  Timer? _closeTimer;

  @override
  void didUpdateWidget(_SidebarPeek old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && _open) _open = false;
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    super.dispose();
  }

  void _show() {
    _closeTimer?.cancel();
    if (!_open) setState(() => _open = true);
  }

  void _hideSoon() {
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted && _open) setState(() => _open = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (widget.enabled)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 6,
            child: MouseRegion(
              key: const ValueKey('sidebar-peek-edge'),
              opaque: false,
              onEnter: (_) => _show(),
              onExit: (_) => _hideSoon(),
            ),
          ),
        if (widget.enabled && _open)
          Positioned(
            left: 0,
            top: Sp.xxl + Sp.lg,
            bottom: Sp.lg,
            child: ValueListenableBuilder<double>(
              valueListenable: widget.width,
              builder: (context, width, child) =>
                  SizedBox(width: width, child: child),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: -1, end: 0),
                duration: Motion.normal,
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => FractionalTranslation(
                  translation: Offset(t, 0),
                  child: child,
                ),
                child: MouseRegion(
                  onEnter: (_) => _show(),
                  onExit: (_) => _hideSoon(),
                  child: Container(
                    key: const ValueKey('sidebar-peek'),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: p.sidebarBg,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(Rad.lg),
                      ),
                      border: Border.all(color: p.border),
                      boxShadow: p.shadowDropdown,
                    ),
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: Sidebar(
                        onPin: () {
                          setState(() => _open = false);
                          widget.onPin();
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
