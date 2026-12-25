import 'package:flutter/widgets.dart' show FocusNode;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../data/models/app_settings.dart';
import '../data/models/library_models.dart';
import '../data/models/note.dart';
import '../domain/note_tasks.dart';
import '../domain/search_query.dart';

import 'providers.dart';
import 'library_notifier.dart';
import 'note_vault.dart';
import 'persistence_coordinator.dart';

String? _activeNoteId(Ref ref) => ref.read(openNoteProvider.exists)
    ? ref.read(activeEditorNoteIdProvider)
    : null;

// ------------------------------------------------------------ simple toggles

class ToggleNotifier extends Notifier<bool> {
  ToggleNotifier(this._initial);
  final bool _initial;

  @override
  bool build() => _initial;

  void set(bool value) => state = value;
  void toggle() => state = !state;
}

NotifierProvider<ToggleNotifier, bool> _toggle(bool initial) =>
    NotifierProvider<ToggleNotifier, bool>(() => ToggleNotifier(initial));

// ------------------------------------------------------------------ layout

/// The three arrangements the layout picker offers. Sidebar + note is the
/// main one; note only is focus mode.
enum WorkspaceLayout {
  sidebarNote('Sidebar + note'),
  listNote('Note list + note'),
  noteOnly('Note only');

  const WorkspaceLayout(this.label);
  final String label;
}

const _layoutKey = 'workspace_layout_v1';

/// The last chosen layout with panels (never note only, so the app does not
/// start with every panel hidden).
WorkspaceLayout _savedLayout(Ref ref) =>
    ref.read(sharedPrefsProvider).getString(_layoutKey) ==
        WorkspaceLayout.listNote.name
    ? WorkspaceLayout.listNote
    : WorkspaceLayout.sidebarNote;

/// The layout the panels currently match, or null for a mix none of the
/// presets describes (both sidebar and note list open).
final workspaceLayoutProvider = Provider<WorkspaceLayout?>((ref) {
  final sidebar = ref.watch(sidebarVisibleProvider);
  final list = ref.watch(noteListVisibleProvider);
  if (ref.watch(focusModeProvider) || (!sidebar && !list)) {
    return WorkspaceLayout.noteOnly;
  }
  if (sidebar && !list) return WorkspaceLayout.sidebarNote;
  if (list && !sidebar) return WorkspaceLayout.listNote;
  return null;
});

/// Shows the panels of [layout] and remembers it for the next launch.
void applyWorkspaceLayout(Ref ref, WorkspaceLayout layout) {
  if (layout == WorkspaceLayout.noteOnly) {
    ref.read(focusModeProvider.notifier).set(true);
    return;
  }
  ref.read(focusModeProvider.notifier).set(false);
  ref
      .read(sidebarVisibleProvider.notifier)
      .set(layout == WorkspaceLayout.sidebarNote);
  ref
      .read(noteListVisibleProvider.notifier)
      .set(layout == WorkspaceLayout.listNote);
  final prefs = ref.read(sharedPrefsProvider);
  ref
      .read(persistenceProvider)
      .write('layout', () => prefs.setString(_layoutKey, layout.name));
}

/// Ctrl+\: sidebar + note → note list + note → note only → …
void cycleWorkspaceLayout(Ref ref) {
  const order = WorkspaceLayout.values;
  final current = ref.read(workspaceLayoutProvider);
  applyWorkspaceLayout(
    ref,
    current == null
        ? WorkspaceLayout.sidebarNote
        : order[(current.index + 1) % order.length],
  );
}

/// Lets widgets (which hold a WidgetRef, not a Ref) change the layout.
final layoutActionsProvider = Provider<LayoutActions>(LayoutActions.new);

class LayoutActions {
  const LayoutActions(this._ref);
  final Ref _ref;
  void apply(WorkspaceLayout layout) => applyWorkspaceLayout(_ref, layout);
  void cycle() => cycleWorkspaceLayout(_ref);
}

class SidebarVisibilityNotifier extends ToggleNotifier {
  SidebarVisibilityNotifier() : super(true);
  @override
  bool build() => _savedLayout(ref) == WorkspaceLayout.sidebarNote;
}

/// Sidebar visible in the wide layout.
final sidebarVisibleProvider =
    NotifierProvider<SidebarVisibilityNotifier, bool>(
      SidebarVisibilityNotifier.new,
    );

class NoteListVisibilityNotifier extends ToggleNotifier {
  NoteListVisibilityNotifier() : super(true);
  @override
  bool build() => _savedLayout(ref) == WorkspaceLayout.listNote;

  @override
  void set(bool value) {
    if (value && ref.read(aiPanelVisibleProvider)) {
      ref.read(aiPanelVisibleProvider.notifier).set(false);
    }
    if (value && ref.read(openNoteProvider.exists)) {
      final open = ref.read(openNoteProvider);
      for (final id in {open.current, open.secondaryId}.whereType<String>()) {
        ref.read(noteUiProvider(id).notifier).ai(false);
      }
    }
    super.set(value);
  }

