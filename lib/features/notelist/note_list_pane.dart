import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/grouped_list.dart';
import '../../core/widgets/app_menu_item.dart';
import '../canvas/canvas_note.dart' show addNotesToCanvas;
import '../../core/widgets/window_frame.dart';
import '../../core/widgets/hover_reveal.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/widgets/cover_image.dart';
import '../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../../application/actions.dart';

import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../core/util/time_ago.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/status_visuals.dart';
import '../../core/widgets/tag_chip.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/note.dart';
import '../../domain/languages.dart';
import '../../domain/markdown_utils.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/note_preview.dart';
import '../canvas/canvas_painters.dart';
import 'bulk_note_actions.dart';
import 'note_drag.dart';
import 'search_filters.dart';
import '../shell/note_window.dart';
import '../../core/widgets/highlighted_text.dart';
import '../../domain/search_query.dart';
import '../dialogs/import_dialog.dart';
import '../../core/widgets/kit/toggles.dart';

/// Middle column: filter field + list of notes.
class NoteListPane extends ConsumerStatefulWidget {
  const NoteListPane({super.key, this.onOpen, this.onHide, this.leading});

  /// Called after a note was selected (mobile pushes the editor route).
  final VoidCallback? onOpen;

  /// Shows a « button on header hover that hides the list (desktop).
  final VoidCallback? onHide;
  final Widget? leading;

  @override
  ConsumerState<NoteListPane> createState() => _NoteListPaneState();
}

class _NoteListPaneState extends ConsumerState<NoteListPane> {
  final _filter = TextEditingController();
  final _scroll = AutoScrollController();
  String? _highlightedId;
  bool _headerHover = false;

