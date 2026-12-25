import '../../core/widgets/hover_reveal.dart';
import '../../core/widgets/kit/tooltip.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/window_frame.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/persistence_coordinator.dart';
import '../../application/collections.dart';
import '../../core/l10n/app_strings.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/library_notifier.dart';
import '../../application/actions.dart';
import '../../application/calendar_sync.dart';
import '../../application/app_updater.dart';
import '../../application/update_check.dart';
import '../../core/util/external_links.dart';
import '../../core/util/time_ago.dart';
import '../../application/providers.dart';
import '../../application/heading_bookmarks.dart';
import '../../application/shortcuts.dart';
import '../../application/ui_providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_notification.dart';
import '../../core/widgets/sidebar_row.dart';
import '../../core/widgets/tag_glyph.dart';
import 'tag_edit_dialog.dart';
import '../../data/models/library_models.dart';
import '../../data/models/note.dart';
import '../dialogs/dialogs.dart';
import '../settings/settings_dialog.dart';
import '../notelist/note_drag.dart';
import '../dialogs/searchable_picker.dart';
import '../../core/widgets/motion.dart';
import '../command_palette/command_palette.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/notification_center.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/text_menu.dart';

/// Left navigation: notebooks, status, tags, trash.
class Sidebar extends ConsumerStatefulWidget {
  const Sidebar({super.key, this.onNavigate, this.onHide, this.onPin});

  /// Called after the user picks a destination (closes the drawer on phones).
  final VoidCallback? onNavigate;

  /// Shows a « button on header hover that hides the sidebar (desktop).
  final VoidCallback? onHide;

  /// Set while the sidebar floats over the note (edge peek): the header
  /// button then keeps it open instead.
  final VoidCallback? onPin;

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> {
  final Set<String> _collapsedSections = {};
  final Set<String> _collapsedNotebooks = {};
  final Set<String> _collapsedTags = {};
  bool _headerHover = false;
  bool _searchNotebooks = false;
  bool _searchTags = false;
  String _notebookFilter = '';
  String _tagFilter = '';

  /// When an empty filter field last closed itself. A click on the search
  /// icon closes it first (focus leaves the field), so that same click must
  /// not open it again right away.
  DateTime? _filterClosedAt;

  bool get _justClosed =>
      _filterClosedAt != null &&
      DateTime.now().difference(_filterClosedAt!) <
          const Duration(milliseconds: 400);

  void _select(NavFilter f) {
    final active = ref.read(openNoteIdProvider);
    if (active != null &&
        ref.read(noteProvider(active))?.kind == NoteKind.canvas) {
      ref.read(persistenceProvider).flushEditors();
    }
    ref.read(navFilterProvider.notifier).select(f);
    final listVisible =
        MediaQuery.sizeOf(context).width >= Breakpoints.compact &&
        ref.read(noteListVisibleProvider) &&
        !ref.read(focusModeProvider) &&
        !ref.read(notesOverviewProvider);
    ref
        .read(notesOverviewProvider.notifier)
        .set(!listVisible || f.kind == NavKind.canvas);
    ref.read(searchTextProvider.notifier).set('');
    ref.read(focusModeProvider.notifier).set(false);
    widget.onNavigate?.call();
  }

  void _showPage(AppPage page) {
    ref.read(appPageProvider.notifier).show(page);
    widget.onNavigate?.call();
  }

  /// The filter whose row is marked. Next to an open note without a note
  /// list, that is the notebook the note is in.
  NavFilter _marked(Library lib) {
    const nothing = NavFilter(NavKind.notebook);
    final nav = ref.watch(navFilterProvider);
    if (ref.watch(appPageProvider) != null) return nothing;
    final noteId = ref.watch(openNoteIdProvider);
    final listShown =
        ref.watch(notesOverviewProvider) ||
        ref.watch(noteListVisibleProvider) ||
        MediaQuery.sizeOf(context).width < Breakpoints.compact;
    if (listShown || noteId == null) return nav;
    final (kind, notebookId, trashed) = ref.watch(
      libraryProvider.select((l) {
        final note = l.notes[noteId];
        return (note?.kind, note?.notebookId, note?.trashed ?? false);
      }),
    );
    if (trashed) return const NavFilter.trash();
    if (kind == NoteKind.canvas) return const NavFilter.canvas();
    // A folded notebook stands in for the ones inside it.
    var marked = lib.notebook(notebookId) ?? lib.inbox;
    final seen = <String>{};
    for (
      Notebook? parent = marked;
      parent != null && seen.add(parent.id);
      parent = lib.notebook(parent.parentId)
    ) {
      if (parent.id != notebookId && _collapsedNotebooks.contains(parent.id)) {
        marked = parent;
      }
    }
    return NavFilter.notebook(marked.id);
  }

  Future<void> _showMenu(
    Offset at,
    List<PopupMenuEntry<String>> items,
    void Function(String) onSelected,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final value = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(at) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: items,
    );
    if (value != null) onSelected(value);
  }