  @override
  void toggle() => set(!state);
}

final noteListVisibleProvider =
    NotifierProvider<NoteListVisibilityNotifier, bool>(
      NoteListVisibilityNotifier.new,
    );

/// Focus mode hides the sidebar and note list.
final focusModeProvider = _toggle(false);

class OutlineVisibilityNotifier extends ToggleNotifier {
  OutlineVisibilityNotifier() : super(false);
  @override
  void set(bool value) {
    super.set(value);
    final id = _activeNoteId(ref);
    if (id != null) ref.read(noteUiProvider(id).notifier).outline(value);
  }

  @override
  void toggle() {
    final id = _activeNoteId(ref);
    set(!(id == null ? state : ref.read(noteUiProvider(id)).outline));
  }
}

final outlineVisibleProvider =
    NotifierProvider<OutlineVisibilityNotifier, bool>(
      OutlineVisibilityNotifier.new,
    );

class AiPanelVisibilityNotifier extends ToggleNotifier {
  AiPanelVisibilityNotifier() : super(false);

  @override
  void set(bool value) {
    if (value) ref.read(noteListVisibleProvider.notifier).set(false);
    super.set(value);
    final id = _activeNoteId(ref);
    if (id != null) ref.read(noteUiProvider(id).notifier).ai(value);
  }

  @override
  void toggle() {
    final id = _activeNoteId(ref);
    set(!(id == null ? state : ref.read(noteUiProvider(id)).ai));
  }
}

final aiPanelVisibleProvider =
    NotifierProvider<AiPanelVisibilityNotifier, bool>(
      AiPanelVisibilityNotifier.new,
    );

/// True while the main area shows an overview (note cards, the canvas home
/// or one of the [AppPage]s) rather than the open note.
class NotesOverviewNotifier extends ToggleNotifier {
  NotesOverviewNotifier() : super(true);

  @override
  void set(bool value) {
    super.set(value);
    if (!value) ref.read(appPageProvider.notifier)._clear();
  }

  @override
  void toggle() => set(!state);
}

final notesOverviewProvider = NotifierProvider<NotesOverviewNotifier, bool>(
  NotesOverviewNotifier.new,
);

/// Tools that fill the main area, next to the note lists.
enum AppPage { today, tasks, calendar, graph, templates }

/// The page in the main area; null while it shows notes. Opening a note or
/// picking a note list leaves the page.
class AppPageNotifier extends Notifier<AppPage?> {
  @override
  AppPage? build() => null;

  void show(AppPage page) {
    if (ref.read(openNoteProvider.exists)) {
      ref.read(persistenceProvider).flushEditors();
    }
    // A new note made from a page belongs to no notebook, tag or status.
    ref.read(navFilterProvider.notifier).select(const NavFilter.all());
    ref.read(searchTextProvider.notifier).set('');
    ref.read(focusModeProvider.notifier).set(false);
    ref.read(notesOverviewProvider.notifier).set(true);
    state = page;
  }

  void _clear() {
    if (state != null) state = null;
  }
}

final appPageProvider = NotifierProvider<AppPageNotifier, AppPage?>(
  AppPageNotifier.new,
);

/// Shows what the user chose to start with (Settings → General).
void showStartView(ProviderContainer container) {
  switch (container.read(settingsProvider).startView) {
    case StartView.today:
      container.read(appPageProvider.notifier).show(AppPage.today);
    case StartView.lastNote:
      if (container.read(openNoteIdProvider) != null) {
        container.read(notesOverviewProvider.notifier).set(false);
      }
    case StartView.allNotes:
      break;
  }
}

class AiPanelWidthNotifier extends Notifier<double> {
  @override
  double build() =>
      (ref.read(sharedPrefsProvider).getDouble('ai_panel_width_v1') ?? 360)
          .clamp(320.0, 640.0);
  void set(double value) => state = value.clamp(320.0, 640.0);
  void persist() {
    final prefs = ref.read(sharedPrefsProvider);
    final width = state;
    ref.read(persistenceProvider).write('ai-panel-width', () async {
      if (!await prefs.setDouble('ai_panel_width_v1', width)) {
        throw StateError('Could not save panel width');
      }
    });
  }
}

final aiPanelWidthProvider = NotifierProvider<AiPanelWidthNotifier, double>(
  AiPanelWidthNotifier.new,
);

/// Focus node of the note-list filter field (Ctrl+F focuses it).
final filterFocusProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'note-filter');
  ref.onDispose(node.dispose);
  return node;
});

class ViewModeNotifier extends Notifier<ViewMode> {
  @override
  ViewMode build() => ref.read(settingsProvider).defaultViewMode;
  void set(ViewMode mode) {
    state = mode;
    final id = _activeNoteId(ref);
    if (id != null) ref.read(noteUiProvider(id).notifier).mode(mode);
  }
}