  @override
  void dispose() {
    _filter.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _openResult(String id) {
    setState(() => _highlightedId = null);
    if (ref.read(noteSelectionProvider).enabled) {
      ref.read(noteSelectionProvider.notifier).toggle(id);
      return;
    }
    final note = ref.read(libraryProvider).notes[id];
    if (note == null) return;
    openSearchResult(ref, note);
    widget.onOpen?.call();
  }

  KeyEventResult _onFilterKey(FocusNode _, KeyEvent event) {
    if (!ref.read(filterFocusProvider).hasPrimaryFocus ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final down = key == LogicalKeyboardKey.arrowDown;
    final up = key == LogicalKeyboardKey.arrowUp;
    final highlighted = _highlightedId;
    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        highlighted != null &&
        ref.read(visibleNotesProvider).any((note) => note.id == highlighted)) {
      _openResult(highlighted);
      return KeyEventResult.handled;
    }
    if (!up && !down) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final search = ref.read(searchTextProvider.notifier);
    if (search.pending) search.set(_filter.text);
    final notes = ref.read(visibleNotesProvider);
    if (notes.isEmpty) return KeyEventResult.ignored;
    final current = notes.indexWhere((n) => n.id == _highlightedId);
    if (up && current < 0) return KeyEventResult.ignored;
    final target = (current + (down ? 1 : -1)).clamp(0, notes.length - 1);
    final id = notes[target].id;
    setState(() => _highlightedId = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _highlightedId == id && _scroll.hasClients) {
        _scroll.scrollToIndex(target);
      }
    });
    return KeyEventResult.handled;
  }

  void _newNote({NoteKind kind = NoteKind.markdown, String? language}) {
    createNoteInContext(
      ProviderScope.containerOf(context),
      kind: kind,
      language: language,
    );
    widget.onOpen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    ref.listen(navFilterProvider, (_, _) {
      _highlightedId = null;
      ref.read(noteSelectionProvider.notifier).clear();
    });
    final selection = ref.watch(noteSelectionProvider);
    final notes = ref.watch(visibleNotesProvider);
    final rawTitle = ref.watch(navTitleProvider);
    final nav = ref.watch(navFilterProvider);
    final title = nav.kind == NavKind.notebook || nav.kind == NavKind.tag
        ? (nav.kind == NavKind.notebook &&
                  ref.watch(
                    libraryProvider.select(
                      (l) => l.notebook(nav.id)?.isInbox == true,
                    ),
                  )
              ? context.tr('General')
              : rawTitle)
        : context.tr(rawTitle);
    final query = ref.watch(searchTextProvider);
    final settings = ref.watch(settingsProvider);
    // Date groups (Pinned, Today, Yesterday, …) while the list runs newest
    // first by date and is not a search or the recent list.
    final grouped =
        settings.sortField != SortField.title &&
        !settings.sortAscending &&
        query.trim().isEmpty &&
        nav.kind != NavKind.recent &&
        nav.kind != NavKind.trash;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String groupOf(Note n) {
      if (n.pinned) return 'Pinned';
      final t = settings.sortField == SortField.created
          ? n.createdAt
          : n.updatedAt;
      final day = DateTime(t.year, t.month, t.day);
      final ago = today.difference(day).inDays;
      if (ago <= 0) return 'Today';
      if (ago == 1) return 'Yesterday';
      if (ago < 7) return 'This week';
      if (day.year == today.year && day.month == today.month) {
        return 'This month';
      }
      return 'Earlier';
    }

    final selectedId = ref.watch(openNoteIdProvider);
    final filterFocus = ref.watch(filterFocusProvider);
    final highlightedId = filterFocus.hasFocus ? _highlightedId : null;

    // Keep the field in sync when the query is cleared elsewhere.
    if (query.isEmpty &&
        _filter.text.isNotEmpty &&
        !ref.read(searchTextProvider.notifier).pending) {
      _filter.clear();
      _highlightedId = null;
    }

    final sections = <(String, int, int)>[];
    if (grouped && notes.isNotEmpty) {
      var start = 0;
      var group = groupOf(notes.first);
      for (var i = 1; i < notes.length; i++) {
        final next = groupOf(notes[i]);
        if (next == group) continue;
        sections.add((group, start, i));
        start = i;
        group = next;
      }
      sections.add((group, start, notes.length));
    }

    Widget rowAt(BuildContext context, int i) {
      final n = notes[i];
      final tile = NoteTile(
        key: ValueKey(n.id),
        note: n,
        selected: n.id == (highlightedId ?? selectedId),
        onShowEditor: widget.onOpen,
        onTap: () => _openResult(n.id),
      );
      return AutoScrollTag(
        key: ValueKey(('scroll-to-note', n.id)),
        controller: _scroll,
        index: i,
        child: selection.enabled
            ? Row(
                children: [
                  AppCheckbox(
                    value: selection.ids.contains(n.id),
                    onChanged: (_) =>
                        ref.read(noteSelectionProvider.notifier).toggle(n.id),
                  ),
                  Expanded(child: tile),
                ],
              )
            : tile,
      );
    }

    return ColoredBox(
      color: p.listBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            onEnter: (_) => setState(() => _headerHover = true),
            onExit: (_) => setState(() => _headerHover = false),
            child: WindowDragArea(
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: Density.toolbar,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                    child: Row(
                      children: [
                        if (widget.leading != null)
                          widget.leading!
                        else
                          const SizedBox(width: Sp.sm),
                        const SizedBox(width: Sp.xs),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontSize: Fs.body,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        AppIconButton(
                          icon: LucideIcons.squarePen,
                          tooltip: context.tr('New note ({key}+N)', {
                            'key': PlatformInfo.modKey,
                          }),
                          onPressed: _newNote,
                        ),
                        PopupMenuButton<String>(
                          borderRadius: BorderRadius.circular(Rad.md),
                          tooltip: context.tr('More actions'),
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(Density.controlSm),
                            minimumSize: const Size.square(Density.controlSm),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            LucideIcons.ellipsis,
                            color: p.textMuted,
                            size: Density.icon,
                          ),
                          onSelected: (id) {
                            if (id == '__canvas__') {
                              _newNote(kind: NoteKind.canvas);
                            } else if (id == '__select__') {
                              ref
                                  .read(noteSelectionProvider.notifier)
                                  .toggleMode();
                            } else if (id == '__other__') {
                              showImportSourcePicker(context);
                            } else if (id == '__import__' ||
                                id == '__folder__') {
                              showImportDialog(
                                context,
                                folder: id == '__folder__',
                              );
                            } else {
                              _newNote(kind: NoteKind.code, language: id);
                            }
                          },
                          itemBuilder: (_) => [
                            if (nav.kind != NavKind.trash)
                              AppMenuItem(
                                value: '__canvas__',
                                child: Text(context.tr('New canvas')),
                              ),
                            AppMenuItem(
                              value: '__select__',
                              child: Text(
                                context.tr(
                                  selection.enabled
                                      ? 'Cancel selection'
                                      : 'Select notes',
                                ),
                              ),
                            ),
                            if (nav.kind != NavKind.trash)
                              AppMenuItem(
                                value: '__import__',
                                child: Text(context.tr('Import files')),
                              ),
                            if (nav.kind != NavKind.trash)
                              AppMenuItem(
                                value: '__folder__',
                                child: Text(context.tr('Import from folder…')),
                              ),
                            if (nav.kind != NavKind.trash)
                              AppMenuItem(
                                value: '__other__',
                                child: Text(
                                  context.tr(
                                    'Import from Obsidian, Notion, Evernote, Joplin…',
                                  ),
                                ),
                              ),
                            const PopupMenuDivider(),
                            AppMenuItem(
                              enabled: false,
                              height: 30,
                              child: Text(
                                context.tr('New code note'),
                                style: TextStyle(
                                  color: p.sectionLabel,
                                  fontSize: Fs.caption,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            for (final l in Languages.runnable.where(
                              (l) => l.toolchains.isNotEmpty,
                            ))
                              AppMenuItem(
                                value: l.id,
                                height: 36,
                                child: Row(
                                  children: [
                                    Icon(
                                      LucideIcons.code,
                                      size: 16,
                                      color: p.textMuted,
                                    ),
                                    const SizedBox(width: Sp.sm),
                                    Text(l.name),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        NoteSortMenu(settings: settings),
                        if (widget.onHide != null)
                          HoverReveal(
                            visible: _headerHover,
                            child: AppIconButton(
                              key: const ValueKey('note-list-hide'),
                              icon: LucideIcons.chevronsLeft,
                              tooltip: context.tr('Hide note list'),
                              onPressed: widget.onHide,
                            ),
                          ),
                        if (widget.leading != null) const CaptionSpace(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.md, Sp.sm, Sp.md, Sp.sm),
            child: Focus(
              canRequestFocus: false,
              onFocusChange: (_) => setState(() {}),
              onKeyEvent: _onFilterKey,
              child: AppSearchField(
                hint: context.tr('Filter'),
                controller: _filter,
                focusNode: filterFocus,
                onChanged: (value) {
                  setState(() => _highlightedId = null);
                  ref.read(searchTextProvider.notifier).debounce(value);
                },
                trailing: SearchFilters(
                  controller: _filter,
                  focus: filterFocus,
                  onChanged: (value) {
                    setState(() => _highlightedId = null);
                    ref.read(searchTextProvider.notifier).set(value);
                  },
                ),
              ),
            ),
          ),
          if (nav.kind == NavKind.trash && notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.md, 0, Sp.md, Sp.sm),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: p.danger),
                  onPressed: () async {
                    final ok = await confirmAction(
                      context,
                      title: context.tr('Empty trash?'),
                      message: context.tr(
                        '{n} note(s) will be deleted permanently.',
                        {'n': notes.length},
                      ),
                      confirmLabel: context.tr('Empty trash'),
                    );
                    if (ok) ref.read(libraryProvider.notifier).emptyTrash();
                  },
                  icon: const Icon(LucideIcons.trash2, size: 18),
                  label: Text(context.tr('Empty trash')),
                ),
              ),
            ),
          Divider(height: 1, color: p.separator),
          Expanded(
            child: notes.isEmpty
                ? _EmptyList(
                    searching: query.trim().isNotEmpty,
                    trash: nav.kind == NavKind.trash,
                    onNew: _newNote,
                  )
                : CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      if (sections.isEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                            Sp.sm,
                            0,
                            Sp.sm,
                            Sp.md,
                          ),
                          sliver: SliverList.builder(
                            itemCount: notes.length,
                            itemBuilder: rowAt,
                          ),
                        )
                      else
                        for (final (label, start, end) in sections)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Sp.sm,
                            ),
                            sliver: GroupedListSliver(
                              label: context.tr(label),
                              background: p.listBg,
                              itemCount: end - start,
                              itemBuilder: (context, i) =>
                                  rowAt(context, start + i),
                            ),
                          ),
                    ],
                  ),
          ),
          BulkNoteActions(
            onShowEditor: widget.onOpen,
            visibleIds: notes.map((n) => n.id).toList(),
          ),
        ],
      ),
    );
  }
}