  PopupMenuItem<String> _mi(
    String v,
    IconData icon,
    String label, {
    Color? color,
  }) {
    final p = context.palette;
    return AppMenuItem<String>(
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
  }

  Future<void> _newNotebook({String? parentId}) async {
    final name = await promptText(
      context,
      title: parentId == null
          ? context.tr('New notebook')
          : context.tr('New sub-notebook'),
      hint: context.tr('Notebook name'),
      confirmLabel: context.tr('Create'),
    );
    if (name == null) return;
    final nb = ref
        .read(libraryProvider.notifier)
        .createNotebook(name, parentId: parentId);
    if (parentId != null) setState(() => _collapsedNotebooks.remove(parentId));
    _select(NavFilter.notebook(nb.id));
  }

  Future<void> _newTag() async {
    final result = await showAppDialog<TagDraft>(
      context: context,
      builder: (_) => const TagEditDialog(),
    );
    if (result != null && mounted) {
      ref
          .read(libraryProvider.notifier)
          .createTag(result.name, colorValue: result.color, icon: result.icon);
    }
  }

  void _notebookMenu(Offset at, Notebook nb) {
    if (nb.isInbox) {
      _showMenu(
        at,
        [_mi('sub', LucideIcons.folderPlus, context.tr('New sub-notebook'))],
        (_) {
          _newNotebook(parentId: nb.id);
        },
      );
      return;
    }
    _showMenu(
      at,
      [
        _mi('sub', LucideIcons.folderPlus, context.tr('New sub-notebook')),
        _mi('rename', LucideIcons.pencil, context.tr('Rename')),
        const PopupMenuDivider(),
        _mi(
          'delete',
          LucideIcons.trash2,
          context.tr('Delete notebook'),
          color: context.palette.danger,
        ),
      ],
      (v) async {
        final lib = ref.read(libraryProvider.notifier);
        switch (v) {
          case 'sub':
            _newNotebook(parentId: nb.id);
          case 'rename':
            final name = await promptText(
              context,
              title: context.tr('Rename notebook'),
              initial: nb.name,
              hint: context.tr('Notebook name'),
            );
            if (name != null) lib.renameNotebook(nb.id, name);
          case 'delete':
            final ok = await confirmAction(
              context,
              title: context.tr('Delete "{name}"?', {'name': nb.name}),
              message: context.tr(
                'Notes inside will be moved up one level. This cannot be undone.',
              ),
            );
            if (ok) {
              final nav = ref.read(navFilterProvider);
              if (nav.kind == NavKind.notebook && nav.id == nb.id) {
                ref
                    .read(navFilterProvider.notifier)
                    .select(const NavFilter.all());
              }
              lib.deleteNotebook(nb.id);
            }
        }
      },
    );
  }

  /// Rows for a level of the tag tree ("work/client" nests under "work").
  List<Widget> _tagRows(List<TagNode> nodes, NavFilter nav, int depth) {
    final rows = <Widget>[];
    for (final node in nodes) {
      final tag = node.tag;
      final filterId = tag?.id ?? 'path:${node.path}';
      final collapsed = _collapsedTags.contains(node.path);
      final item = SidebarRow(
        depth: depth,
        label: node.name,
        leading: tag == null
            ? null
            : TagGlyph(
                spec: tag.icon,
                color: Color(tag.colorValue),
                size: Density.icon,
              ),
        icon: tag == null ? LucideIcons.tag : null,
        count: node.count,
        selected: nav.kind == NavKind.tag && nav.id == filterId,
        expanded: node.children.isEmpty ? null : !collapsed,
        onToggle: () => setState(() {
          collapsed
              ? _collapsedTags.remove(node.path)
              : _collapsedTags.add(node.path);
        }),
        onTap: () => _select(NavFilter.tag(filterId)),
        onMenu: tag == null ? null : (at) => _tagMenu(at, tag),
      );
      rows.add(
        tag == null
            ? item
            : _DropZone(
                onNotes: (ids) {
                  ref.read(libraryProvider.notifier).tagNotes(ids, tag.id);
                  showToast(
                    context,
                    context.tr('Tagged {n} note(s) with {name}', {
                      'n': ids.length,
                      'name': tag.name,
                    }),
                  );
                },
                builder: (active) => SidebarRow(
                  dropActive: active,
                  depth: item.depth,
                  label: item.label,
                  leading: item.leading,
                  icon: item.icon,
                  count: item.count,
                  selected: item.selected,
                  expanded: item.expanded,
                  onToggle: item.onToggle,
                  onTap: item.onTap,
                  onMenu: item.onMenu,
                ),
              ),
      );
      if (!collapsed || _tagFilter.trim().isNotEmpty) {
        rows.addAll(_tagRows(node.children, nav, depth + 1));
      }
    }
    return rows;
  }

  Future<void> _mergeTag(Tag tag) async {
    final lib = ref.read(libraryProvider);
    final target = await showSearchablePicker<String>(
      context,
      title: context.tr('Merge "{name}" into', {'name': tag.name}),
      options: [
        for (final t
            in lib.tags.toList()..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            ))
          if (t.id != tag.id) PickerOption(t.id, t.name, icon: LucideIcons.tag),
      ],
    );
    if (target == null || !mounted) return;
    final into = lib.tag(target)!;
    final ok = await confirmAction(
      context,
      title: context.tr('Merge tags?'),
      message: context.tr(
        'Notes tagged "{from}" get "{into}" and "{from}" is deleted.',
        {'from': tag.name, 'into': into.name},
      ),
      confirmLabel: context.tr('Merge'),
      destructive: false,
    );
    if (!ok) return;
    final nav = ref.read(navFilterProvider);
    if (nav.kind == NavKind.tag && nav.id == tag.id) {
      ref.read(navFilterProvider.notifier).select(NavFilter.tag(into.id));
    }
    ref.read(libraryProvider.notifier).mergeTags(tag.id, into.id);
  }