final viewModeProvider = NotifierProvider<ViewModeNotifier, ViewMode>(
  ViewModeNotifier.new,
);

// ---------------------------------------------------- note-specific editor UI
class EditorFocusNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String id) {
    if (state != id) state = id;
  }
}

final editorFocusProvider = NotifierProvider<EditorFocusNotifier, String?>(
  EditorFocusNotifier.new,
);
final activeEditorNoteIdProvider = Provider<String?>((ref) {
  final opened = ref.watch(openNoteProvider);
  final focused = ref.watch(editorFocusProvider);
  return focused != null &&
          (focused == opened.current || focused == opened.secondaryId)
      ? focused
      : opened.current;
});

final templateTargetProvider = Provider<String?>((ref) {
  if (ref.watch(notesOverviewProvider)) return null;
  final id = ref.watch(activeEditorNoteIdProvider);
  if (id == null) return null;
  final note = ref.watch(noteProvider(id));
  if (note == null || note.trashed || note.kind == NoteKind.canvas) return null;
  if (note.isLocked && !ref.watch(noteVaultProvider).containsKey(id)) {
    return null;
  }
  if (note.kind == NoteKind.markdown &&
      ref.watch(noteUiProvider(id).select((s) => s.mode)) == ViewMode.preview) {
    return null;
  }
  return id;
});

class TemplateInsertion {
  TemplateInsertion(this.noteId, this.template);

  final String noteId;
  final NoteTemplate template;
}

class TemplateInsertionNotifier extends Notifier<TemplateInsertion?> {
  @override
  TemplateInsertion? build() => null;

  void insert(String noteId, NoteTemplate template) {
    if (ref.read(templateTargetProvider) == noteId) {
      state = TemplateInsertion(noteId, template);
    }
  }
}

final templateInsertionProvider =
    NotifierProvider<TemplateInsertionNotifier, TemplateInsertion?>(
      TemplateInsertionNotifier.new,
    );

class NoteUiState {
  const NoteUiState({
    required this.mode,
    this.ai = false,
    this.outline = false,
    this.search = false,
    this.replace = false,
    this.findRequest = 0,
    this.aiWidth = 360,
  });
  final ViewMode mode;
  final bool ai, outline, search, replace;
  final int findRequest;
  final double aiWidth;
  NoteUiState copyWith({
    ViewMode? mode,
    bool? ai,
    bool? outline,
    bool? search,
    bool? replace,
    int? findRequest,
    double? aiWidth,
  }) => NoteUiState(
    mode: mode ?? this.mode,
    ai: ai ?? this.ai,
    outline: outline ?? this.outline,
    search: search ?? this.search,
    replace: replace ?? this.replace,
    findRequest: findRequest ?? this.findRequest,
    aiWidth: aiWidth ?? this.aiWidth,
  );
}

class NoteUiNotifier extends Notifier<NoteUiState> {
  NoteUiNotifier(this.noteId);
  final String noteId;
  @override
  NoteUiState build() => NoteUiState(
    mode: ref.read(viewModeProvider),
    aiWidth: ref.read(aiPanelWidthProvider),
  );
  void mode(ViewMode value) => state = state.copyWith(mode: value);
  void ai(bool value) {
    if (value) ref.read(noteListVisibleProvider.notifier).set(false);
    state = state.copyWith(ai: value);
  }

  void toggleAi() => ai(!state.ai);
  void outline(bool value) => state = state.copyWith(outline: value);
  void toggleOutline() => outline(!state.outline);
  void search(bool value, {bool? replace}) =>
      state = state.copyWith(search: value, replace: replace);
  void showFind({required bool replace}) => state = state.copyWith(
    mode: state.mode == ViewMode.preview ? ViewMode.live : state.mode,
    search: true,
    replace: replace,
    findRequest: state.findRequest + 1,
  );
  void aiWidth(double value) =>
      state = state.copyWith(aiWidth: value.clamp(320, 640));
  void persistWidth() {
    final sizing = ref.read(aiPanelWidthProvider.notifier);
    sizing.set(state.aiWidth);
    sizing.persist();
  }
}

final noteUiProvider =
    NotifierProvider.family<NoteUiNotifier, NoteUiState, String>(
      NoteUiNotifier.new,
    );

// ------------------------------------------------------------------ nav filter

enum NavKind { all, trash, notebook, status, tag, starred, canvas }

class NavFilter {
  const NavFilter(this.kind, {this.id, this.status});
  const NavFilter.all() : this(NavKind.all);
  const NavFilter.trash() : this(NavKind.trash);
  const NavFilter.notebook(String id) : this(NavKind.notebook, id: id);
  const NavFilter.tag(String id) : this(NavKind.tag, id: id);
  const NavFilter.status(NoteStatus s) : this(NavKind.status, status: s);

  const NavFilter.canvas() : this(NavKind.canvas);
  const NavFilter.starred() : this(NavKind.starred);

