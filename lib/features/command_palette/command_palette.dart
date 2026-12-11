import '../../core/theme/markbit_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/actions.dart';
import '../../application/library_notifier.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/note.dart';
import '../settings/settings_dialog.dart';
import '../templates/templates_dialog.dart';
import '../notelist/bulk_note_actions.dart';
import '../dialogs/import_dialog.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/note_vault.dart';
import '../../core/widgets/highlighted_text.dart';
import '../../core/widgets/status_visuals.dart';
import '../../data/pdf_export_service.dart';
import '../../domain/search_query.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/searchable_picker.dart';
import '../editor/note_history_dialog.dart';
import '../editor/note_lock.dart';
import '../graph/graph_view.dart';
import '../shell/layout_picker.dart';
import '../shell/note_window.dart';
import '../dialogs/calendar_view.dart';
import '../dialogs/task_dashboard.dart';
import '../../application/shortcuts.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/theme_reveal.dart';

class _Entry {
  const _Entry({
    required this.title,
    required this.icon,
    required this.action,
    this.hint,
    this.subtitle,
    this.words = const {},
    this.note = false,
  });
  final String title;
  final String? hint;

  /// Second line: where a note matched, or its notebook.
  final String? subtitle;

  /// Search words to highlight in [title] and [subtitle].
  final Set<String> words;
  final IconData icon;
  final VoidCallback action;
  final bool note;
}

/// Controls which entries the palette opens with.
enum CommandPaletteMode { all, commands, notes }

Future<void> showCommandPalette(
  BuildContext context, {
  CommandPaletteMode mode = CommandPaletteMode.all,
}) {
  return showAppDialog<void>(
    context: context,
    palette: true,
    barrierColor: Colors.black.withValues(alpha: 0.2),
    builder: (context) => Padding(
      padding: EdgeInsets.only(top: MediaQuery.sizeOf(context).height * .12),
      child: Align(
        alignment: Alignment.topCenter,
        child: _Palette(mode: mode),
      ),
    ),
  );
}

class _Palette extends ConsumerStatefulWidget {
  const _Palette({required this.mode});
  final CommandPaletteMode mode;

  @override
  ConsumerState<_Palette> createState() => _PaletteState();
}