  void _tagMenu(Offset at, Tag tag) {
    _showMenu(
      at,
      [
        _mi('edit', LucideIcons.pencil, context.tr('Rename / change colour')),
        _mi('sub', LucideIcons.cornerDownRight, context.tr('New sub-tag')),
        _mi(
          'merge',
          LucideIcons.merge,
          context.tr('Merge into another tag\u2026'),
        ),
        const PopupMenuDivider(),
        _mi(
          'delete',
          LucideIcons.trash2,
          context.tr('Delete tag'),
          color: context.palette.danger,
        ),
      ],
      (v) async {
        final lib = ref.read(libraryProvider.notifier);
        if (v == 'merge') {
          await _mergeTag(tag);
          return;
        }
        if (v == 'sub') {
          final result = await showAppDialog<TagDraft>(
            context: context,
            builder: (_) => TagEditDialog(prefix: '${tag.name}/'),
          );
          if (result != null) {
            lib.createTag(
              result.name,
              colorValue: result.color,
              icon: result.icon,
            );
            setState(() => _collapsedTags.remove(tag.name.toLowerCase()));
          }
          return;
        }
        if (v == 'edit') {
          final result = await showAppDialog<TagDraft>(
            context: context,
            builder: (_) => TagEditDialog(tag: tag),
          );
          if (result != null) {
            lib.updateTag(
              tag.id,
              name: result.name,
              colorValue: result.color,
              icon: result.icon,
              setIcon: true,
            );
          }
        } else {
          final ok = await confirmAction(
            context,
            title: context.tr('Delete tag "{name}"?', {'name': tag.name}),
            message: context.tr('It will be removed from all notes.'),
          );
          if (ok) {
            final nav = ref.read(navFilterProvider);
            if (nav.kind == NavKind.tag && nav.id == tag.id) {
              ref
                  .read(navFilterProvider.notifier)
                  .select(const NavFilter.all());
            }
            lib.deleteTag(tag.id);
          }
        }
      },
    );
  }

  void _dropNotes(List<String> ids, Notebook nb) {
    ref.read(libraryProvider.notifier).moveNotes(ids, nb.id);
    showToast(
      context,
      context.tr('Moved {n} note(s) to {name}', {
        'n': ids.length,
        'name': nb.isInbox ? context.tr('General') : nb.name,
      }),
    );
  }

  void _dropNotebook(String id, Notebook? target) {
    final lib = ref.read(libraryProvider.notifier);
    final parent = target == null || target.isInbox ? null : target.id;
    if (lib.moveNotebook(id, parent)) {
      if (parent != null) setState(() => _collapsedNotebooks.remove(parent));
    } else if (parent != null && id != parent) {
      showToast(
        context,
        context.tr('A notebook cannot be moved into its own sub-notebook.'),
      );
    }
  }