  final NavKind kind;
  final String? id;
  final NoteStatus? status;

  @override
  bool operator ==(Object other) =>
      other is NavFilter &&
      other.kind == kind &&
      other.id == id &&
      other.status == status;

  @override
  int get hashCode => Object.hash(kind, id, status);
}

class NavFilterNotifier extends Notifier<NavFilter> {
  @override
  NavFilter build() => const NavFilter.all();
  void select(NavFilter f) {
    state = f;
    ref.read(appPageProvider.notifier)._clear();
  }
}

final navFilterProvider = NotifierProvider<NavFilterNotifier, NavFilter>(
  NavFilterNotifier.new,
);

class SearchTextNotifier extends Notifier<String> {
  Timer? _timer;
  @override
  String build() {
    ref.onDispose(() => _timer?.cancel());
    return '';
  }

  void set(String v) {
    _timer?.cancel();
    state = v;
  }

  void debounce(String v) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 180), () => state = v);
  }

  bool get pending => _timer?.isActive ?? false;
}

final searchTextProvider = NotifierProvider<SearchTextNotifier, String>(
  SearchTextNotifier.new,
);

/// Title for the note-list header.
final navTitleProvider = Provider<String>((ref) {
  final nav = ref.watch(navFilterProvider);
  return switch (nav.kind) {
    NavKind.all => 'All Notes',
    NavKind.trash => 'Trash',
    NavKind.notebook =>
      ref.watch(libraryProvider.select((l) => l.notebook(nav.id)?.name)) ??
          'Notebook',
    NavKind.status => nav.status!.label,
    NavKind.tag =>
      '#${ref.watch(libraryProvider.select((l) => tagPathOf(l, nav.id!))) ?? 'tag'}',

    NavKind.starred => 'Starred',
    NavKind.canvas => 'Canvas',
  };
});

// ------------------------------------------------------------ visible notes

/// Tag filters use a tag id, or `path:<name>` for a parent in the tag tree
/// that is not a tag itself (e.g. "work" when only "work/x" exists).
String? tagPathOf(Library lib, String id) =>
    id.startsWith('path:') ? id.substring(5) : lib.tag(id)?.name;

/// The parsed note-list search, shared by the list and its highlighting.
final searchQueryProvider = Provider<SearchQuery>(
  (ref) => SearchQuery.parse(ref.watch(searchTextProvider)),
);

/// Words to highlight in [note] for the current search (empty when none).
/// Disposed with the tile that shows it: keyed by note version, a kept entry
/// would hold every old version of an edited note in memory.
final searchHighlightProvider = Provider.autoDispose.family<Set<String>, Note>((
  ref,
  note,
) {
  final query = ref.watch(searchQueryProvider);
  return query.hasTerms ? query.highlightWords(note) : const {};
});

final _visibleNoteOrderProvider = Provider((ref) => _VisibleNoteOrder());

final visibleNotesProvider = Provider<List<Note>>((ref) {
  final order = ref.watch(_visibleNoteOrderProvider);
  final lib = ref.watch(libraryProvider);
  final nav = ref.watch(navFilterProvider);
  final sort = ref.watch(
    settingsProvider.select((s) => (s.sortField, s.sortAscending)),
  );

  Set<String>? notebookScope;
  if (nav.kind == NavKind.notebook && nav.id != null) {
    notebookScope = lib.descendantIds(nav.id!);
  }
  // A tag shows its sub-tags too: "work" includes "work/client".
  Set<String>? tagScope;
  if (nav.kind == NavKind.tag && nav.id != null) {
    final path = tagPathOf(lib, nav.id!)?.toLowerCase();
    tagScope = {
      for (final t in lib.tags)
        if (path != null &&
            (t.name.toLowerCase() == path ||
                t.name.toLowerCase().startsWith('$path/')))
          t.id,
    };
  }

  // Canvases live on the Canvas page only; every note view hides them
  // (the trash still lists them so they can be restored).
  final canvases = nav.kind == NavKind.canvas;
  bool inNav(Note n) => switch (nav.kind) {
    NavKind.all => !n.trashed,
    NavKind.trash => n.trashed,
    NavKind.notebook =>
      !n.trashed &&
          n.notebookId != null &&
          notebookScope!.contains(n.notebookId),
    NavKind.status => !n.trashed && n.status == nav.status,
    NavKind.tag => !n.trashed && n.tagIds.any(tagScope!.contains),

    NavKind.starred => !n.trashed && n.starred,
    NavKind.canvas => !n.trashed && n.kind == NoteKind.canvas,
  };
  bool inScope(Note n) =>
      (nav.kind == NavKind.trash || (n.kind == NoteKind.canvas) == canvases) &&
      inNav(n);

  final query = ref.watch(searchQueryProvider);
  int score(Note n) {
    if (!inScope(n)) return -1;
    if (query.isEmpty) return 0;
    return query.match(
      n,
      tagNames: [for (final id in n.tagIds) lib.tag(id)?.name ?? ''],
      notebookName: lib.notebook(n.notebookId)?.name,
    );
  }

  int compare(Note x, Note y) {
    if (nav.kind != NavKind.trash && x.pinned != y.pinned) {
      return x.pinned ? -1 : 1;
    }
    final int c = switch (sort.$1) {
      SortField.updated => x.updatedAt.compareTo(y.updatedAt),
      SortField.created => x.createdAt.compareTo(y.createdAt),
      SortField.title => x.displayTitle.toLowerCase().compareTo(
        y.displayTitle.toLowerCase(),
      ),
    };
    return sort.$2 ? c : -c;
  }

  // Text relevance includes a time-dependent recency bonus. Re-score all
  // matches on each evaluation of a text search.
  if (query.hasTerms) {
    order.clear();
    final scored = <(Note, int)>[];
    for (final note in lib.notes.values) {
      final rank = score(note);
      if (rank >= 0) scored.add((note, rank));
    }
    scored.sort((a, b) {
      // A text search ranks by relevance; pinning only breaks ties.
      final relevance = b.$2.compareTo(a.$2);
      return relevance == 0 ? compare(a.$1, b.$1) : relevance;
    });
    return [for (final entry in scored) entry.$1];
  }

  return order.update(
    lib.notes,
    (nav, sort, lib.notebooks, lib.tags, query, trs('Untitled')),
    (note) => score(note) >= 0,
    compare,
  );
});