class NoteSortMenu extends ConsumerWidget {
  const NoteSortMenu({super.key, required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final n = ref.read(settingsProvider.notifier);

    PopupMenuItem<String> item(String v, String label, bool checked) =>
        AppMenuItem(
          value: v,
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: checked
                    ? Icon(LucideIcons.check, size: 18, color: p.accent)
                    : null,
              ),
              Text(label),
            ],
          ),
        );

    return PopupMenuButton<String>(
      borderRadius: BorderRadius.circular(Rad.md),
      tooltip: context.tr('Sort'),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(Density.controlSm),
        minimumSize: const Size.square(Density.controlSm),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
      icon: Icon(
        LucideIcons.arrowUpDown,
        size: Density.icon,
        color: p.textMuted,
      ),
      onSelected: (v) {
        switch (v) {
          case 'updated':
            n.update((s) => s.copyWith(sortField: SortField.updated));
          case 'created':
            n.update((s) => s.copyWith(sortField: SortField.created));
          case 'title':
            n.update((s) => s.copyWith(sortField: SortField.title));
          case 'asc':
            n.update((s) => s.copyWith(sortAscending: true));
          case 'desc':
            n.update((s) => s.copyWith(sortAscending: false));
        }
      },
      itemBuilder: (_) => [
        item(
          'updated',
          context.tr('Last updated'),
          settings.sortField == SortField.updated,
        ),
        item(
          'created',
          context.tr('Date created'),
          settings.sortField == SortField.created,
        ),
        item(
          'title',
          context.tr('Title'),
          settings.sortField == SortField.title,
        ),
        const PopupMenuDivider(),
        item('desc', context.tr('Descending'), !settings.sortAscending),
        item('asc', context.tr('Ascending'), settings.sortAscending),
      ],
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList({
    required this.searching,
    required this.trash,
    required this.onNew,
  });
  final bool searching;
  final bool trash;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final icon = searching
        ? LucideIcons.searchX
        : (trash ? LucideIcons.trash2 : LucideIcons.filePlus);
    final text = searching
        ? context.tr('No notes match your filter')
        : (trash
              ? context.tr('Trash is empty')
              : context.tr('No notes here yet'));
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Sp.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: p.textFaint),
            const SizedBox(height: Sp.md),
            Text(
              text,
              style: TextStyle(color: p.textMuted, fontWeight: FontWeight.w600),
            ),
            if (searching) ...[
              const SizedBox(height: 4),
              Text(
                context.tr(
                  'Try operators like tag:work, status:active, lang:python, has:code',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textFaint, fontSize: Fs.small),
              ),
            ],
            if (!searching && !trash) ...[
              const SizedBox(height: Sp.lg),
              FilledButton.icon(
                onPressed: onNew,
                icon: const Icon(LucideIcons.plus, size: 18),
                label: Text(context.tr('New note')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class NoteTile extends ConsumerStatefulWidget {
  const NoteTile({
    super.key,
    required this.note,
    required this.selected,
    this.onShowEditor,
    required this.onTap,
  });

  final Note note;
  final bool selected;
  final VoidCallback? onShowEditor;
  final VoidCallback onTap;

  @override
  ConsumerState<NoteTile> createState() => _NoteTileState();
}

class _NoteTileState extends ConsumerState<NoteTile> {
  bool _hover = false;

  Future<void> _menu(Offset at) async {
    final p = context.palette;
    final n = widget.note;
    final active = ref.read(openNoteIdProvider);
    final lib = ref.read(libraryProvider.notifier);
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;

    PopupMenuItem<String> mi(
      String v,
      IconData icon,
      String label, {
      Color? color,
    }) => AppMenuItem(
      value: v,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color ?? p.textMuted),
          const SizedBox(width: 10),
          Flexible(
            child: Text(label, style: TextStyle(color: color)),
          ),
        ],
      ),
    );

    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(at) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: n.trashed
          ? [
              mi('restore', LucideIcons.archiveRestore, context.tr('Restore')),
              mi(
                'delete',
                LucideIcons.trash2,
                context.tr('Delete permanently'),
                color: p.danger,
              ),
            ]
          : [
              mi(
                'pin',
                n.pinned ? LucideIcons.pinOff : LucideIcons.pin,
                n.pinned ? context.tr('Unpin') : context.tr('Pin to top'),
              ),
              mi(
                'star',
                n.starred ? LucideIcons.starOff : LucideIcons.star,
                n.starred
                    ? context.tr('Remove from starred')
                    : context.tr('Add to starred'),
              ),
              if (n.kind != NoteKind.canvas)
                mi('canvas', LucideIcons.shapes, context.tr('Add to canvas')),
              mi('preview', LucideIcons.eye, context.tr('Preview')),
              mi('duplicate', LucideIcons.copy, context.tr('Duplicate')),
              if (!PlatformInfo.isMobile && active != null && active != n.id)
                mi(
                  'split',
                  LucideIcons.columns2,
                  context.tr('Open side by side'),
                ),
              if (canOpenNoteWindows)
                mi(
                  'window',
                  LucideIcons.externalLink,
                  context.tr('Open in new window'),
                ),
              const PopupMenuDivider(),
              mi(
                'trash',
                LucideIcons.trash2,
                context.tr('Move to trash'),
                color: p.danger,
              ),
            ],
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'pin':
        lib.togglePin(n.id);
      case 'star':
        lib.toggleStar(n.id);
      case 'window':
        await openNoteWindow(context, ref, n.id);
      case 'split':
        ref.read(openNoteProvider.notifier).openSideBySide(n.id);
      case 'preview':
        await showNotePreview(
          context,
          n.id,
          onOpen: widget.onTap,
          onFollow: widget.onShowEditor,
        );
      case 'canvas':
        final showEditor = widget.onShowEditor;
        if (await addNotesToCanvas(context, [n.id])) showEditor?.call();
      case 'duplicate':
        final copy = lib.duplicate(n.id);
        if (copy != null) ref.read(openNoteProvider.notifier).open(copy.id);
      case 'trash':
        lib.trash(n.id);
        showToast(
          context,
          context.tr('Moved to trash'),
          actionLabel: context.tr('Undo'),
          onAction: () => lib.restore(n.id),
        );
      case 'restore':
        lib.restore(n.id);
      case 'delete':
        final ok = await confirmAction(
          context,
          title: context.tr('Delete permanently?'),
          message: context.tr('This note will be removed for good.'),
        );
        if (ok) {
          if (ref.read(openNoteIdProvider) == n.id) {
            ref.read(openNoteProvider.notifier).close();
          }
          lib.deleteForever(n.id);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = widget.note;
    final lib = ref.watch(libraryProvider.select((l) => l.tags));
    final digest = NoteDigest.of(n);
    final progress = digest.progress;
    final status = statusVisual(n.status, p);
    final tags = [
      for (final id in n.tagIds)
        for (final t in lib)
          if (t.id == id) t,
    ];
    final selected = widget.selected;
    final words = ref.watch(searchHighlightProvider(n));
    final snippet = words.isEmpty
        ? digest.snippet
        : (snippetAround(n.readableBody, words) ?? digest.snippet);
    final countdown = n.trashed
        ? trashCountdown(
            n.trashedAt,
            ref.watch(settingsProvider.select((s) => s.trashRetentionDays)),
          )
        : null;

    return NoteDraggable(
      noteId: n.id,
      title: n.displayTitle,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: (d) => _menu(d.globalPosition),
          onLongPressStart: (d) => _menu(d.globalPosition),
          child: Semantics(
            button: true,
            selected: selected,
            label: context.tr('{title}, updated {time}', {
              'title': n.displayTitle,
              'time': timeAgo(n.updatedAt),
            }),
            child: Material(
              shape: Squircle.border(Rad.btn),
              clipBehavior: Clip.antiAlias,
              color: selected
                  ? p.selection
                  : (_hover ? p.hover : Colors.transparent),
              child: InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                onTap: widget.onTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.md,
                    vertical: Sp.sm,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (n.isLocked)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: Sp.xs,
                                      top: 2,
                                    ),
                                    child: Icon(
                                      LucideIcons.lock,
                                      size: 14,
                                      color: p.textMuted,
                                    ),
                                  ),
                                if (n.pinned)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: Sp.xs,
                                      top: 2,
                                    ),
                                    child: Icon(
                                      LucideIcons.pin,
                                      size: 14,
                                      color: p.accentText,
                                    ),
                                  ),
                                if (n.starred)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: Sp.xs,
                                      top: 1,
                                    ),
                                    child: Icon(
                                      LucideIcons.star,
                                      size: 15,
                                      color: p.warning,
                                    ),
                                  ),
                                if (n.kind == NoteKind.code)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: Sp.xs,
                                      top: 2,
                                    ),
                                    child: Icon(
                                      LucideIcons.code,
                                      size: 15,
                                      color: p.synFunction,
                                    ),
                                  ),
                                if (n.status != NoteStatus.none)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: Sp.xs,
                                      top: 2,
                                    ),
                                    child: Icon(
                                      status.icon,
                                      size: 15,
                                      color: status.color,
                                    ),
                                  ),
                                Expanded(
                                  child: HighlightedText(
                                    n.displayTitle,
                                    words: words,
                                    maxLines: snippet.isEmpty && !n.isLocked
                                        ? 2
                                        : 1,
                                    style: TextStyle(
                                      color: n.trashed ? p.textMuted : p.text,
                                      fontSize: Fs.small,
                                      fontWeight: FontWeight.w500,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (n.isLocked) ...[
                              const SizedBox(height: 3),
                              Text(
                                context.tr('Locked note'),
                                style: TextStyle(
                                  color: p.textFaint,
                                  fontSize: Fs.small,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ] else if (snippet.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              HighlightedText(
                                snippet,
                                words: words,
                                maxLines: 2,
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: Fs.small,
                                  height: 1.4,
                                ),
                              ),
                            ],
                            const SizedBox(height: Sp.xs),
                            DefaultTextStyle.merge(
                              style: TextStyle(
                                color: p.textFaint,
                                fontSize: Fs.caption,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              child: Row(
                                spacing: Sp.xs,
                                children: [
                                  Flexible(
                                    flex: 3,
                                    child: Text(
                                      countdown ?? timeAgo(n.updatedAt),
                                      style: countdown == null
                                          ? null
                                          : TextStyle(color: p.danger),
                                    ),
                                  ),
                                  if (!progress.isEmpty) ...[
                                    const Text('·'),
                                    Flexible(
                                      flex: 2,
                                      child: _Progress(progress: progress),
                                    ),
                                  ],
                                  if (tags.isNotEmpty) ...[
                                    const Text('·'),
                                    for (final t in tags.take(2))
                                      Flexible(
                                        flex: 2,
                                        child: TagChip(
                                          label: t.name,
                                          color: Color(t.colorValue),
                                          icon: t.icon,
                                        ),
                                      ),
                                    if (tags.length > 2)
                                      Text('+${tags.length - 2}'),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      // A small thumbnail keeps rows with and without covers
                      // at a similar height.
                      if (n.canvas case final canvas?) ...[
                        const SizedBox(width: Sp.md),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(Rad.md),
                          child: SizedBox(
                            width: 56,
                            height: 52,
                            child: CanvasThumbnail(canvas, loadAssets: false),
                          ),
                        ),
                      ] else if (n.coverImage != null) ...[
                        const SizedBox(width: Sp.md),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(Rad.md),
                          child: CoverImage(
                            data: n.coverImage!,
                            width: 56,
                            height: 56,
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
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.progress});
  final TaskProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final done = progress.done == progress.total;
    return Semantics(
      label: context.tr('{done} of {total} tasks done', {
        'done': progress.done,
        'total': progress.total,
      }),
      child: Text(
        '${progress.done}/${progress.total}',
        style: TextStyle(
          color: done ? p.success : p.textFaint,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Notetaker-style date group label: Caption/Medium in tertiary text.
