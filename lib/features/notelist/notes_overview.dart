import '../backdrop/ascii_backdrop.dart';
import '../canvas/canvas_note.dart' show addNotesToCanvas;
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/window_frame.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../application/collections.dart';
import '../../core/util/ids.dart';
import '../../core/util/platform_info.dart';
import '../../core/theme/tokens.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/actions.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/util/time_ago.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/cover_image.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/tag_chip.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/note_preview.dart';
import '../dialogs/import_dialog.dart';

import '../../core/widgets/app_search_field.dart';
import 'bulk_note_actions.dart';
import 'note_drag.dart';
import 'note_link_row.dart';
import 'search_filters.dart';
import 'note_list_pane.dart' show applyNoteSort, noteSortItems;
import '../../core/widgets/status_visuals.dart';
import '../../domain/note_tasks.dart';
import '../dialogs/searchable_picker.dart';
import '../../core/widgets/highlighted_text.dart';
import '../../core/widgets/overflow_row.dart';
import '../../domain/search_query.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../core/widgets/kit/text_menu.dart';

part 'status_board.dart';

enum _NotesLayout { grid, list, board }

class NotesOverview extends ConsumerStatefulWidget {
  const NotesOverview({super.key, required this.onNavigation, this.onOpen});
  final VoidCallback onNavigation;
  final VoidCallback? onOpen;
  @override
  ConsumerState<NotesOverview> createState() => _NotesOverviewState();
}

class _NotesOverviewState extends ConsumerState<NotesOverview> {
  final _search = TextEditingController();
  NoteStatus? _status;
  bool _pinned = false;
  static const _viewKey = 'notes_overview_layout';
  late _NotesLayout _layout =
      _NotesLayout.values
          .where(
            (l) => l.name == ref.read(sharedPrefsProvider).getString(_viewKey),
          )
          .firstOrNull ??
      _NotesLayout.grid;

  void _changeView(_NotesLayout layout) {
    setState(() {
      _layout = layout;
      if (layout == _NotesLayout.board) _status = null;
    });
    ref.read(sharedPrefsProvider).setString(_viewKey, layout.name);
  }

  NavFilter? _lastNav;