/// Keeps the most recent ordering for content saves under the same filters.
class _VisibleNoteOrder {
  Map<String, Note> _input = const {};
  List<Note> _sorted = const [];
  Object? _criteria;
  bool _hasTies = false;

  void clear() {
    _input = const {};
    _sorted = const [];
    _criteria = null;
  }

  List<Note> update(
    Map<String, Note> input,
    Object criteria,
    bool Function(Note) matches,
    Comparator<Note> compare,
  ) {
    final reused = _criteria == criteria
        ? _applySingleEdit(input, matches, compare)
        : null;
    if (reused != null) {
      _sorted = reused;
    } else {
      _sorted = input.values.where(matches).toList()..sort(compare);
      _hasTies = false;
      for (var i = 1; i < _sorted.length; i++) {
        if (compare(_sorted[i - 1], _sorted[i]) == 0) {
          _hasTies = true;
          break;
        }
      }
    }
    _input = input;
    _criteria = criteria;
    return _sorted;
  }

  List<Note>? _applySingleEdit(
    Map<String, Note> input,
    bool Function(Note) matches,
    Comparator<Note> compare,
  ) {
    if (_input.length != input.length) return null;
    Note? before;
    Note? after;
    if (!identical(_input, input)) {
      final previous = _input.entries.iterator;
      for (final entry in input.entries) {
        previous.moveNext();
        if (entry.key != previous.current.key) return null;
        if (identical(entry.value, previous.current.value)) continue;
        if (before != null) return null;
        before = previous.current.value;
        after = entry.value;
      }
    }
    if (before == null) return List.of(_sorted);

    final index = _sorted.indexOf(before);
    final visible = matches(after!);
    if ((index >= 0) != visible) return null;
    if (!visible) return List.of(_sorted);
    // A timestamp can change without the row crossing or joining another
    // sort key. All pairwise comparisons still agree in that case.
    if (compare(before, after) == 0 ||
        _staysBetweenNeighbors(index, before, after, compare)) {
      return List.of(_sorted)..[index] = after;
    }

    // List.sort is unstable. A move can change the order of other tied
    // notes, so replay the full sort if either ordering contains ties.
    if (_hasTies) return null;
    final result = List.of(_sorted)..removeAt(index);
    var low = 0;
    var high = result.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final comparison = compare(after, result[middle]);
      if (comparison == 0) return null;
      if (comparison < 0) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return result..insert(low, after);
  }

  bool _staysBetweenNeighbors(
    int index,
    Note before,
    Note after,
    Comparator<Note> compare,
  ) {
    if (index > 0) {
      final previous = _sorted[index - 1];
      if (compare(previous, before) >= 0 || compare(previous, after) >= 0) {
        return false;
      }
    }
    if (index + 1 == _sorted.length) return true;
    final next = _sorted[index + 1];
    return compare(before, next) < 0 && compare(after, next) < 0;
  }
}

// ------------------------------------------------------------ recent notes

/// Most recently opened notes, newest first; persisted across launches.
class RecentNotesNotifier extends Notifier<List<String>> {
  static const _key = 'recent_notes_v1';
  static const limit = 30;

  @override
  List<String> build() =>
      ref.read(sharedPrefsProvider).getStringList(_key) ?? const [];

  void touch(String id) {
    if (state.isNotEmpty && state.first == id) return;
    state = [id, ...state.where((e) => e != id)].take(limit).toList();
    final snapshot = state;
    final prefs = ref.read(sharedPrefsProvider);
    ref
        .read(persistenceProvider)
        .write('recent-notes', () => prefs.setStringList(_key, snapshot));
  }