class _PaletteState extends ConsumerState<_Palette> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  int _index = 0;
  static const _rowHeight = Density.control;
  static const _groupHeight = Sp.xl;
  static const _resultsPadding = Sp.xs;

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static bool _fuzzy(String text, String query) {
    if (query.isEmpty) return true;
    final t = text.toLowerCase();
    final q = query.toLowerCase();
    if (t.contains(q)) return true;
    var i = 0;
    for (var k = 0; k < t.length && i < q.length; k++) {
      if (t[k] == q[i]) i++;
    }
    return i == q.length;
  }

  List<_Entry> _commands(BuildContext ctx) {
    final container = ProviderScope.containerOf(context);
    final keys = ref.read(shortcutsProvider);
    void close() => Navigator.of(context).pop();

    return [
      _Entry(
        title: context.tr('Import files'),
        icon: LucideIcons.upload,
        action: () {
          close();
          showImportDialog(ctx);
        },
      ),
      _Entry(
        title: context.tr('Import from Obsidian, Notion, Evernote, Joplin…'),
        icon: LucideIcons.arrowDownToLine,
        action: () {
          final navigator = Navigator.of(context);
          close();
          showImportSourcePicker(navigator.context);
        },
      ),
      _Entry(
        title: context.tr('Import from folder…'),
        icon: LucideIcons.folderOpen,
        action: () {
          close();
          showImportDialog(ctx, folder: true);
        },
      ),
      _Entry(
        title: context.tr('New note'),
        hint: keys[AppShortcut.newNote]!.label,
        icon: LucideIcons.squarePen,
        action: () {
          close();
          createNoteInContext(container);
        },
      ),
      _Entry(
        title: context.tr('New canvas'),
        icon: LucideIcons.shapes,
        action: () {
          close();
          createNoteInContext(container, kind: NoteKind.canvas);
        },
      ),
      _Entry(
        title: context.tr('Daily note'),
        icon: LucideIcons.calendarDays,
        action: () {
          close();
          final note = container.read(libraryProvider.notifier).dailyNote();
          container.read(openNoteProvider.notifier).open(note.id);
        },
      ),
      _Entry(
        title: context.tr('Open canvas home'),
        icon: LucideIcons.shapes,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          container
              .read(navFilterProvider.notifier)
              .select(const NavFilter.canvas());
          container.read(searchTextProvider.notifier).set('');
          container.read(focusModeProvider.notifier).set(false);
          container.read(notesOverviewProvider.notifier).set(true);
        },
      ),
      _Entry(
        title: context.tr('New code note (Python)'),
        icon: LucideIcons.squareTerminal,
        action: () {
          close();
          createNoteInContext(
            container,
            kind: NoteKind.code,
            language: 'python',
          );
        },
      ),
      _Entry(
        title: context.tr('New code note (JavaScript)'),
        icon: LucideIcons.fileCode,
        action: () {
          close();
          createNoteInContext(
            container,
            kind: NoteKind.code,
            language: 'javascript',
          );
        },
      ),
      _Entry(
        title: context.tr('Note templates\u2026'),
        icon: LucideIcons.layoutTemplate,
        action: () {
          final host = Navigator.of(context).context;
          close();
          showTemplatesDialog(host);
        },
      ),
      if (ref.read(templateTargetProvider) != null)
        _Entry(
          title: context.tr('Insert template…'),
          icon: LucideIcons.fileInput,
          action: () {
            final host = Navigator.of(context).context;
            close();
            showTemplatesDialog(host, insertOnly: true);
          },
        ),
      if (!PlatformInfo.isMobile && ref.read(openNoteIdProvider) != null)
        _Entry(
          title: context.tr('Open side by side'),
          icon: LucideIcons.columns2,
          action: () async {
            final host = Navigator.of(context).context;
            final title = context.tr('Open side by side');
            final current = container.read(openNoteIdProvider);
            final library = container.read(libraryProvider);
            final selected = container.read(noteSelectionProvider).ids;
            final open = container.read(openNoteProvider.notifier);
            close();
            if (selected.length == 1 &&
                selected.single != current &&
                library.notes[selected.single]?.trashed == false) {
              open.openSideBySide(selected.single);
              return;
            }
            final notes =
                library.notes.values
                    .where((note) => !note.trashed && note.id != current)
                    .toList()
                  ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
            final picked = await showSearchablePicker<String>(
              host,
              title: title,
              options: [
                for (final note in notes)
                  PickerOption(note.id, note.displayTitle),
              ],
            );
            if (picked != null && host.mounted) open.openSideBySide(picked);
          },
        ),
      for (final layout in WorkspaceLayout.values)
        _Entry(
          title: context.tr('Layout: {name}', {
            'name': context.tr(layout.label),
          }),
          hint: layout == WorkspaceLayout.noteOnly
              ? keys[AppShortcut.focusMode]!.label
              : null,
          icon: layoutIcon(layout),
          action: () {
            close();
            container.read(layoutActionsProvider).apply(layout);
          },
        ),
      _Entry(
        title: context.tr('Toggle AI assistant'),
        hint: keys[AppShortcut.aiAssistant]!.label,
        icon: MarkbitIcons.ai,
        action: () {
          close();
          container.read(aiPanelVisibleProvider.notifier).toggle();
        },
      ),
      _Entry(
        title: context.tr('Toggle pinned contents'),
        icon: LucideIcons.list,
        action: () {
          close();
          container.read(outlineVisibleProvider.notifier).toggle();
        },
      ),
      for (final m in ViewMode.values)
        _Entry(
          title: context.tr('View: {name}', {
            'name': context.tr(switch (m) {
              ViewMode.live => 'Live',
              ViewMode.edit => 'Source',
              ViewMode.split => 'Split',
              ViewMode.preview => 'Preview',
            }),
          }),
          icon: switch (m) {
            ViewMode.live => LucideIcons.squarePen,
            ViewMode.edit => LucideIcons.code,
            ViewMode.split => LucideIcons.columns2,
            ViewMode.preview => LucideIcons.eye,
          },
          action: () {
            close();
            container.read(viewModeProvider.notifier).set(m);
          },
        ),
      for (final pal in Palettes.all)
        _Entry(
          title: context.tr('Theme: {name}', {'name': context.tr(pal.name)}),
          icon: LucideIcons.palette,
          action: () {
            close();
            revealTheme(
              () => container
                  .read(settingsProvider.notifier)
                  .update((s) => s.copyWith(themeId: pal.id)),
            );
          },
        ),
      _Entry(
        title: context.tr('Recently opened'),
        icon: LucideIcons.history,
        action: () {
          close();
          container
              .read(navFilterProvider.notifier)
              .select(const NavFilter.recent());
          container.read(notesOverviewProvider.notifier).set(false);
        },
      ),
      _Entry(
        title: context.tr('Starred'),
        icon: LucideIcons.star,
        action: () {
          close();
          container
              .read(navFilterProvider.notifier)
              .select(const NavFilter.starred());
          container.read(notesOverviewProvider.notifier).set(false);
        },
      ),
      _Entry(
        title: context.tr('Tasks'),
        icon: LucideIcons.listChecks,
        action: () {
          final navigator = Navigator.of(context);
          close();
          showTaskDashboard(navigator.context);
        },
      ),
      _Entry(
        title: context.tr('Calendar'),
        icon: LucideIcons.calendar,
        action: () {
          final navigator = Navigator.of(context);
          close();
          showCalendarView(navigator.context);
        },
      ),
      _Entry(
        title: context.tr('Link graph'),
        icon: LucideIcons.waypoints,
        action: () {
          final navigator = Navigator.of(context);
          close();
          showGraphView(navigator.context);
        },
      ),
      _Entry(
        title: context.tr('Next tab'),
        hint: keys[AppShortcut.nextTab]!.label,
        icon: LucideIcons.arrowRightToLine,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          container.read(openNoteProvider.notifier).cycleTab(1);
        },
      ),
      _Entry(
        title: context.tr('Previous tab'),
        hint: keys[AppShortcut.previousTab]!.label,
        icon: LucideIcons.arrowRightToLine,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          container.read(openNoteProvider.notifier).cycleTab(-1);
        },
      ),
      _Entry(
        title: context.tr('Open trash'),
        icon: LucideIcons.trash2,
        action: () {
          close();
          container
              .read(navFilterProvider.notifier)
              .select(const NavFilter.trash());
        },
      ),
      if (container.read(noteVaultProvider).isNotEmpty)
        _Entry(
          title: context.tr('Lock all protected notes'),
          icon: LucideIcons.lockKeyhole,
          action: () {
            close();
            container.read(noteVaultProvider.notifier).lockAll();
          },
        ),
      _Entry(
        title: context.tr('Reopen closed tab'),
        hint: keys[AppShortcut.reopenTab]!.label,
        icon: LucideIcons.rotateCcw,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          container.read(openNoteProvider.notifier).reopenClosedTab();
        },
      ),
      _Entry(
        title: context.tr('Settings'),
        hint: keys[AppShortcut.settings]!.label,
        icon: LucideIcons.settings,
        action: () {
          close();
          showSettingsDialog(ctx);
        },
      ),
    ];
  }

  /// Commands for the open note (move, tag, status, export, history...).
  List<_Entry> _noteCommands() {
    final id = ref.read(openNoteIdProvider);
    final note = id == null ? null : ref.read(noteProvider(id));
    if (note == null || note.trashed) return const [];
    final container = ProviderScope.containerOf(context);
    final navigator = Navigator.of(context);
    final library = container.read(libraryProvider.notifier);
    final title = note.displayTitle;
    // Dialogs open from the navigator's context: the palette's own context
    // is gone once it closes.
    BuildContext host() => navigator.context;
    void close() => navigator.pop();
    String forNote(String label) => '$label \u2014 $title';

    return [
      _Entry(
        title: forNote(context.tr('Move to notebook\u2026')),
        icon: LucideIcons.folderInput,
        action: () async {
          close();
          final lib = container.read(libraryProvider);
          final chosen = await showSearchablePicker<String>(
            host(),
            title: context.tr('Move to notebook'),
            selected: note.notebookId,
            options: [
              for (final nb in lib.notebooks)
                PickerOption(
                  nb.id,
                  nb.isInbox ? context.tr('General') : lib.notebookPath(nb.id),
                  icon: nb.isInbox ? LucideIcons.inbox : LucideIcons.folder,
                ),
            ],
          );
          if (chosen != null) library.setNotebook(note.id, chosen);
        },
      ),
      _Entry(
        title: forNote(context.tr('Add or remove tag\u2026')),
        icon: LucideIcons.tag,
        action: () async {
          close();
          final lib = container.read(libraryProvider);
          final chosen = await showSearchablePicker<String>(
            host(),
            title: context.tr('Tags'),
            options: [
              for (final t in lib.tags)
                PickerOption(
                  t.id,
                  t.name,
                  icon: note.tagIds.contains(t.id)
                      ? LucideIcons.squareCheck
                      : LucideIcons.square,
                ),
            ],
          );
          if (chosen != null) library.toggleTag(note.id, chosen);
        },
      ),
      _Entry(
        title: forNote(context.tr('Change status\u2026')),
        icon: LucideIcons.flag,
        action: () async {
          close();
          final palette = context.palette;
          final chosen = await showSearchablePicker<NoteStatus>(
            host(),
            title: context.tr('Status'),
            selected: note.status,
            options: [
              for (final st in NoteStatus.values)
                PickerOption(
                  st,
                  context.tr(st.label),
                  icon: statusVisual(st, palette).icon,
                ),
            ],
          );
          if (chosen != null) library.setStatus(note.id, chosen);
        },
      ),
      _Entry(
        title: forNote(
          context.tr(note.starred ? 'Remove from starred' : 'Add to starred'),
        ),
        icon: note.starred ? LucideIcons.starOff : LucideIcons.star,
        action: () {
          close();
          library.toggleStar(note.id);
        },
      ),
      _Entry(
        title: forNote(context.tr(note.pinned ? 'Unpin' : 'Pin to top')),
        icon: note.pinned ? LucideIcons.pinOff : LucideIcons.pin,
        action: () {
          close();
          library.togglePin(note.id);
        },
      ),
      _Entry(
        title: forNote(context.tr('Export PDF')),
        icon: LucideIcons.fileDown,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          final current = container.read(noteProvider(note.id));
          if (current != null) PdfExportService.export(host(), current);
        },
      ),
      _Entry(
        title: forNote(context.tr('Print')),
        icon: LucideIcons.printer,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          final current = container.read(noteProvider(note.id));
          if (current != null) {
            PdfExportService.export(host(), current, print: true);
          }
        },
      ),
      if (!note.isLocked)
        _Entry(
          title: forNote(context.tr('Version history')),
          icon: LucideIcons.history,
          action: () {
            close();
            container.read(persistenceProvider).flushEditors();
            showNoteHistory(host(), ref, note.id);
          },
        ),
      _Entry(
        title: forNote(context.tr('Duplicate')),
        icon: LucideIcons.copy,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          final copy = library.duplicate(note.id);
          if (copy != null) {
            container.read(openNoteProvider.notifier).open(copy.id);
          }
        },
      ),
      if (!note.isLocked)
        _Entry(
          title: forNote(context.tr('Lock with password\u2026')),
          icon: LucideIcons.lock,
          action: () {
            close();
            container.read(persistenceProvider).flushEditors();
            showLockNoteDialog(host(), note.id);
          },
        )
      else if (container.read(noteVaultProvider).containsKey(note.id))
        _Entry(
          title: forNote(context.tr('Lock now')),
          icon: LucideIcons.lock,
          action: () {
            close();
            container.read(noteVaultProvider.notifier).lock(note.id);
          },
        ),
      if (canOpenNoteWindows && ref.read(noteWindowProvider) == null)
        _Entry(
          title: forNote(context.tr('Open in new window')),
          icon: LucideIcons.externalLink,
          action: () {
            close();
            openNoteWindow(host(), ref, note.id);
          },
        ),
      _Entry(
        title: forNote(context.tr('Show in link graph')),
        icon: LucideIcons.waypoints,
        action: () {
          close();
          showGraphView(host(), focusId: note.id);
        },
      ),
      _Entry(
        title: forNote(context.tr('Close tab')),
        hint: ref.read(shortcutsProvider)[AppShortcut.closeTab]!.label,
        icon: LucideIcons.appWindow,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          container.read(openNoteProvider.notifier).closeTab(note.id);
        },
      ),
      _Entry(
        title: forNote(context.tr('Move to trash')),
        icon: LucideIcons.trash2,
        action: () {
          close();
          container.read(persistenceProvider).flushEditors();
          library.trash(note.id);
          showToast(
            host(),
            context.tr('Moved to trash'),
            actionLabel: context.tr('Undo'),
            onAction: () => library.restore(note.id),
          );
        },
      ),
    ];
  }

  /// The note rows for the last query, kept while the text, the library and
  /// the recent list stay the same: moving the selection with the arrow keys
  /// or the mouse rebuilds the palette, and must not search every note again.
  (String, Library, List<String>)? _noteKey;
  List<_Entry> _noteRows = const [];

  List<_Entry> _results(BuildContext ctx) {
    final raw = _controller.text;
    final hasPrefix = raw.startsWith('>');
    final commandsOnly =
        widget.mode == CommandPaletteMode.commands || hasPrefix;
    final q = (hasPrefix ? raw.substring(1) : raw).trim();

    if (commandsOnly) {
      return [
        ..._noteCommands(),
        ..._commands(ctx),
      ].where((c) => _fuzzy(c.title, q)).toList();
    }

    final lib = ref.read(libraryProvider);
    final recent = ref.read(recentNotesProvider);
    final key = _noteKey;
    if (key == null ||
        key.$1 != q ||
        !identical(key.$2, lib) ||
        !identical(key.$3, recent)) {
      _noteKey = (q, lib, recent);
      _noteRows = _noteEntries(q, lib, recent);
    }
    if (widget.mode == CommandPaletteMode.notes) return _noteRows;
    final commands = [
      ..._noteCommands(),
      ..._commands(ctx),
    ].where((c) => _fuzzy(c.title, q)).toList();
    return [..._noteRows, ...commands];
  }

  List<_Entry> _noteEntries(String q, Library lib, List<String> recent) {
    final container = ProviderScope.containerOf(context);
    final List<Note> notes;
    final query = SearchQuery.parse(q);
    if (q.isEmpty) {
      // Nothing typed: the most recently opened notes.
      notes = recent
          .map((id) => lib.notes[id])
          .whereType<Note>()
          .where((n) => !n.trashed)
          .toList();
      if (notes.length < 6) {
        notes.addAll(
          (lib.notes.values
                  .where((n) => !n.trashed && !recent.contains(n.id))
                  .toList()
                ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)))
              .take(6 - notes.length),
        );
      }
    } else {
      // Same engine as the note list: titles, content, tags and filters.
      final scored = <(Note, int)>[];
      for (final n in lib.notes.values) {
        if (n.trashed) continue;
        final score = query.match(
          n,
          tagNames: [for (final id in n.tagIds) lib.tag(id)?.name ?? ''],
          notebookName: lib.notebook(n.notebookId)?.name,
        );
        if (score >= 0) scored.add((n, score));
      }
      scored.sort((a, b) {
        final c = b.$2.compareTo(a.$2);
        return c != 0 ? c : b.$1.updatedAt.compareTo(a.$1.updatedAt);
      });
      notes = [for (final e in scored) e.$1];
    }

    final noteEntries = notes.take(q.isEmpty ? 6 : 12).map((n) {
      final words = query.hasTerms ? query.highlightWords(n) : const <String>{};
      final matchRange =
          words.isEmpty || n.isLocked || n.kind == NoteKind.canvas
          ? null
          : firstMatchRange(n.body, words);
      final inBody = words.isEmpty || n.isLocked
          ? null
          : snippetAround(n.readableBody, words, max: 90);
      return _Entry(
        title: n.displayTitle,
        subtitle: inBody ?? lib.notebookPath(n.notebookId),
        words: words,
        hint: n.starred ? '\u2605' : null,
        icon: n.isLocked
            ? LucideIcons.lock
            : n.kind == NoteKind.code
            ? LucideIcons.code
            : n.kind == NoteKind.canvas
            ? LucideIcons.shapes
            : LucideIcons.fileText,
        note: true,
        action: () {
          Navigator.of(context).pop();
          if (matchRange != null) {
            container
                .read(libraryProvider.notifier)
                .queueReveal(n.id, matchRange.$1, matchRange.$2);
          }
          container.read(openNoteProvider.notifier).open(n.id);
        },
      );
    });

    return noteEntries.toList();
  }

  bool _startsGroup(List<_Entry> results, int i) =>
      i == 0 || results[i].note != results[i - 1].note;

  void _move(int delta, List<_Entry> results) {
    if (results.isEmpty) return;
    setState(() => _index = (_index + delta) % results.length);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      var target = _resultsPadding + _index * _rowHeight;
      for (var i = 0; i <= _index; i++) {
        if (_startsGroup(results, i)) target += _groupHeight;
      }
      final groupTop = _startsGroup(results, _index)
          ? target - _groupHeight
          : target;
      final pos = _scroll.position;
      final bottom = target + _rowHeight;
      if (_index == 0) {
        _scroll.jumpTo(0);
      } else if (groupTop < pos.pixels) {
        _scroll.jumpTo(groupTop.clamp(0, pos.maxScrollExtent));
      } else if (bottom > pos.pixels + pos.viewportDimension) {
        _scroll.jumpTo(
          (bottom - pos.viewportDimension).clamp(0, pos.maxScrollExtent),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final results = _results(context);
    if (_index >= results.length) _index = 0;
    final query = _controller.text;
    final media = MediaQuery.sizeOf(context);

    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: (media.height * .76).clamp(200, 520),
        ),
        margin: const EdgeInsets.symmetric(horizontal: Sp.lg),
        decoration: ShapeDecoration(
          color: p.surface,
          shadows: p.shadowSidebar,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Rad.lg),
            side: BorderSide(color: p.border),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _move(1, results),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _move(-1, results),
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    Navigator.of(context).pop(),
                const SingleActivator(LogicalKeyboardKey.enter): () {
                  if (results.isNotEmpty) results[_index].action();
                },
              },
              child: Container(
                height: Density.toolbar,
                padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.separator)),
                ),
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: Motion.fast,
                      child: Icon(
                        LucideIcons.search,
                        key: ValueKey(query.isEmpty),
                        size: 16,
                        color: query.isEmpty ? p.iconTertiary : p.iconSecondary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        autofocus: true,
                        onChanged: (_) {
                          if (_scroll.hasClients) _scroll.jumpTo(0);
                          setState(() => _index = 0);
                        },
                        style: TextStyle(
                          fontSize: Fs.body,
                          fontWeight: FontWeight.w500,
                          color: p.text,
                        ),
                        decoration: InputDecoration.collapsed(
                          hintText: context.tr(
                            widget.mode == CommandPaletteMode.commands
                                ? 'Search commands\u2026'
                                : 'Search notes and content, or type > for commands',
                          ),
                          filled: false,
                          hintStyle: TextStyle(
                            fontSize: Fs.body,
                            fontWeight: FontWeight.w500,
                            color: p.textFaint,
                          ),
                        ),
                      ),
                    ),
                    // The clear button pops in once there is a query.
                    AnimatedScale(
                      scale: query.isEmpty ? .5 : 1,
                      duration: Motion.fast,
                      curve: Motion.out,
                      child: AnimatedOpacity(
                        opacity: query.isEmpty ? 0 : 1,
                        duration: Motion.fast,
                        child: IgnorePointer(
                          ignoring: query.isEmpty,
                          child: AppPressable(
                            pressScale: 1,
                            semanticLabel: context.tr('Clear search'),
                            onTap: () => setState(() {
                              _controller.clear();
                              if (_scroll.hasClients) _scroll.jumpTo(0);
                              _index = 0;
                            }),
                            builder: (context, s) => Icon(
                              LucideIcons.circleX,
                              size: 16,
                              color: s.hover ? p.iconSecondary : p.iconTertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: AnimatedSize(
                duration: Motion.normal,
                curve: Motion.out,
                alignment: Alignment.topCenter,
                child: results.isEmpty
                    ? SizedBox(
                        height: 112,
                        width: double.infinity,
                        child: Center(
                          child: Text(
                            context.tr('No results'),
                            style: TextStyle(
                              color: p.textFaint,
                              fontSize: Fs.body,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        controller: _scroll,
                        padding: const EdgeInsets.all(_resultsPadding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < results.length; i++) ...[
                              if (_startsGroup(results, i))
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: Sp.sm,
                                  ),
                                  child: SizedBox(
                                    height: _groupHeight,
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        context.tr(
                                          results[i].note
                                              ? 'Notes'
                                              : 'Commands',
                                        ),
                                        style: TextStyle(
                                          color: p.textFaint,
                                          fontSize: Fs.caption,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              _row(context, results[i], i),
                            ],
                          ],
                        ),
                      ),
              ),
            ),
            Container(
              height: Density.control,
              padding: const EdgeInsets.symmetric(horizontal: Sp.md),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.separator)),
              ),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                child: Row(
                  spacing: Sp.md,
                  children: [
                    _FooterHint(
                      keys: const ['↑', '↓'],
                      label: context.tr('Navigate'),
                    ),
                    _FooterHint(keys: const ['↵'], label: context.tr('Select')),
                    const Spacer(),
                    _FooterHint(
                      keys: const ['esc'],
                      label: context.tr('Close'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, _Entry e, int i) {
    final p = context.palette;
    final hint = e.hint;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        if (_index != i) setState(() => _index = i);
      },
      child: Semantics(
        button: true,
        selected: _index == i,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: e.action,
          child: Container(
            height: _rowHeight,
            padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
            decoration: Squircle.decoration(
              Rad.md,
              color: _index == i
                  ? (p.fill == p.surface ? p.elevated : p.fill)
                  : null,
            ),
            child: Row(
              spacing: Sp.sm,
              children: [
                Icon(e.icon, size: Density.icon, color: p.textMuted),
                Flexible(
                  flex: 2,
                  fit: e.subtitle == null ? FlexFit.tight : FlexFit.loose,
                  child: HighlightedText(
                    e.title,
                    words: e.words,
                    maxLines: 1,
                    style: TextStyle(color: p.text, fontSize: Fs.small),
                  ),
                ),
                if (e.subtitle case final subtitle?) ...[
                  Expanded(
                    child: HighlightedText(
                      subtitle,
                      words: e.words,
                      maxLines: 1,
                      style: TextStyle(
                        color: p.textFaint,
                        fontSize: Fs.caption,
                      ),
                    ),
                  ),
                ],
                if (hint != null)
                  if (hint == '★')
                    Icon(
                      LucideIcons.star,
                      size: Density.iconSm,
                      color: p.warning,
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: Sp.xs,
                      children: [
                        for (final key in hint.split('+')) _PaletteKey(key),
                      ],
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FooterHint extends StatelessWidget {
  const _FooterHint({required this.keys, required this.label});

  final List<String> keys;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: Sp.xs,
    children: [for (final key in keys) _PaletteKey(key), Text(label)],
  );
}

class _PaletteKey extends StatelessWidget {
  const _PaletteKey(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
      decoration: Squircle.decoration(
        Rad.xs,
        color: p.surface,
        side: BorderSide(color: p.border),
      ),
      height: 18,
      constraints: const BoxConstraints(minWidth: 18),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(color: p.textMuted, fontSize: Fs.micro),
      ),
    );
  }
}