  void _clearFilters() {
    ref.read(searchTextProvider.notifier).set('');
    setState(() {
      _status = null;
      _pinned = false;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _newNote() {
    createNoteInContext(ProviderScope.containerOf(context));
    widget.onOpen?.call();
  }

  void _openNote(String id) {
    ref.read(openNoteProvider.notifier).open(id);
    widget.onOpen?.call();
  }

  /// Everything about the list that is not needed all the time, by name.
  Widget _listMenu({
    required bool selecting,
    List<_NotesLayout> layouts = const [],
  }) {
    final p = context.palette;
    return SizedBox.square(
      dimension: Density.controlSm,
      child: PopupMenuButton<String>(
        key: const ValueKey('overview-menu'),
        borderRadius: BorderRadius.circular(Rad.md),
        tooltip: context.tr('List options'),
        position: PopupMenuPosition.under,
        padding: EdgeInsets.zero,
        icon: Icon(
          LucideIcons.ellipsis,
          size: Density.icon,
          color: p.textMuted,
        ),
        onSelected: (value) {
          if (applyNoteSort(ref, value)) return;
          if (value == 'select') {
            ref.read(noteSelectionProvider.notifier).toggleMode();
          } else {
            _changeView(_NotesLayout.values.byName(value));
          }
        },
        itemBuilder: (context) => [
          for (final layout in layouts)
            AppMenuItem(
              value: layout.name,
              checked: layout == _layout,
              child: Text(
                context.tr(switch (layout) {
                  _NotesLayout.grid => 'Grid view',
                  _NotesLayout.list => 'List view',
                  _NotesLayout.board => 'Board view',
                }),
              ),
            ),
          if (layouts.isNotEmpty) const PopupMenuDivider(),
          PopupMenuItem(
            enabled: false,
            height: Density.controlSm,
            child: Text(
              context.tr('Sort'),
              style: TextStyle(
                color: p.textFaint,
                fontSize: Fs.caption,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          ...noteSortItems(context, ref.read(settingsProvider)),
          const PopupMenuDivider(),
          AppMenuItem(
            value: 'select',
            child: Text(
              context.tr(selecting ? 'Cancel selection' : 'Select notes'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _emptyTrash() async {
    final count = ref
        .read(libraryProvider)
        .notes
        .values
        .where((n) => n.trashed)
        .length;
    if (count == 0) return;
    final ok = await confirmAction(
      context,
      title: context.tr('Empty trash?'),
      message: context.tr('{n} note(s) will be deleted permanently.', {
        'n': count,
      }),
      confirmLabel: context.tr('Empty trash'),
    );
    if (ok && mounted) {
      ref.read(libraryProvider.notifier).emptyTrash();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final nav = ref.watch(navFilterProvider);
    ref.listen(
      navFilterProvider,
      (_, next) => ref.read(noteSelectionProvider.notifier).clear(),
    );
    if (_lastNav != nav) {
      _status = null;
      _pinned = false;
      _lastNav = nav;
    }
    final trash = nav.kind == NavKind.trash;
    final allowBoard = !trash && nav.kind != NavKind.status;
    final board = allowBoard && _layout == _NotesLayout.board;
    final selecting = ref.watch(noteSelectionProvider).enabled;
    final counts = ref.watch(sidebarCountsProvider);
    final trashCount = counts.trash;
    final query = ref.watch(searchTextProvider);
    if (_search.text != query &&
        !ref.read(searchTextProvider.notifier).pending) {
      _search.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    final notes = ref
        .watch(visibleNotesProvider)
        .where(
          (n) =>
              trash ||
              ((_status == null || n.status == _status) &&
                  (!_pinned || n.pinned)),
        )
        .toList();
    final title = context.tr(ref.watch(navTitleProvider));
    final filtering = query.trim().isNotEmpty || _status != null || _pinned;
    // Nothing to search or filter in an empty list.
    final empty = notes.isEmpty && !filtering && _search.text.isEmpty;
    return ColoredBox(
      color: backdropShowsBehind(ref, noteOpen: true)
          ? Colors.transparent
          : p.editorBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WindowDragArea(
            child: Container(
              height: Density.toolbar,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.separator)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: Sp.md),
              child: LayoutBuilder(
                builder: (context, headerConstraints) {
                  // The window's own buttons take part of the header.
                  final room =
                      headerConstraints.maxWidth - WindowFrame.captionWidth;
                  final narrow = room < 440;
                  // The list menu offers the layouts where even their icons
                  // would push the title out.
                  final tight = room < 300;
                  return Row(
                    children: [
                      AppIconButton(
                        icon: LucideIcons.panelLeft,
                        onPressed: widget.onNavigation,
                        tooltip: context.tr('Toggle sidebar'),
                      ),
                      const SizedBox(width: Sp.xs),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: Fs.body,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!narrow) ...[
                              const SizedBox(width: Sp.sm),
                              Text(
                                '${notes.length}',
                                key: const ValueKey('overview-count'),
                                style: TextStyle(
                                  color: p.textFaint,
                                  fontSize: Fs.small,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: Sp.xs),
                      if (!tight)
                        SegmentedControl<_NotesLayout>(
                          selected: !allowBoard && _layout == _NotesLayout.board
                              ? _NotesLayout.grid
                              : _layout,
                          onChanged: _changeView,
                          segments: [
                            Segment(
                              value: _NotesLayout.grid,
                              icon: LucideIcons.layoutGrid,
                              tooltip: context.tr('Grid view'),
                            ),
                            Segment(
                              value: _NotesLayout.list,
                              icon: LucideIcons.rows3,
                              tooltip: context.tr('List view'),
                            ),
                            if (allowBoard)
                              Segment(
                                value: _NotesLayout.board,
                                icon: LucideIcons.columns3,
                                tooltip: context.tr('Board view'),
                              ),
                          ],
                        ),
                      if (narrow)
                        const SizedBox(width: Sp.xs)
                      else
                        SizedBox(
                          height: Sp.lg,
                          child: VerticalDivider(
                            width: Sp.md,
                            color: p.separator,
                          ),
                        ),
                      _listMenu(
                        selecting: selecting,
                        layouts: [
                          if (tight)
                            for (final layout in _NotesLayout.values)
                              if (allowBoard || layout != _NotesLayout.board)
                                layout,
                        ],
                      ),
                      SizedBox(width: narrow ? Sp.xs : Sp.sm),
                      if (!trash) ...[
                        if (room >= 600)
                          OutlinedButton.icon(
                            key: const ValueKey('overview-import'),
                            onPressed: () => showImportSourcePicker(context),
                            icon: const Icon(
                              LucideIcons.download,
                              size: Density.icon,
                            ),
                            label: Text(context.tr('Import')),
                          )
                        else
                          AppIconButton(
                            key: const ValueKey('overview-import'),
                            icon: LucideIcons.download,
                            tooltip: context.tr('Import notes'),
                            onPressed: () => showImportSourcePicker(context),
                          ),
                        const SizedBox(width: Sp.sm),
                      ],
                      if (narrow)
                        AppButton(
                          variant: trash
                              ? AppButtonVariant.danger
                              : AppButtonVariant.primary,
                          leadingIcon: trash
                              ? LucideIcons.trash2
                              : LucideIcons.squarePen,
                          tooltip: context.tr(
                            trash ? 'Empty trash' : 'New note',
                          ),
                          onPressed: trash
                              ? (trashCount == 0 ? null : _emptyTrash)
                              : _newNote,
                        )
                      else
                        FilledButton.icon(
                          onPressed: trash
                              ? (trashCount == 0 ? null : _emptyTrash)
                              : _newNote,
                          style: trash
                              ? FilledButton.styleFrom(
                                  backgroundColor: p.danger,
                                )
                              : null,
                          icon: Icon(
                            trash ? LucideIcons.trash2 : LucideIcons.squarePen,
                            size: 16,
                          ),
                          label: Text(
                            context.tr(trash ? 'Empty trash' : 'New note'),
                          ),
                        ),
                      const CaptionSpace(),
                    ],
                  );
                },
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: board ? double.infinity : 1160,
                ),
                child: LayoutBuilder(
                  builder: (context, contentConstraints) {
                    final gutter = contentConstraints.maxWidth < 560
                        ? Sp.lg
                        : Sp.xxl;
                    final available = contentConstraints.maxWidth - gutter * 2;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!empty || board)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              Sp.lg,
                              gutter,
                              Sp.lg,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: Sp.sm,
                                  runSpacing: Sp.sm,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: available >= 680
                                          ? (available - 432).clamp(
                                              224.0,
                                              480.0,
                                            )
                                          : available.clamp(0.0, 480.0),
                                      child: AppSearchField(
                                        primary: true,
                                        hint: context.tr('Search your notes'),
                                        controller: _search,
                                        focusNode: ref.watch(
                                          filterFocusProvider,
                                        ),
                                        onChanged: ref
                                            .read(searchTextProvider.notifier)
                                            .debounce,
                                        trailing: SearchFilters(
                                          controller: _search,
                                          focus: ref.watch(filterFocusProvider),
                                          onChanged: ref
                                              .read(searchTextProvider.notifier)
                                              .set,
                                        ),
                                      ),
                                    ),
                                    if (!trash)
                                      SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          spacing: Sp.sm,
                                          children: [
                                            if (!board)
                                              SegmentedControl<NoteStatus?>(
                                                selected: _status,
                                                onChanged: (status) => setState(
                                                  () => _status = status,
                                                ),
                                                segments: [
                                                  for (final status in [
                                                    null,
                                                    ...NoteStatus.values.where(
                                                      (s) =>
                                                          s != NoteStatus.none,
                                                    ),
                                                  ])
                                                    Segment(
                                                      value: status,
                                                      label: context.tr(
                                                        status?.label ?? 'All',
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            if (available < 560)
                                              AppIconButton(
                                                icon: LucideIcons.pin,
                                                tooltip: context.tr('Pinned'),
                                                active: _pinned,
                                                onPressed: () => setState(
                                                  () => _pinned = !_pinned,
                                                ),
                                              )
                                            else
                                              Semantics(
                                                toggled: _pinned,
                                                child: TextButton.icon(
                                                  style: TextButton.styleFrom(
                                                    foregroundColor: _pinned
                                                        ? p.text
                                                        : p.textMuted,
                                                    backgroundColor: _pinned
                                                        ? p.elevated
                                                        : Colors.transparent,
                                                  ),
                                                  icon: const Icon(
                                                    LucideIcons.pin,
                                                    size: Density.iconSm,
                                                  ),
                                                  label: Text(
                                                    context.tr('Pinned'),
                                                  ),
                                                  onPressed: () => setState(
                                                    () => _pinned = !_pinned,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    if (filtering)
                                      ActionChip(
                                        mouseCursor:
                                            WidgetStateMouseCursor.clickable,
                                        avatar: const Icon(
                                          LucideIcons.bookmarkPlus,
                                          size: 16,
                                        ),
                                        label: Text(context.tr('Save search')),
                                        onPressed: () async {
                                          final name = await promptText(
                                            context,
                                            title: context.tr('Save search'),
                                            hint: context.tr('Collection name'),
                                          );
                                          if (name != null && mounted) {
                                            ref
                                                .read(
                                                  collectionsProvider.notifier,
                                                )
                                                .save(
                                                  SavedCollection(
                                                    newId(),
                                                    name,
                                                    [
                                                      query,
                                                      if (_status != null ||
                                                          nav.kind ==
                                                              NavKind.status)
                                                        'status:${(_status ?? nav.status)!.name}',
                                                      if (_pinned) 'is:pinned',
                                                    ].join(' ').trim(),
                                                    scope: nav.kind.name,
                                                    scopeId: nav.id,
                                                    scopeStatus:
                                                        nav.status?.name,
                                                  ),
                                                );
                                          }
                                        },
                                      ),
                                    if (filtering)
                                      ActionChip(
                                        mouseCursor:
                                            WidgetStateMouseCursor.clickable,
                                        label: Text(
                                          context.tr('Clear filters'),
                                        ),
                                        onPressed: _clearFilters,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: board && (notes.isNotEmpty || !filtering)
                              ? _StatusBoard(
                                  key: ValueKey(nav),
                                  pinned: _pinned,
                                  notes: notes,
                                  gutter: gutter,
                                  onOpen: widget.onOpen,
                                )
                              : notes.isEmpty
                              ? _buildEmpty(
                                  nav.kind,
                                  filtering,
                                  firstNote: counts.all == 0,
                                )
                              : _buildNotes(notes, available, gutter),
                        ),
                      ],
                    );
                  },
                ),
              ),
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

  Widget _buildEmpty(NavKind kind, bool filtering, {required bool firstNote}) {
    final p = context.palette;
    final suggest =
        !filtering && kind != NavKind.trash && kind != NavKind.starred;
    final library = ref.read(libraryProvider);
    final recent = !suggest
        ? const <Note>[]
        : [
            for (final id in ref.watch(recentNotesProvider))
              if (library.notes[id] case final note? when !note.trashed) note,
          ].take(4).toList();
    final (title, description) = switch (kind) {
      _ when filtering => (
        'No notes match your filter',
        'Try a different search or clear the filters.',
      ),
      NavKind.trash => ('Trash is empty', 'Deleted notes will appear here.'),
      NavKind.starred => (
        'No starred notes yet',
        'Star a note from its menu to find it here.',
      ),
      _ => (
        'No notes here yet',
        'Create a note or import your Markdown files.',
      ),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.notebookText, color: p.textFaint, size: 32),
            const SizedBox(height: Sp.md),
            Text(
              context.tr(title),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: p.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: Sp.xs),
            Text(
              context.tr(description),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textMuted, fontSize: Fs.small),
            ),
            if (filtering || suggest) ...[
              const SizedBox(height: Sp.lg),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: Sp.sm,
                runSpacing: Sp.sm,
                children: [
                  FilledButton.icon(
                    onPressed: filtering ? _clearFilters : _newNote,
                    icon: Icon(
                      filtering ? LucideIcons.funnelX : LucideIcons.plus,
                    ),
                    label: Text(
                      context.tr(
                        filtering
                            ? 'Clear filters'
                            : firstNote
                            ? 'Create your first note'
                            : 'New note',
                      ),
                    ),
                  ),
                  if (suggest) ...[
                    OutlinedButton.icon(
                      onPressed: () => _openNote(
                        ref.read(libraryProvider.notifier).dailyNote().id,
                      ),
                      icon: const Icon(LucideIcons.calendarDays),
                      label: Text(context.tr('Daily note')),
                    ),
                    if (library.templates.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => ref
                            .read(appPageProvider.notifier)
                            .show(AppPage.templates),
                        icon: const Icon(LucideIcons.layoutTemplate),
                        label: Text(context.tr('From a template')),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => showImportSourcePicker(context),
                      icon: const Icon(LucideIcons.download),
                      label: Text(context.tr('Import notes')),
                    ),
                  ],
                ],
              ),
            ],
            if (recent.isNotEmpty) ...[
              const SizedBox(height: Sp.xl),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Sp.md,
                        0,
                        Sp.md,
                        Sp.xs,
                      ),
                      child: Text(
                        context.tr('Recently opened'),
                        style: TextStyle(
                          color: p.textFaint,
                          fontSize: Fs.caption,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    for (final note in recent)
                      NoteLinkRow(note: note, onTap: () => _openNote(note.id)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNotes(List<Note> notes, double available, double gutter) {
    final p = context.palette;
    const gap = Sp.md;
    final columns = ((available + gap) / (260 + gap)).floor().clamp(1, 6);
    final rows = (notes.length / columns).ceil();
    final scaledHeight = (MediaQuery.textScalerOf(context).scale(100) - 100)
        .clamp(0.0, double.infinity);
    Widget card(Note note, {bool table = false}) => _NoteCard(
      key: ValueKey(note.id),
      note: note,
      table: table,
      onShowEditor: widget.onOpen,
      onOpen: () {
        openSearchResult(ref, note);
        widget.onOpen?.call();
      },
    );

    if (_layout == _NotesLayout.list) {
      final wide = available >= 520;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Column(
          children: [
            Container(
              height: Density.controlSm,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.separator)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                child: _OverviewTableColumns(
                  wide: wide,
                  title: Text(context.tr('Title')),
                  notebook: Text(context.tr('Notebook')),
                  status: Text(context.tr('Status')),
                  updated: Text(context.tr('Updated')),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                key: const ValueKey('notes-table'),
                itemCount: notes.length,
                itemBuilder: (context, i) => card(notes[i], table: true),
              ),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      key: const ValueKey('notes-grid'),
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, Sp.xxl),
      itemCount: rows,
      itemBuilder: (_, index) {
        final start = index * columns;
        final row = notes.skip(start).take(columns).toList();
        final covered = row.any((note) => note.coverImage != null);
        return Padding(
          padding: const EdgeInsets.only(bottom: gap),
          child: SizedBox(
            height:
                (covered ? 304 : 184) +
                scaledHeight +
                (row.any((n) => !n.isLocked && noteTasks(n).isNotEmpty)
                    ? 22
                    : 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                for (final note in row) Expanded(child: card(note)),
                for (var i = row.length; i < columns; i++)
                  const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OverviewTableColumns extends StatelessWidget {
  const _OverviewTableColumns({
    required this.wide,
    required this.title,
    required this.notebook,
    required this.status,
    required this.updated,
    this.menu,
  });

  final bool wide;
  final Widget title, notebook, status, updated;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DefaultTextStyle.merge(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
      child: Row(
        spacing: Sp.sm,
        children: [
          Expanded(flex: 4, child: title),
          if (wide) ...[
            Expanded(flex: 2, child: notebook),
            Expanded(flex: 2, child: status),
          ],
          Expanded(flex: 2, child: updated),
          SizedBox(width: Density.controlSm, child: menu),
        ],
      ),
    );
  }
}

class _NoteCard extends ConsumerStatefulWidget {
  const _NoteCard({
    super.key,
    required this.note,
    required this.onOpen,
    this.onShowEditor,
    this.table = false,
    this.board = false,
  });
  final bool table, board;
  final Note note;
  final VoidCallback onOpen;
  final VoidCallback? onShowEditor;

  @override
  ConsumerState<_NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends ConsumerState<_NoteCard> {
  bool _hover = false;
  bool _menuOpen = false;
  bool _menuFocused = false;

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final table = widget.table;
    final p = context.palette;
    // Only this card's own bit: selecting another card must not rebuild
    // every visible card.
    final selection = ref.watch(
      noteSelectionProvider.select(
        (s) => (enabled: s.enabled, mine: s.ids.contains(widget.note.id)),
      ),
    );
    ref.watch(libraryProvider.select((l) => (l.notebooks, l.tags)));
    final library = ref.read(libraryProvider);
    final notebook = library.notebook(note.notebookId);
    final tags = [
      for (final id in note.tagIds)
        if (library.tag(id) != null) library.tag(id)!,
    ];
    final hasCover = note.coverImage != null && !table;
    final words = ref.watch(searchHighlightProvider(note));
    final snippet = note.isLocked
        ? context.tr('Locked note')
        : (words.isEmpty
                  ? null
                  : snippetAround(note.readableBody, words, max: 400)) ??
              NoteDigest.of(note).snippet;
    final countdown = note.trashed
        ? trashCountdown(
            note.trashedAt,
            ref.watch(settingsProvider.select((s) => s.trashRetentionDays)),
          )
        : null;
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final selected = selection.enabled && selection.mine;
    final canSplit =
        !PlatformInfo.isMobile &&
        ref.watch(
          openNoteIdProvider.select((id) => id != null && id != note.id),
        );

    final menu = PopupMenuButton<String>(
      borderRadius: BorderRadius.circular(Rad.md),
      tooltip: context.tr('More'),
      padding: EdgeInsets.zero,
      iconSize: 18,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(Density.controlSm),
        fixedSize: const Size.square(Density.controlSm),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(LucideIcons.ellipsis, size: Density.icon, color: p.textMuted),
      onOpened: () => setState(() => _menuOpen = true),
      onCanceled: () => setState(() => _menuOpen = false),
      onSelected: (action) async {
        setState(() => _menuOpen = false);
        final notifier = ref.read(libraryProvider.notifier);
        if (action == 'preview') {
          await showNotePreview(
            context,
            note.id,
            onOpen: widget.onOpen,
            onFollow: widget.onShowEditor,
          );
          return;
        }
        if (action == 'canvas') {
          final showEditor = widget.onShowEditor;
          if (await addNotesToCanvas(context, [note.id])) showEditor?.call();
          return;
        }
        if (action == 'status') {
          final value = await showSearchablePicker<NoteStatus>(
            context,
            title: context.tr('Status'),
            selected: note.status,
            options: [
              for (final s in NoteStatus.values)
                PickerOption(
                  s,
                  context.tr(s.label),
                  icon: statusVisual(s, p).icon,
                ),
            ],
          );
          if (value != null && context.mounted) {
            _moveToStatus(context, ref, [note.id], value);
          }
          return;
        }
        if (action == 'pin') notifier.togglePin(note.id);
        if (action == 'star') notifier.toggleStar(note.id);
        if (action == 'duplicate') {
          notifier.duplicate(note.id);
        }
        if (action == 'split') {
          ref.read(openNoteProvider.notifier).openSideBySide(note.id);
        }
        if (action == 'trash') {
          notifier.trash(note.id);
          showToast(
            context,
            context.tr('Moved to trash'),
            actionLabel: context.tr('Undo'),
            onAction: () => notifier.restore(note.id),
          );
        }
        if (action == 'restore') notifier.restore(note.id);
        if (action == 'delete') {
          final ok = await confirmAction(
            context,
            title: context.tr('Delete permanently?'),
            message: context.tr('This note will be removed for good.'),
          );
          if (ok) notifier.deleteForever(note.id);
        }
      },
      itemBuilder: (_) {
        // Same row anatomy as the editor's ⋯ menu: muted icon + label.
        AppMenuItem<String> item(
          String value,
          IconData icon,
          String label, {
          bool danger = false,
        }) => AppMenuItem<String>(
          value: value,
          child: Row(
            children: [
              Icon(
                icon,
                size: Density.icon,
                color: danger ? p.danger : p.textMuted,
              ),
              const SizedBox(width: Sp.sm + 2),
              Flexible(
                child: Text(
                  context.tr(label),
                  style: danger ? TextStyle(color: p.dangerText) : null,
                ),
              ),
            ],
          ),
        );
        return note.trashed
            ? [
                item('restore', LucideIcons.rotateCcw, 'Restore'),
                item(
                  'delete',
                  LucideIcons.trash2,
                  'Delete permanently',
                  danger: true,
                ),
              ]
            : [
                item(
                  'pin',
                  note.pinned ? LucideIcons.pinOff : LucideIcons.pin,
                  note.pinned ? 'Unpin' : 'Pin to top',
                ),
                item(
                  'star',
                  note.starred ? LucideIcons.starOff : LucideIcons.star,
                  note.starred ? 'Remove from starred' : 'Add to starred',
                ),
                item('preview', LucideIcons.eye, 'Preview'),
                item('status', LucideIcons.flag, 'Change status…'),
                item('canvas', LucideIcons.shapes, 'Add to canvas'),
                item('duplicate', LucideIcons.copy, 'Duplicate'),
                if (canSplit)
                  item('split', LucideIcons.columns2, 'Open side by side'),
                const PopupMenuDivider(),
                item(
                  'trash',
                  LucideIcons.trash2,
                  'Move to trash',
                  danger: true,
                ),
              ];
      },
    );
    // The menu stays out of the way until the pointer is over the card.
    final showMenu =
        widget.board || touch || _hover || _menuOpen || _menuFocused;
    final fadingMenu = AnimatedOpacity(
      duration: Motion.fast,
      opacity: showMenu ? 1 : 0,
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _menuFocused = focused),
        child: menu,
      ),
    );
    final checkbox = selection.enabled
        ? SizedBox(
            width: 22,
            height: 22,
            child: AppCheckbox(
              value: selected,
              onChanged: (_) =>
                  ref.read(noteSelectionProvider.notifier).toggle(note.id),
            ),
          )
        : null;

    final kindIcon = Icon(
      note.isLocked
          ? LucideIcons.lock
          : note.pinned
          ? LucideIcons.pin
          : LucideIcons.folder,
      size: Density.iconSm,
      color: note.isLocked
          ? p.textMuted
          : note.pinned
          ? p.accentText
          : AppPalette.notebookColor(note.notebookId ?? ''),
    );
    final notebookName = notebook?.isInbox == true
        ? context.tr('General')
        : notebook?.name ?? context.tr('No notebook');
    final metaStyle = TextStyle(color: p.textMuted, fontSize: Fs.caption);

    final tasks = note.isLocked ? const <NoteTask>[] : noteTasks(note);
    final done = tasks.where((t) => t.done).length;
    final visual = statusVisual(note.status, p);
    final body = Padding(
      padding: EdgeInsets.all(widget.board ? Sp.md : Sp.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 28,
            child: Row(
              children: [
                if (checkbox != null) ...[
                  checkbox,
                  const SizedBox(width: 6),
                ] else ...[
                  kindIcon,
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    notebookName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: metaStyle,
                  ),
                ),
                if (!selection.enabled &&
                    !note.trashed &&
                    !note.isLocked &&
                    showMenu)
                  AppIconButton(
                    icon: LucideIcons.eye,
                    tooltip: context.tr('Preview'),
                    size: 15,
                    boxSize: 26,
                    onPressed: () => showNotePreview(
                      context,
                      note.id,
                      onOpen: widget.onOpen,
                      onFollow: widget.onShowEditor,
                    ),
                  ),
                fadingMenu,
                // Last, so no gap shows next to it while the menu is hidden.
                if (note.starred) ...[
                  const SizedBox(width: Sp.xs),
                  Icon(LucideIcons.star, size: 14, color: p.warning),
                ],
              ],
            ),
          ),
          const SizedBox(height: Sp.xs),
          Padding(
            padding: EdgeInsets.only(right: hasCover ? 0 : 6),
            child: HighlightedText(
              note.displayTitle,
              words: words,
              maxLines: 2,
              style: TextStyle(
                color: p.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.33,
                letterSpacing: -0.15,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: Sp.xs),
              child: HighlightedText(
                snippet,
                words: words,
                maxLines: 3,
                style: TextStyle(
                  color: p.textMuted,
                  fontSize: Fs.small,
                  height: Fs.lineHeight(Fs.small),
                ),
              ),
            ),
          ),
          if (tasks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 3),
              child: Row(
                spacing: 8,
                children: [
                  Icon(LucideIcons.listChecks, size: 14, color: p.textMuted),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: done / tasks.length,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(4),
                      backgroundColor: p.textMuted.withValues(alpha: .18),
                      color: done == tasks.length ? p.success : p.accent,
                      semanticsLabel: context.tr('Tasks'),
                    ),
                  ),
                  Text('$done/${tasks.length}', style: metaStyle),
                ],
              ),
            ),
          const SizedBox(height: Sp.xs),
          LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                Expanded(
                  child: OverflowRow(
                    style: metaStyle,
                    children: [
                      if (!widget.board && note.status != NoteStatus.none)
                        StatusChip(note.status),
                      for (final tag in tags)
                        TagChip(
                          label: tag.name,
                          color: Color(tag.colorValue),
                          icon: tag.icon,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: Sp.sm),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                  child: Text(
                    countdown ?? timeAgo(note.updatedAt),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: metaStyle.copyWith(
                      color: countdown != null ? p.danger : p.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final onTap = selection.enabled
        ? () => ref.read(noteSelectionProvider.notifier).toggle(note.id)
        : widget.onOpen;
    if (table) {
      return NoteDraggable(
        noteId: note.id,
        title: note.displayTitle,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Material(
            color: selected ? p.selection : Colors.transparent,
            shape: Squircle.border(Rad.md),
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: onTap,
              hoverColor: p.hover,
              child: SizedBox(
                height: 40,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                  child: LayoutBuilder(
                    builder: (context, constraints) => _OverviewTableColumns(
                      wide: constraints.maxWidth >= 520 - 2 * Sp.md,
                      title: Row(
                        spacing: Sp.sm,
                        children: [
                          checkbox ?? kindIcon,
                          Expanded(
                            child: HighlightedText(
                              note.displayTitle,
                              words: words,
                              maxLines: 1,
                              style: TextStyle(
                                color: p.text,
                                fontSize: Fs.small,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      notebook: Text(notebookName),
                      status: note.status == NoteStatus.none
                          ? const SizedBox.shrink()
                          : Row(
                              spacing: Sp.xs + 2,
                              children: [
                                Icon(
                                  visual.icon,
                                  size: 13,
                                  color: visual.color,
                                ),
                                Flexible(
                                  child: Text(context.tr(note.status.label)),
                                ),
                              ],
                            ),
                      updated: Text(countdown ?? timeAgo(note.updatedAt)),
                      menu: fadingMenu,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return NoteDraggable(
      noteId: note.id,
      title: note.displayTitle,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          // Card: raised surface, 1px border and the card shadow;
          // hovering darkens the border and lifts the shadow a step.
          decoration: Squircle.decoration(
            Rad.lg,
            color: widget.board ? p.surface : p.editorBg,
            shadows: _hover && !p.isDark ? p.shadowXs : null,
            side: selected
                ? BorderSide(color: p.accent, width: 2)
                : BorderSide(color: _hover ? p.borderBtnHover : p.border),
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: Squircle.border(Rad.lg),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Only real covers get an image band.
                  if (hasCover)
                    SizedBox(
                      height: widget.board ? 84 : 120,
                      child: CoverImage(data: note.coverImage!),
                    ),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