  void clear() {
    state = const [];
    final prefs = ref.read(sharedPrefsProvider);
    ref
        .read(persistenceProvider)
        .write('recent-notes', () => prefs.remove(_key));
  }
}

final recentNotesProvider = NotifierProvider<RecentNotesNotifier, List<String>>(
  RecentNotesNotifier.new,
);

// ---------------------------------------------------------------- counts

/// The current day. The workspace renews it at midnight and when the app
/// comes back to the front, so nothing keeps showing yesterday.
final todayProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Open tasks in all notes, and those due by the end of today.
final taskCountsProvider = Provider<({int open, int due})>((ref) {
  ref.watch(noteVaultProvider);
  final notes = ref.watch(libraryProvider).notes.values;
  final library = ref.read(libraryProvider.notifier);
  final now = ref.watch(todayProvider);
  var open = 0, due = 0;
  for (final note in notes) {
    for (final task in noteTasks(library.readable(note.id) ?? note)) {
      if (task.done || task.text.isEmpty) continue;
      open++;
      if (dueByToday(task, now)) due++;
    }
  }
  return (open: open, due: due);
});

class SidebarCounts {
  const SidebarCounts({
    required this.all,
    required this.trash,
    required this.starred,
    required this.notebooks,
    required this.statuses,
    required this.tags,
  });

  final int all;
  final int trash;
  final int starred;
  final Map<String, int> notebooks;
  final Map<NoteStatus, int> statuses;
  final Map<String, int> tags;
}

final sidebarCountsProvider = Provider<SidebarCounts>((ref) {
  ref.watch(
    libraryProvider.select(
      (lib) => _SidebarInputs(lib.notebooks, [
        for (final n in lib.notes.values)
          (
            n.id,
            n.notebookId,
            n.status,
            n.trashed,
            n.tagIds,
            n.kind,
            n.starred,
          ),
      ]),
    ),
  );
  final lib = ref.read(libraryProvider);
  var all = 0;
  var trash = 0;
  var starred = 0;
  final direct = <String, int>{};
  final statuses = <NoteStatus, int>{};
  final tags = <String, int>{};

  for (final n in lib.notes.values) {
    if (n.trashed) {
      trash++;
      continue;
    }
    // Canvases are counted on the Canvas page, not with the notes.
    if (n.kind == NoteKind.canvas) continue;
    all++;
    if (n.starred) starred++;
    if (n.notebookId != null) {
      direct[n.notebookId!] = (direct[n.notebookId!] ?? 0) + 1;
    }
    if (n.status != NoteStatus.none) {
      statuses[n.status] = (statuses[n.status] ?? 0) + 1;
    }
    for (final t in n.tagIds) {
      tags[t] = (tags[t] ?? 0) + 1;
    }
  }

  // Each notebook counts its own notes plus those of nested notebooks. The
  // parent → children map is built once instead of rescanning the notebook
  // list for every notebook; the visited set keeps a cycle from looping.
  final children = <String, List<String>>{};
  for (final nb in lib.notebooks) {
    if (nb.parentId != null) (children[nb.parentId!] ??= []).add(nb.id);
  }
  int rollUp(String id) {
    final seen = <String>{id};
    final stack = [id];
    var sum = 0;
    while (stack.isNotEmpty) {
      final current = stack.removeLast();
      sum += direct[current] ?? 0;
      for (final child in children[current] ?? const <String>[]) {
        if (seen.add(child)) stack.add(child);
      }
    }
    return sum;
  }

  final notebooks = <String, int>{
    for (final nb in lib.notebooks) nb.id: rollUp(nb.id),
  };

  return SidebarCounts(
    all: all,
    trash: trash,
    starred: starred,
    notebooks: notebooks,
    statuses: statuses,
    tags: tags,
  );
});

class _SidebarInputs {
  const _SidebarInputs(this.notebooks, this.notes);
  final Object notebooks;
  final List<(String, String?, NoteStatus, bool, List<String>, NoteKind, bool)>
  notes;
  @override
  bool operator ==(Object other) =>
      other is _SidebarInputs &&
      identical(notebooks, other.notebooks) &&
      listEquals(notes, other.notes);
  @override
  int get hashCode => Object.hash(notebooks, Object.hashAll(notes));
}

// ------------------------------------------------------------- open note

class OpenNoteState {
  const OpenNoteState(
    this.history,
    this.index, {
    this.tabs = const [],
    this.secondaryId,
  });
  final List<String> history, tabs;
  final int index;
  final String? secondaryId;
  String? get current =>
      index >= 0 && index < history.length ? history[index] : null;
  bool get canBack => index > 0;
  bool get canForward => index >= 0 && index < history.length - 1;
}