  List<Widget> _notebookRows(
    Library lib,
    SidebarCounts counts,
    NavFilter nav,
    String? parent,
    int depth,
  ) {
    final rows = <Widget>[];
    final filter = _notebookFilter.trim().toLowerCase();
    final children = <Notebook>[
      if (parent == null) lib.inbox,
      ...lib.childrenOf(parent),
    ];
    for (final nb in children) {
      final kids = lib.childrenOf(nb.id);
      final collapsed = _collapsedNotebooks.contains(nb.id);
      if (filter.isNotEmpty && !nb.name.toLowerCase().contains(filter)) {
        rows.addAll(_notebookRows(lib, counts, nav, nb.id, depth + 1));
        continue;
      }
      final label = nb.isInbox ? context.tr('General') : nb.name;
      final row = _DropZone(
        onNotes: (ids) => _dropNotes(ids, nb),
        onNotebook: (id) => _dropNotebook(id, nb),
        builder: (active) => SidebarRow(
          dropActive: active,
          depth: depth,
          label: label,
          icon: nb.isInbox
              ? LucideIcons.inbox
              : (kids.isNotEmpty && !collapsed
                    ? LucideIcons.folderOpen
                    : LucideIcons.folder),
          iconColor: AppPalette.notebookColor(nb.id),
          count: counts.notebooks[nb.id] ?? 0,
          alwaysShowCount: true,
          selected: nav.kind == NavKind.notebook && nav.id == nb.id,
          expanded: kids.isEmpty ? null : !collapsed,
          onToggle: () => setState(() {
            collapsed
                ? _collapsedNotebooks.remove(nb.id)
                : _collapsedNotebooks.add(nb.id);
          }),
          onTap: () => _select(NavFilter.notebook(nb.id)),
          onMenu: (at) => _notebookMenu(at, nb),
        ),
      );
      rows.add(
        nb.isInbox
            ? row
            : NotebookDraggable(notebookId: nb.id, name: label, child: row),
      );
      if (!collapsed || filter.isNotEmpty) {
        rows.addAll(_notebookRows(lib, counts, nav, nb.id, depth + 1));
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Only notebooks, tags and the counts are shown, so typing in a note
    // does not rebuild the sidebar. The counts change whenever a note's
    // tags, star or trash state do, which keeps the tag tree current too.
    ref.watch(libraryProvider.select((l) => (l.notebooks, l.tags)));
    final lib = ref.read(libraryProvider);
    final counts = ref.watch(sidebarCountsProvider);
    final tasks = ref.watch(taskCountsProvider);
    final page = ref.watch(appPageProvider);
    final nav = _marked(lib);
    const taskCount = '{title}, {n} tasks';

    bool open(String s) => !_collapsedSections.contains(s);
    void toggle(String s) => setState(() {
      _collapsedSections.contains(s)
          ? _collapsedSections.remove(s)
          : _collapsedSections.add(s);
    });

    final tagTree = TagNode.build(lib, filter: _tagFilter);

    return ColoredBox(
      color: p.sidebarBg,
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
                    padding: const EdgeInsets.only(left: Sp.lg, right: Sp.sm),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: PopupMenuButton<String>(
                              borderRadius: BorderRadius.circular(Rad.md),
                              position: PopupMenuPosition.under,
                              tooltip: 'Markbit',
                              onSelected: (value) {
                                if (value == 'settings') {
                                  showSettingsDialog(context);
                                }
                                if (value == 'search') {
                                  showCommandPalette(context);
                                }
                              },
                              itemBuilder: (_) => [
                                AppMenuItem(
                                  value: 'search',
                                  child: Text(context.tr('Search notes')),
                                ),
                                AppMenuItem(
                                  value: 'settings',
                                  child: Text(context.tr('Settings')),
                                ),
                              ],
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Markbit',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.text,
                                          fontSize: Fs.body,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: Sp.xs),
                                    Icon(
                                      LucideIcons.chevronDown,
                                      size: Density.iconSm,
                                      color: p.textMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        AppIconButton(
                          icon: LucideIcons.search,
                          tooltip: [
                            context.tr('Search notes'),
                            ref
                                .watch(shortcutsProvider)[AppShortcut.quickOpen]
                                ?.label,
                          ].nonNulls.join('   '),
                          onPressed: () => showCommandPalette(context),
                        ),
                        const NotificationBell(size: Density.controlSm),
                        if (widget.onPin != null)
                          AppIconButton(
                            key: const ValueKey('sidebar-pin'),
                            icon: LucideIcons.chevronsRight,
                            tooltip: context.tr('Keep sidebar open'),
                            onPressed: widget.onPin,
                          )
                        else if (widget.onHide != null)
                          HoverReveal(
                            visible: _headerHover,
                            child: AppIconButton(
                              key: const ValueKey('sidebar-hide'),
                              icon: LucideIcons.chevronsLeft,
                              tooltip: context.tr('Hide sidebar'),
                              onPressed: widget.onHide,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: Sp.lg),
              children: [
                SidebarRow(
                  label: context.tr('New note'),
                  icon: LucideIcons.squarePen,
                  onTap: () {
                    createNoteInContext(ProviderScope.containerOf(context));
                    widget.onNavigate?.call();
                  },
                ),
                SidebarRow(
                  label: context.tr('Today'),
                  icon: LucideIcons.sun,
                  count: tasks.due,
                  countLabel: taskCount,
                  alwaysShowCount: true,
                  selected: page == AppPage.today,
                  onTap: () => _showPage(AppPage.today),
                ),
                SidebarRow(
                  label: context.tr('All Notes'),
                  alwaysShowCount: true,
                  icon: LucideIcons.fileText,
                  count: counts.all,
                  selected: nav.kind == NavKind.all,
                  onTap: () => _select(const NavFilter.all()),
                ),

                SidebarRow(
                  label: context.tr('Starred'),
                  icon: LucideIcons.star,
                  count: counts.starred,
                  selected: nav.kind == NavKind.starred,
                  onTap: () => _select(const NavFilter.starred()),
                ),
                if (ref.watch(savedHeadingsProvider).isNotEmpty)
                  SidebarRow(
                    label: context.tr('Bookmarks'),
                    icon: LucideIcons.bookmark,
                    count: ref.watch(savedHeadingsProvider).length,
                    onTap: () {
                      ref.read(persistenceProvider).flushEditors();
                      showCommandPalette(
                        context,
                        mode: CommandPaletteMode.bookmarks,
                      );
                    },
                  ),
                _SectionHeader(title: context.tr('Pages')),
                SidebarRow(
                  label: context.tr('Tasks'),
                  icon: LucideIcons.listChecks,
                  count: tasks.open,
                  countLabel: taskCount,
                  selected: page == AppPage.tasks,
                  onTap: () => _showPage(AppPage.tasks),
                ),
                SidebarRow(
                  label: context.tr('Calendar'),
                  icon: LucideIcons.calendar,
                  selected: page == AppPage.calendar,
                  onTap: () => _showPage(AppPage.calendar),
                ),
                SidebarRow(
                  label: context.tr('Canvas'),
                  icon: LucideIcons.shapes,
                  selected: nav.kind == NavKind.canvas,
                  onTap: () => _select(const NavFilter.canvas()),
                ),
                SidebarRow(
                  label: context.tr('Link graph'),
                  icon: LucideIcons.waypoints,
                  selected: page == AppPage.graph,
                  onTap: () => _showPage(AppPage.graph),
                ),
                SidebarRow(
                  label: context.tr('Note Templates'),
                  icon: LucideIcons.layoutTemplate,
                  selected: page == AppPage.templates,
                  onTap: () => _showPage(AppPage.templates),
                ),
                if (ref.watch(collectionsProvider).isNotEmpty)
                  _SectionHeader(title: context.tr('Collections')),
                for (final c in ref.watch(collectionsProvider))
                  SidebarRow(
                    label: c.name,
                    icon: LucideIcons.bookmark,
                    onTap: () {
                      final scope = switch (c.scope) {
                        'notebook' when lib.notebook(c.scopeId) != null =>
                          NavFilter.notebook(c.scopeId!),
                        'tag'
                            when c.scopeId != null &&
                                lib.tag(c.scopeId!) != null =>
                          NavFilter.tag(c.scopeId!),
                        'starred' => const NavFilter.starred(),
                        'status' when c.scopeStatus != null => NavFilter.status(
                          NoteStatus.parse(c.scopeStatus),
                        ),
                        _ => const NavFilter.all(),
                      };
                      _select(scope);
                      ref.read(searchTextProvider.notifier).set(c.query);
                    },
                    onMenu: (at) => _showMenu(
                      at,
                      [_mi('delete', LucideIcons.trash2, context.tr('Delete'))],
                      (_) =>
                          ref.read(collectionsProvider.notifier).remove(c.id),
                    ),
                  ),
                _DropZone(
                  onNotebook: (id) => _dropNotebook(id, null),
                  builder: (active) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: active
                          ? p.accent.withValues(alpha: .12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(Rad.md),
                    ),
                    child: _SectionHeader(
                      title: context.tr('Notebooks'),
                      onAdd: () => _newNotebook(),
                      addTooltip: context.tr('New notebook'),
                      searching: _searchNotebooks,
                      onSearch: () => setState(() {
                        if (!_searchNotebooks && _justClosed) return;
                        _searchNotebooks = !_searchNotebooks;
                        if (!_searchNotebooks) _notebookFilter = '';
                      }),
                    ),
                  ),
                ),
                if (_searchNotebooks)
                  _FilterField(
                    value: _notebookFilter,
                    hint: context.tr('Filter notebooks'),
                    onChanged: (v) => setState(() => _notebookFilter = v),
                    onDismiss: () => setState(() {
                      _searchNotebooks = false;
                      _notebookFilter = '';
                      _filterClosedAt = DateTime.now();
                    }),
                  ),
                ..._notebookRows(lib, counts, nav, null, 0),
                _SectionHeader(
                  title: context.tr('Tags'),
                  onAdd: _newTag,
                  addTooltip: context.tr('New tag'),
                  searching: _searchTags,
                  onSearch: () => setState(() {
                    if (!_searchTags && _justClosed) return;
                    _searchTags = !_searchTags;
                    if (!_searchTags) _tagFilter = '';
                  }),
                  collapsed: !open('tags'),
                  onCollapse: () => toggle('tags'),
                ),
                Reveal(
                  visible: open('tags'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_searchTags)
                        _FilterField(
                          value: _tagFilter,
                          hint: context.tr('Filter tags'),
                          onChanged: (v) => setState(() => _tagFilter = v),
                          onDismiss: () => setState(() {
                            _searchTags = false;
                            _tagFilter = '';
                            _filterClosedAt = DateTime.now();
                          }),
                        ),
                      ..._tagRows(tagTree.children, nav, 0),
                      if (lib.tags.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Sp.lg + 4,
                            Sp.xs,
                            Sp.lg,
                            Sp.sm,
                          ),
                          child: Text(
                            context.tr('No tags yet'),
                            style: TextStyle(
                              color: p.textFaint,
                              fontSize: Fs.small,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Hairline between the scrolling lists and the pinned footer, so
          // rows that scroll under Trash/Settings read as cut off on purpose.
          Divider(
            height: 1,
            thickness: 1,
            indent: Sp.md,
            endIndent: Sp.md,
            color: p.separator,
          ),
          SafeArea(
            top: false,
            child: Padding(
              // The footer is exactly as tall as the editor status bar, so
              // the hairline and the icons line up with it across the window.
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListenableBuilder(
                    listenable: ref.watch(calendarSyncProvider),
                    builder: (context, _) {
                      final sync = ref.read(calendarSyncProvider);
                      if (!sync.hasConnections) return const SizedBox.shrink();
                      final synced = sync.googleSyncedAt;
                      final problem = sync.errors.keys.any(
                        (key) => key != CalendarSync.feedError,
                      );
                      final status = problem
                          ? context.tr('Needs attention')
                          : synced == null
                          ? context.tr('Calendar connected')
                          : context.tr('Synced {time}', {
                              'time': timeAgo(synced),
                            });
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Sp.lg,
                          Sp.xs,
                          Sp.lg,
                          Sp.xs,
                        ),
                        child: Tooltip(
                          message: sync.account ?? status,
                          child: Row(
                            spacing: Sp.sm,
                            children: [
                              Icon(
                                LucideIcons.circle,
                                size: Sp.sm,
                                color: problem ? p.danger : p.success,
                              ),
                              Expanded(
                                child: Text(
                                  status,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textFaint,
                                    fontSize: Fs.caption,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  Padding(
                    // Room between the hairline and the icons, and above the
                    // window's bottom edge.
                    padding: const EdgeInsets.only(top: Sp.sm, bottom: Sp.sm),
                    child: SizedBox(
                      height: 32,
                      child: _SidebarFooter(
                        trashCount: counts.trash,
                        trashSelected: nav.kind == NavKind.trash,
                        onTrash: () => _select(const NavFilter.trash()),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatefulWidget {
  const _SectionHeader({
    required this.title,
    this.onAdd,
    this.addTooltip,
    this.onSearch,
    this.searching = false,
    this.collapsed,
    this.onCollapse,
  });

  final String title;
  final VoidCallback? onAdd;
  final String? addTooltip;
  final VoidCallback? onSearch;
  final bool searching;
  final bool? collapsed;
  final VoidCallback? onCollapse;

  @override
  State<_SectionHeader> createState() => _SectionHeaderState();
}

class _SectionHeaderState extends State<_SectionHeader> {
  bool _hover = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final reveal = touch || _hover || _focused || widget.searching;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.lg, Sp.sm, 0),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => _focused = value),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: SizedBox(
            height: Density.controlSm,
            child: Row(
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    color: p.textFaint,
                    fontSize: Fs.caption,
                    height: Fs.lineHeight(Fs.caption),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                AnimatedOpacity(
                  opacity: reveal ? 1 : 0,
                  duration: Motion.fast,
                  child: Row(
                    children: [
                      if (widget.onSearch != null)
                        _MiniButton(
                          icon: LucideIcons.search,
                          tooltip: context.tr('Filter {title}', {
                            'title': widget.title,
                          }),
                          active: widget.searching,
                          onTap: widget.onSearch!,
                        ),
                      if (widget.onAdd != null)
                        _MiniButton(
                          icon: LucideIcons.plus,
                          tooltip: widget.addTooltip ?? context.tr('Add'),
                          onTap: widget.onAdd!,
                        ),
                    ],
                  ),
                ),
                if (widget.onCollapse != null)
                  _MiniButton(
                    icon: widget.collapsed == true
                        ? LucideIcons.chevronDown
                        : LucideIcons.chevronUp,
                    tooltip: widget.collapsed == true
                        ? context.tr('Expand {title}', {'title': widget.title})
                        : context.tr('Collapse {title}', {
                            'title': widget.title,
                          }),
                    onTap: widget.onCollapse!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppTooltip(
      message: tooltip,
      child: AppPressable(
        onTap: onTap,
        pressScale: 1,
        semanticLabel: tooltip,
        builder: (context, s) => AnimatedContainer(
          duration: Motion.fast,
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Rad.sm),
            color: active
                ? p.ghostBg
                : (s.hover ? p.bgSecondaryHover : Colors.transparent),
          ),
          child: Icon(
            icon,
            size: 16,
            color: active
                ? p.ghostFg
                : (s.hover ? p.iconPrimary : p.iconSecondary),
          ),
        ),
      ),
    );
  }
}

/// A filter that closes itself when it loses focus while empty (a click
/// anywhere else, Tab) or on Esc; with text in it, it stays open.
class _FilterField extends StatefulWidget {
  const _FilterField({
    required this.value,
    required this.hint,
    required this.onChanged,
    required this.onDismiss,
  });
  final String value;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onDismiss;

  @override
  State<_FilterField> createState() => _FilterFieldState();
}

class _FilterFieldState extends State<_FilterField> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_blurred);
  }

  void _blurred() {
    if (!_focus.hasFocus && _controller.text.isEmpty && mounted) {
      widget.onDismiss();
    }
  }

  @override
  void didUpdateWidget(_FilterField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.value) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_blurred)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Active quick search: a pill with a 2px active ring.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, Sp.xs, 12, Sp.sm),
      child: Container(
        height: 36,
        padding: const EdgeInsets.only(left: 8, right: 10),
        decoration: BoxDecoration(
          color: p.bgTertiary,
          borderRadius: BorderRadius.circular(Rad.pill),
          border: Border.all(color: p.borderBtnActive, width: 2),
        ),
        child: Row(
          children: [
            Icon(LucideIcons.search, size: 18, color: p.iconSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      widget.onDismiss,
                },
                child: TextField(
                  contextMenuBuilder: fieldMenu,
                  controller: _controller,
                  focusNode: _focus,
                  autofocus: true,
                  onChanged: widget.onChanged,
                  // A click elsewhere ends the search (desktop fields keep
                  // focus otherwise).
                  onTapOutside: (_) => _focus.unfocus(),
                  style: TextStyle(
                    fontSize: Fs.body,
                    fontWeight: FontWeight.w500,
                    color: p.text,
                  ),
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration.collapsed(
                    hintText: widget.hint,
                    hintStyle: TextStyle(
                      fontSize: Fs.body,
                      fontWeight: FontWeight.w500,
                      color: p.textFaint,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.value.isNotEmpty)
              AppCloseButton(
                size: 16,
                tooltip: context.tr('Clear filter'),
                onPressed: () {
                  _controller.clear();
                  widget.onChanged('');
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Accepts dragged notes and/or notebooks and tells [builder] whether
/// something acceptable is hovering, so the row can highlight.
class _DropZone extends StatelessWidget {
  const _DropZone({required this.builder, this.onNotes, this.onNotebook});

  final Widget Function(bool active) builder;
  final void Function(List<String> ids)? onNotes;
  final void Function(String id)? onNotebook;

  bool _accepts(Object? data) =>
      (data is NoteDragData && onNotes != null) ||
      (data is NotebookDragData && onNotebook != null);

  @override
  Widget build(BuildContext context) => DragTarget<Object>(
    onWillAcceptWithDetails: (d) => _accepts(d.data),
    onAcceptWithDetails: (d) {
      final data = d.data;
      if (data is NoteDragData) onNotes?.call(data.ids);
      if (data is NotebookDragData) onNotebook?.call(data.id);
    },
    builder: (context, candidates, _) => builder(candidates.isNotEmpty),
  );
}

/// A level of the tag tree. Tags named "a/b" nest under "a"; a parent that
/// is not a tag itself has [tag] == null.
class TagNode {
  TagNode(this.path, this.name, {this.tag});
  final String path; // lower-case full path
  final String name; // last segment, as written
  Tag? tag;
  final List<TagNode> children = [];

  /// Notes (not trashed) carrying this tag or one below it.
  int count = 0;

  static TagNode build(Library lib, {String filter = ''}) {
    final root = TagNode('', '');
    final byPath = <String, TagNode>{'': root};
    final sorted = [...lib.tags]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final tag in sorted) {
      final parts = [
        for (final p in tag.name.split('/'))
          if (p.trim().isNotEmpty) p.trim(),
      ];
      if (parts.isEmpty) continue;
      var parent = root;
      for (var i = 0; i < parts.length; i++) {
        final path = parts.take(i + 1).join('/').toLowerCase();
        final node = byPath[path] ??= () {
          final created = TagNode(path, parts[i]);
          parent.children.add(created);
          return created;
        }();
        if (i == parts.length - 1) node.tag = tag;
        parent = node;
      }
    }
    final tagPath = {
      for (final t in lib.tags)
        t.id: [
          for (final p in t.name.split('/'))
            if (p.trim().isNotEmpty) p.trim(),
        ].join('/').toLowerCase(),
    };
    for (final n in lib.notes.values) {
      if (n.trashed) continue;
      final paths = <String>{};
      for (final id in n.tagIds) {
        final full = tagPath[id];
        if (full == null || full.isEmpty) continue;
        final parts = full.split('/');
        for (var i = 1; i <= parts.length; i++) {
          paths.add(parts.take(i).join('/'));
        }
      }
      for (final p in paths) {
        byPath[p]?.count++;
      }
    }
    final f = filter.trim().toLowerCase();
    if (f.isNotEmpty) _prune(root, f);
    return root;
  }

  /// Keeps nodes that match [filter] or have a matching descendant.
  static bool _prune(TagNode node, String filter) {
    node.children.removeWhere((c) => !_prune(c, filter));
    return node.path.contains(filter) || node.children.isNotEmpty;
  }
}

/// Settings, trash (with its note count), a coffee cup that opens the
/// sponsor page and, on the right, the update check. Settings and trash are
/// named in full when the sidebar is wide enough for the app's language;
/// every icon names itself on hover.
class _SidebarFooter extends ConsumerStatefulWidget {
  const _SidebarFooter({
    required this.trashCount,
    required this.trashSelected,
    required this.onTrash,
  });

  final int trashCount;
  final bool trashSelected;
  final VoidCallback onTrash;

  @override
  ConsumerState<_SidebarFooter> createState() => _SidebarFooterState();
}

class _SidebarFooterState extends ConsumerState<_SidebarFooter>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final AppUpdater _updater = ref.read(appUpdaterProvider);
  late UpdatePhase _phase = _updater.phase;

  @override
  void initState() {
    super.initState();
    _updater.addListener(_updaterChanged);
  }

  @override
  void dispose() {
    _updater.removeListener(_updaterChanged);
    _spin.dispose();
    super.dispose();
  }

  /// Rebuilds for progress and tells the user when a download ends.
  void _updaterChanged() {
    final previous = _phase;
    _phase = _updater.phase;
    if (!mounted) return;
    setState(() {});
    if (previous != UpdatePhase.downloading || _phase == previous) return;
    final info = _updater.info;
    if (_phase == UpdatePhase.ready && info != null) {
      AppNotifications.show(
        context,
        context.tr('Markbit {version} is ready. Restart to update.', {
          'version': info.version,
        }),
        kind: NoticeKind.success,
        actionLabel: context.tr('Restart'),
        onAction: _install,
        duration: const Duration(seconds: 12),
      );
    } else if (_phase == UpdatePhase.failed) {
      AppNotifications.show(
        context,
        context.tr('Could not download the update.'),
        kind: NoticeKind.error,
        actionLabel: info == null || info.url.isEmpty
            ? null
            : context.tr('Download'),
        onAction: info == null || info.url.isEmpty
            ? null
            : () => openExternalLink(info.url),
      );
    }
  }

  Future<void> _install() async {
    if (await _updater.install() || !mounted) return;
    AppNotifications.show(
      context,
      context.tr(
        'Some notes could not be saved, so the update was not installed.',
      ),
      kind: NoticeKind.error,
    );
  }

  Future<void> _onUpdateTap() async {
    switch (_updater.phase) {
      case UpdatePhase.ready:
        return _install();
      case UpdatePhase.checking || UpdatePhase.downloading:
        return;
      case UpdatePhase.idle || UpdatePhase.failed:
        return _checkUpdates();
    }
  }

  Future<void> _checkUpdates() async {
    _spin.repeat();
    String message;
    NoticeKind kind = NoticeKind.info;
    String? action;
    VoidCallback? onAction;
    try {
      final info = await _updater.check();
      if (!mounted) return;
      if (info.available && _updater.phase == UpdatePhase.downloading) {
        message = context.tr(
          'Downloading Markbit {version}. You can keep working.',
          {'version': info.version},
        );
      } else if (info.available) {
        message = context.tr('Markbit {version} is available.', {
          'version': info.version,
        });
        if (info.url.isNotEmpty) {
          action = context.tr('Download');
          onAction = () => openExternalLink(info.url);
        }
      } else {
        message = context.tr('Markbit is up to date ({version}).', {
          'version': appVersion,
        });
        kind = NoticeKind.success;
      }
    } catch (_) {
      if (!mounted) return;
      message = context.tr('Could not check for updates.');
      kind = NoticeKind.error;
    } finally {
      _spin
        ..stop()
        ..reset();
    }
    if (!mounted) return;
    AppNotifications.show(
      context,
      message,
      kind: kind,
      actionLabel: action,
      onAction: onAction,
    );
  }

  /// Checks for updates; while an update downloads it shows the progress,
  /// and once it is ready it restarts Markbit into the new version.
  Widget _updateButton(BuildContext context) {
    final p = context.palette;
    final version = _updater.info?.version ?? '';
    final (String tooltip, Widget icon) = switch (_phase) {
      UpdatePhase.downloading => (
        context.tr('Downloading Markbit {version}… {percent}%', {
          'version': version,
          'percent': '${((_updater.progress ?? 0) * 100).round()}',
        }),
        SizedBox.square(
          dimension: _footerIcon - 3,
          child: CircularProgressIndicator(
            value: _updater.progress,
            strokeWidth: 2,
            color: p.accent,
            backgroundColor: p.iconSecondary.withValues(alpha: 0.25),
          ),
        ),
      ),
      UpdatePhase.ready => (
        context.tr('Restart to update to Markbit {version}', {
          'version': version,
        }),
        Icon(LucideIcons.circleArrowUp, size: _footerIcon, color: p.accent),
      ),
      UpdatePhase.checking => (
        context.tr('Checking for updates…'),
        RotationTransition(
          turns: _spin,
          child: Icon(
            LucideIcons.refreshCw,
            size: _footerIcon,
            color: p.iconSecondary,
          ),
        ),
      ),
      UpdatePhase.idle || UpdatePhase.failed => (
        context.tr('Check for updates'),
        RotationTransition(
          turns: _spin,
          child: Icon(
            LucideIcons.refreshCw,
            size: _footerIcon,
            color: p.iconSecondary,
          ),
        ),
      ),
    };
    return _FooterIcon(
      key: const ValueKey('sidebar-updates'),
      tooltip: tooltip,
      onTap: _updater.busy ? null : _onUpdateTap,
      child: icon,
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final labels = [context.tr('Settings'), context.tr('Trash')];
        var width = 4 * _FooterIcon.width + 4 * 2;
        for (final label in labels) {
          final text = TextPainter(
            text: TextSpan(text: label, style: _FooterIcon.labelStyle(context)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          width += text.width + Sp.sm;
          text.dispose();
        }
        return _row(context, labelled: width <= constraints.maxWidth);
      },
    ),
  );

  Widget _row(BuildContext context, {required bool labelled}) {
    final p = context.palette;
    return Row(
      spacing: 2,
      children: [
        _FooterIcon(
          key: const ValueKey('sidebar-settings'),
          tooltip: context.tr('Settings'),
          label: labelled ? context.tr('Settings') : null,
          onTap: () => showSettingsDialog(context),
          child: Icon(
            LucideIcons.settings,
            size: _footerIcon,
            color: p.iconSecondary,
          ),
        ),
        _FooterIcon(
          key: const ValueKey('sidebar-trash'),
          tooltip: context.tr('Trash'),
          label: labelled ? context.tr('Trash') : null,
          selected: widget.trashSelected,
          onTap: widget.onTrash,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                LucideIcons.trash2,
                size: _footerIcon,
                color: p.iconSecondary,
              ),
              if (widget.trashCount > 0)
                Positioned(
                  right: -7,
                  top: -6,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 14),
                    height: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.textMuted,
                      borderRadius: BorderRadius.circular(Rad.pill),
                      border: Border.all(color: p.sidebarBg, width: 1.5),
                    ),
                    child: Text(
                      widget.trashCount > 99 ? '99+' : '${widget.trashCount}',
                      style: TextStyle(
                        color: p.sidebarBg,
                        fontSize: 8.5,
                        height: 1,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _FooterIcon(
          key: const ValueKey('sidebar-coffee'),
          tooltip: context.tr('Support Markbit'),
          onTap: () => openExternalLink(sponsorPage),
          child: Icon(
            LucideIcons.coffee,
            size: _footerIcon,
            color: p.iconSecondary,
          ),
        ),
        const Spacer(),
        _updateButton(context),
      ],
    );
  }
}

/// Footer icons are a bit larger than toolbar icons.
const double _footerIcon = 17;

class _FooterIcon extends StatelessWidget {
  const _FooterIcon({
    super.key,
    required this.tooltip,
    required this.child,
    this.label,
    this.onTap,
    this.selected = false,
  });

  final String tooltip;
  final Widget child;

  /// Written next to the icon when there is room.
  final String? label;
  final VoidCallback? onTap;
  final bool selected;

  static const double width = 32;

  static TextStyle labelStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(
        TextStyle(color: context.palette.textMuted, fontSize: Fs.caption),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      preferBelow: false,
      child: AppPressable(
        onTap: onTap ?? () {},
        semanticLabel: tooltip,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          constraints: const BoxConstraints(minWidth: width),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: selected
                ? p.fill
                : st.hovered
                ? p.menuHover
                : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.btn),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              child,
              if (label case final label?) ...[
                const SizedBox(width: Sp.sm),
                Text(label, maxLines: 1, style: labelStyle(context)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