class OpenNoteNotifier extends Notifier<OpenNoteState> {
  @override
  OpenNoteState build() {
    final prefs = ref.read(sharedPrefsProvider);
    final lib = ref.read(libraryProvider);
    final tabs = (prefs.getStringList('note_tabs_v1') ?? [])
        .where((id) => lib.notes.containsKey(id))
        .toList();
    final active = prefs.getString('note_tab_active_v1');
    final id = tabs.contains(active) ? active : tabs.lastOrNull;
    return OpenNoteState(
      id == null ? [] : [id],
      id == null ? -1 : 0,
      tabs: tabs,
    );
  }

  void _persist() {
    final prefs = ref.read(sharedPrefsProvider);
    final tabs = List<String>.of(state.tabs), id = state.current;
    ref.read(persistenceProvider).write('note-tabs', () async {
      await prefs.setStringList('note_tabs_v1', tabs);
      if (id != null) {
        await prefs.setString('note_tab_active_v1', id);
      } else {
        await prefs.remove('note_tab_active_v1');
      }
    });
  }

  void open(String id) {
    ref.read(notesOverviewProvider.notifier).set(false);
    ref.read(recentNotesProvider.notifier).touch(id);
    if (state.current == id) return;
    final left = state.current;
    var history = [...state.history.take(state.index + 1), id];
    if (history.length > 100) history = history.sublist(history.length - 100);
    state = OpenNoteState(
      history,
      history.length - 1,
      tabs: state.tabs.contains(id) ? state.tabs : [...state.tabs, id],
      secondaryId: state.secondaryId == id ? null : state.secondaryId,
    );
    _persist();
    if (left != null) _leave(left);
  }

  /// Leaving a new note that is still empty drops it and its tab.
  void _leave(String id) {
    if (!ref.read(libraryProvider.notifier).isDraft(id)) return;
    ref.read(persistenceProvider).flushEditors();
    if (!ref.read(libraryProvider.notifier).discardIfBlank(id)) return;
    state = OpenNoteState(
      state.history.where((h) => h != id).toList(),
      state.history.take(state.index + 1).where((h) => h != id).length - 1,
      tabs: state.tabs.where((t) => t != id).toList(),
      secondaryId: state.secondaryId == id ? null : state.secondaryId,
    );
    _persist();
  }

  void split(String? id) {
    state = OpenNoteState(
      state.history,
      state.index,
      tabs: state.tabs,
      secondaryId: id == state.current ? null : id,
    );
  }

  void openSideBySide(String id) {
    if (state.current == null || state.current == id) return;
    if (ref.read(libraryProvider).notes[id]?.trashed != false) return;
    ref.read(persistenceProvider).flushEditors();
    split(id);
    ref.read(notesOverviewProvider.notifier).set(false);
  }

  void closeTab(String id) {
    if (state.tabs.contains(id)) _closeTabs([id]);
  }

  /// Closes every tab except [id], which becomes the open note.
  void closeOtherTabs(String id) =>
      _closeTabs(state.tabs.where((t) => t != id).toList(), keep: id);

  /// Closes the tabs after [id] in the tab strip.
  void closeTabsToRight(String id) {
    final at = state.tabs.indexOf(id);
    if (at < 0) return;
    _closeTabs(state.tabs.sublist(at + 1), keep: id);
  }

  void _closeTabs(List<String> ids, {String? keep}) {
    if (ids.isEmpty) return;
    final closing = ids.toSet();
    ids.forEach(_discardIfBlank);
    final notes = ref.read(libraryProvider).notes;
    bool remains(String id) => !closing.contains(id) && notes.containsKey(id);
    final tabs = state.tabs.where(remains).toList();
    var current = state.current;
    if (!tabs.contains(current)) {
      final previous = state.tabs.indexOf(current ?? '');
      final adjacent = state.tabs
          .take(previous < 0 ? 0 : previous)
          .where(remains)
          .length;
      current = tabs.contains(keep)
          ? keep
          : tabs.isEmpty
          ? null
          : tabs[adjacent.clamp(0, tabs.length - 1)];
    }
    final history = state.history.where(notes.containsKey).toList();
    var index =
        state.history.take(state.index + 1).where(notes.containsKey).length - 1;
    if (current == null) {
      // Back can reopen the last note after the final tab closes.
      index = history.isEmpty ? -1 : history.length;
    } else if (index < 0 || history[index] != current) {
      // Keep the forward entries when the adjacent tab changes the current note.
      index++;
      if (history.elementAtOrNull(index) != current) {
        history.insert(index, current);
      }
    }
    final secondary = state.secondaryId;
    state = OpenNoteState(
      history,
      index,
      tabs: tabs,
      secondaryId:
          secondary != null && secondary != current && remains(secondary)
          ? secondary
          : null,
    );
    _persist();
    _remember(ids);
  }

  /// Recently closed tabs, newest last, for [reopenClosedTab].
  final _closed = <String>[];

  void _remember(List<String> ids) {
    final notes = ref.read(libraryProvider).notes;
    for (final id in ids) {
      if (!notes.containsKey(id)) continue;
      _closed
        ..remove(id)
        ..add(id);
    }
    if (_closed.length > 20) _closed.removeRange(0, _closed.length - 20);
  }

  /// Opens the most recently closed tab whose note still exists.
  bool reopenClosedTab() {
    final notes = ref.read(libraryProvider).notes;
    while (_closed.isNotEmpty) {
      final id = _closed.removeLast();
      final note = notes[id];
      if (note == null || note.trashed || state.tabs.contains(id)) continue;
      open(id);
      return true;
    }
    return false;
  }

  /// A new note closed without any content is dropped rather than kept as an
  /// empty "Untitled" note. Typed text still in an editor is flushed first.
  void _discardIfBlank(String id) {
    final library = ref.read(libraryProvider.notifier);
    if (!library.isDraft(id)) return;
    ref.read(persistenceProvider).flushEditors();
    library.discardIfBlank(id);
  }

  /// Moves tab [id] to position [to] in the tab strip.
  void moveTab(String id, int to) {
    final tabs = [...state.tabs];
    final from = tabs.indexOf(id);
    if (from < 0) return;
    tabs.removeAt(from);
    tabs.insert(to.clamp(0, tabs.length), id);
    state = OpenNoteState(
      state.history,
      state.index,
      tabs: tabs,
      secondaryId: state.secondaryId,
    );
    _persist();
  }

  /// Activates the next (or previous) tab, wrapping around.
  void cycleTab(int delta) {
    final notes = ref.read(libraryProvider).notes;
    final tabs = state.tabs.where(notes.containsKey).toList();
    if (tabs.length < 2) return;
    final at = tabs.indexOf(state.current ?? '');
    open(tabs[((at < 0 ? 0 : at) + delta) % tabs.length]);
  }

  /// Activates the tab at [index] (0-based); the last tab for index >= 8.
  void openTabAt(int index) {
    final notes = ref.read(libraryProvider).notes;
    final tabs = state.tabs.where(notes.containsKey).toList();
    if (tabs.isEmpty) return;
    open(index >= 8 ? tabs.last : tabs[index.clamp(0, tabs.length - 1)]);
  }

  void back() => _step(-1);
  void forward() => _step(1);
  void _step(int dir) {
    final notes = ref.read(libraryProvider).notes;
    var i = state.index + dir;
    while (i >= 0 &&
        i < state.history.length &&
        !notes.containsKey(state.history[i])) {
      i += dir;
    }
    if (i < 0 || i >= state.history.length) return;
    final id = state.history[i];
    state = OpenNoteState(
      state.history,
      i,
      tabs: state.tabs.contains(id) ? state.tabs : [...state.tabs, id],
      secondaryId: state.secondaryId == id ? null : state.secondaryId,
    );
    ref.read(notesOverviewProvider.notifier).set(false);
    ref.read(recentNotesProvider.notifier).touch(id);
    _persist();
  }

  void close() {
    final open = state.tabs;
    state = const OpenNoteState([], -1);
    _persist();
    open.forEach(_discardIfBlank);
  }
}

final openNoteProvider = NotifierProvider<OpenNoteNotifier, OpenNoteState>(
  OpenNoteNotifier.new,
);

final openNoteIdProvider = Provider<String?>(
  (ref) => ref.watch(openNoteProvider.select((s) => s.current)),
);

/// A single note by id. Rebuilds only when that note changes. An unlocked
/// locked note includes its decrypted content (held only in memory).
final noteProvider = Provider.family<Note?, String>((ref, id) {
  final note = ref.watch(libraryProvider.select((l) => l.notes[id]));
  if (note == null || !note.isLocked) return note;
  final content = ref.watch(noteVaultProvider.select((v) => v[id]?.content));
  return content == null
      ? note
      : note.copyWith(
          body: content.body,
          images: content.images,
          attachments: content.attachments,
        );
});

/// Ids of notes whose editor holds edits that are not saved yet.
class UnsavedNotesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  /// Deferred so editors may report from build or dispose.
  void mark(String id, bool unsaved) => Future.microtask(() {
    if (!ref.mounted || state.contains(id) == unsaved) return;
    state = unsaved ? {...state, id} : ({...state}..remove(id));
  });
}

final unsavedNotesProvider =
    NotifierProvider<UnsavedNotesNotifier, Set<String>>(
      UnsavedNotesNotifier.new,
    );

/// Bumped when an open editor must drop its unsaved text and show the
/// library version (e.g. the user chose the copy changed on disk).
class NoteReloadNotifier extends Notifier<Map<String, int>> {
  @override
  Map<String, int> build() => const {};

  void reload(String id) => state = {...state, id: (state[id] ?? 0) + 1};
}

final noteReloadProvider =
    NotifierProvider<NoteReloadNotifier, Map<String, int>>(
      NoteReloadNotifier.new,
    );
