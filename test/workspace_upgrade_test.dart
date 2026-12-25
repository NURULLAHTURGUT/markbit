// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/application/heading_bookmarks.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/domain/note_crypto.dart';
import 'package:markbit/domain/note_tasks.dart';
import 'package:markbit/domain/markdown_utils.dart';
import 'package:markbit/features/dialogs/note_preview.dart';
import 'package:markbit/domain/search_query.dart';
import 'package:markbit/features/canvas/canvas_controller.dart';
import 'package:markbit/features/canvas/canvas_editor.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/canvas/canvas_note.dart';
import 'package:markbit/features/canvas/canvas_painters.dart';
import 'package:markbit/features/canvas/canvas_templates.dart';
import 'package:markbit/features/command_palette/command_palette.dart';
import 'package:markbit/features/dialogs/task_dashboard.dart';
import 'package:markbit/features/dialogs/searchable_picker.dart';
import 'package:markbit/features/graph/graph_view.dart';
import 'package:markbit/features/notelist/search_filters.dart';
import 'package:markbit/features/notelist/notes_overview.dart';

import 'support/feature_library.dart';

Note _note(
  String id,
  String body, {
  String title = 'Plan',
  NoteKind kind = NoteKind.markdown,
}) => Note(
  id: id,
  title: title,
  body: body,
  kind: kind,
  notebookId: 'inbox',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);
const _lock = NoteLock(
  salt: [],
  iterations: 1,
  nonce: [],
  cipherText: [],
  mac: [],
);
Finder _key(String value) => find.byKey(ValueKey(value));

Future<ProviderContainer> _mount(
  WidgetTester t,
  List<Note> notes,
  Widget page, {
  Size size = const Size(1240, 810),
  String? current,
  bool dark = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = await featureLibrary(notes);
  addTearDown(c.dispose);
  c.read(navFilterProvider.notifier).select(const NavFilter.all());
  if (current != null) c.read(openNoteProvider.notifier).open(current);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.build(
          dark ? Palettes.dark : Palettes.light,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(body: page),
      ),
    ),
  );
  await t.pumpAndSettle();
  return c;
}

Future<(ProviderContainer, CanvasController)> _canvas(
  WidgetTester t,
  CanvasDocument doc, {
  List<Note> notes = const [],
  Size size = const Size(1200, 800),
}) async {
  final c = await _mount(
    t,
    [_note('board', doc.encode(), kind: NoteKind.canvas), ...notes],
    const CanvasNote(noteId: 'board'),
    current: 'board',
    size: size,
    dark: true,
  );
  return (c, t.widget<CanvasEditor>(find.byType(CanvasEditor)).controller);
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'graph to canvas respects filters and cancellation and keeps undirected links',
    (t) async {
      final c = await _mount(
        t,
        [
          _note('a', '[[id:b|Second]]\n[[id:c|Third]]', title: 'First'),
          _note('b', '[[id:a|First]]', title: 'Second'),
          _note('c', 'Study', title: 'Third'),
          _note('none', 'unconnected', title: 'Loose'),
        ],
        const SizedBox.shrink(),
        current: 'a',
      );
      showGraphView(t.element(find.byType(Scaffold)), focusId: 'a');
      await t.pumpAndSettle();
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: t.getCenter(_key('graph-to-canvas')));
      await t.pumpAndSettle();
      expect(
        DefaultTextStyle.of(
          t.element(find.text('New canvas')),
        ).style.decoration,
        isNot(TextDecoration.underline),
      );
      await mouse.removePointer();
      await _tap(t, _key('graph-to-canvas'));
      await _tap(t, find.text('Cancel'));
      expect(c.read(libraryProvider).notes.length, 4);
      await _tap(t, _key('graph-to-canvas'));
      await t.enterText(find.byType(TextField).last, 'Reading map');
      await _tap(t, find.text('Create'));
      final note = c.read(libraryProvider).notes[c.read(openNoteIdProvider)]!;
      expect(note.title, 'Reading map');
      expect(note.body, isNot(contains('Study')));
      final doc = note.canvas!;
      expect(doc.linkedNoteIds, {'a', 'b', 'c'});
      expect(doc.edges, hasLength(2));
      for (final edge in doc.edges) {
        expect(edge.end, CanvasMarker.none);
        expect(doc.byId.containsKey(edge.to.node), isTrue);
      }
      for (final n in doc.nodes) {
        expect(
          doc.nodes.where((other) => other.rect.overlaps(n.rect)),
          hasLength(1),
        );
      }
    },
  );
  testWidgets(
    'board inline capture adds successive notes in the chosen lane and cancels an empty draft',
    (t) async {
      final c = await _mount(t, [
        _note('n', 'Text'),
      ], NotesOverview(onNavigation: () {}));
      await _tap(t, find.byTooltip('Board view'));
      await _tap(t, _key('board-add-active'));
      final input = _key('board-input-active');
      for (final title in ['Collect references', 'Finish brief']) {
        await t.enterText(input, title);
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(t.widget<TextField>(input).controller!.text, isEmpty);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(input, findsNothing);
      expect(
        c
            .read(libraryProvider)
            .notes
            .values
            .where((n) => n.status == NoteStatus.active)
            .map((n) => n.title),
        unorderedEquals(['Collect references', 'Finish brief']),
      );
      expect(c.read(notesOverviewProvider), isTrue);
      await _tap(
        t,
        find.descendant(
          of: _key('lane-active'),
          matching: find.byTooltip('Collapse'),
        ),
      );
      expect(
        c.read(sharedPrefsProvider).getStringList('notes_board_collapsed'),
        ['active'],
      );
    },
  );

  testWidgets(
    'follow a wiki link in a preview without opening intermediate tabs',
    (t) async {
      final c = await _mount(t, [
        _note('a', '[[id:b|Target]]'),
        _note('b', 'Inside linked note', title: 'Target'),
      ], const SizedBox.shrink());
      showNotePreview(
        t.element(find.byType(Scaffold)),
        'a',
        onOpen: () => fail('opened source'),
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('Target', findRichText: true).first);
      expect(find.text('Inside linked note', findRichText: true), findsWidgets);
      expect(c.read(openNoteIdProvider), isNull);
      await _tap(t, find.text('Open note'));
      expect(c.read(openNoteIdProvider), 'b');
      expect(c.read(openNoteProvider).tabs, ['b']);
    },
  );
  test('card excerpts display link labels and hide private task metadata', () {
    const text =
        '[[id:n-45|Brief]] and [docs](markbit://note/xyz) <!-- task:abc prio:high -->';
    expect(makeSnippet(text), 'Brief and docs');
    expect(snippetAround(text, {'brief'}), 'Brief and docs');
    expect(makeSnippet('[[Plain title]]'), 'Plain title');
  });

  testWidgets(
    'fitted canvases adapt to the outline and window, manual zoom survives',
    (t) async {
      final (_, ctrl) = await _canvas(
        t,
        CanvasTemplate.pipeline.build((s) => s),
      );
      final first = ctrl.document.viewport;
      ctrl.select(
        ids: {ctrl.document.nodes.firstWhere((n) => n.parent != null).id},
      );
      await t.pumpAndSettle();
      await _tap(t, _key('canvas-outline-toggle'));
      expect(
        ctrl.document.viewport.toScreen(ctrl.document.bounds.topLeft).dx,
        greaterThan(300),
      );
      expect(
        ctrl.document.viewport.toScreen(ctrl.document.bounds.bottomRight).dx,
        lessThan(1200),
      );
      await _tap(t, _key('canvas-outline-toggle'));
      expect(ctrl.document.viewport.offset, first.offset);
      t.view.physicalSize = const Size(740, 690);
      await t.pumpAndSettle();
      expect(
        ctrl.document.viewport.toScreen(ctrl.document.bounds.bottomRight).dx,
        lessThan(740),
      );
      expect(ctrl.documentForStorage.viewport.offset, Offset.zero);
      await _tap(t, find.byTooltip('Zoom in'));
      final manual = ctrl.document.viewport;
      t.view.physicalSize = const Size(960, 710);
      await t.pumpAndSettle();
      expect(ctrl.document.viewport.offset, manual.offset);
      expect(ctrl.documentForStorage.viewport.zoom, manual.zoom);
    },
  );

  testWidgets(
    'Alt+Enter previews the linked section while retaining the canvas selection',
    (t) async {
      final source = _note(
        'source',
        '# Other\nPrivate draft\n# Design\nVisible content',
      );
      final section = noteHeadings(source).values.last;
      final doc = CanvasDocument(
        nodes: [
          CanvasNode(
            id: 'card',
            kind: CanvasKind.noteCard,
            noteId: 'source',
            heading: section.key,
            rect: const Rect.fromLTWH(0, 0, 220, 130),
          ),
        ],
      );
      final (c, ctrl) = await _canvas(t, doc, notes: [source]);
      ctrl.select(ids: {'card'});
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      expect(find.text('Visible content', findRichText: true), findsWidgets);
      expect(
        find.textContaining('Private draft', findRichText: true),
        findsNothing,
      );
      await _tap(t, _key('preview-whole-note'));
      expect(
        find.textContaining('Private draft', findRichText: true),
        findsWidgets,
      );
      await _tap(t, _key('preview-whole-note'));
      expect(
        find.textContaining('Private draft', findRichText: true),
        findsNothing,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(ctrl.selection, {'card'});
      expect(c.read(openNoteIdProvider), 'board');
      await _tap(t, find.byTooltip('Preview'));
      await _tap(t, find.byTooltip('Open side by side'));
      expect(c.read(openNoteProvider).secondaryId, 'source');
      expect(
        c.read(libraryProvider.notifier).pendingCursor['source']?.start,
        section.start,
      );
    },
  );

  testWidgets(
    'canvas card preview shows the note when a section has no visible body',
    (t) async {
      final source = _note(
        'source',
        '# Plan\nTake in the morning\n# nasılsın\n<!-- task: 123 -->\n\u200b',
        title: 'İlaç hatırlatma app',
      );
      final doc = CanvasDocument(
        nodes: [
          CanvasNode(
            id: 'card',
            kind: CanvasKind.noteCard,
            noteId: source.id,
            heading: noteHeadings(source).values.last.key,
            rect: const Rect.fromLTWH(0, 0, 220, 130),
          ),
        ],
      );
      final (_, ctrl) = await _canvas(t, doc, notes: [source]);
      ctrl.select(ids: {'card'});
      await t.pumpAndSettle();
      await _tap(t, find.byTooltip('Preview'));
      expect(
        find.textContaining('Take in the morning', findRichText: true),
        findsWidgets,
      );
      expect(_key('preview-whole-note'), findsNothing);
      expect(find.text('This note is empty.'), findsNothing);
    },
  );

  testWidgets('empty note preview has an explicit empty state', (t) async {
    await _mount(t, [_note('a', '')], const SizedBox.shrink());
    showNotePreview(t.element(find.byType(Scaffold)), 'a', onOpen: () {});
    await t.pumpAndSettle();
    expect(find.text('This note is empty.'), findsOneWidget);
  });

  testWidgets('locked note preview never renders a body or section', (t) async {
    await _mount(t, [
      _note('a', 'Secret draft').copyWith(lock: _lock),
    ], const SizedBox.shrink());
    showNotePreview(
      t.element(find.byType(Scaffold)),
      'a',
      onOpen: () => fail('not opened'),
    );
    await t.pumpAndSettle();
    expect(find.text('Locked note'), findsOneWidget);
    expect(
      find.textContaining('Secret draft', findRichText: true),
      findsNothing,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
  });
  testWidgets(
    'adding notes to a canvas is one undo step and reuses existing cards',
    (t) async {
      final (c, ctrl) = await _canvas(
        t,
        CanvasDocument(),
        notes: [
          _note('s', 'Secret content', title: 'Study'),
          _note('d', 'Personal', title: 'Design'),
          _note('t', 'Old', title: 'Trash').copyWith(trashed: true),
        ],
      );
      Future<void> send() async {
        final result = addNotesToCanvas(t.element(find.byType(CanvasEditor)), [
          's',
          'd',
          't',
          'd',
        ]);
        await t.pumpAndSettle();
        await _tap(t, find.text('Plan').last);
        expect(await result, isTrue);
        await t.pumpAndSettle();
      }

      await send();
      await send();
      final lib = c.read(libraryProvider);
      final board = lib.notes['board']!;
      expect(board.canvas!.nodes, hasLength(2));
      expect(board.canvas!.linkedNoteIds, {'s', 'd'});
      expect(board.body, isNot(contains('Secret content')));
      expect(lib.canvasReferencesTo(lib.notes['s']!).single.id, 'board');
      expect(ctrl.selection, hasLength(2));
      final graph = NoteGraph.build(lib, focusId: 's', includeCanvases: true);
      expect(graph.nodes.map((n) => n.id), unorderedEquals(['s', 'board']));
      expect(graph.edges, hasLength(1));
      expect(NoteGraph.build(lib).edges, isEmpty);
      ctrl.undo();
      await t.pumpAndSettle();
      expect(ctrl.document.nodes, isEmpty);
    },
  );

  testWidgets('notes can create a canvas before the editor mounts', (t) async {
    final c = await _mount(
      t,
      [_note('a', 'Draft')],
      const SizedBox.shrink(),
      current: 'a',
    );
    final result = addNotesToCanvas(t.element(find.byType(Scaffold)), ['a']);
    await t.pumpAndSettle();
    await _tap(t, find.text('New canvas'));
    await t.enterText(find.byType(TextField).last, 'Launch');
    await _tap(t, find.text('Create'));
    expect(await result, isTrue);
    final id = c.read(openNoteIdProvider)!;
    final board = c.read(libraryProvider).notes[id]!;
    expect(board.title, 'Launch');
    expect(board.canvas!.linkedNoteIds, {'a'});
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.build(Palettes.dark),
          home: Scaffold(body: CanvasNote(noteId: id)),
        ),
      ),
    );
    await t.pumpAndSettle();
    final ctrl = t.widget<CanvasEditor>(find.byType(CanvasEditor)).controller;
    expect(ctrl.selection.single, board.canvas!.nodes.single.id);
    expect(ctrl.canUndo, isTrue);
  });

  testWidgets('graph filters canvases and finds notes on compact windows', (
    t,
  ) async {
    final doc = CanvasDocument(
      nodes: [
        CanvasNode(
          kind: CanvasKind.noteCard,
          noteId: 'n',
          rect: const Rect.fromLTWH(0, 0, 210, 100),
        ),
      ],
    );
    final c = await _mount(
      t,
      [
        _note('board', doc.encode(), kind: NoteKind.canvas),
        _note('n', 'Body', title: 'İstanbul'),
      ],
      const SizedBox.shrink(),
      current: 'n',
      size: const Size(400, 720),
    );
    showGraphView(t.element(find.byType(Scaffold)));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Canvas'));
    await _tap(t, find.text('Canvas'));
    // Without the canvas nothing links to the note, so nothing is drawn.
    expect(find.byTooltip('Zoom in'), findsNothing);
    await _tap(t, find.text('Show unlinked notes'));
    await _tap(t, find.byTooltip('Zoom in'));
    await _tap(t, find.byTooltip('Zoom to fit'));
    await t.enterText(find.byType(TextField).last, 'plan');
    await t.pumpAndSettle();
    expect(find.text('0'), findsOneWidget);
    await t.ensureVisible(find.text('Canvas'));
    await _tap(t, find.text('Canvas'));
    expect(find.text('1 / 1'), findsOneWidget);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(c.read(openNoteIdProvider), 'board');
  });

  testWidgets('picker supports Turkish folding, arrow navigation and Enter', (
    t,
  ) async {
    await _mount(t, [], const SizedBox.shrink());
    final choice = showSearchablePicker<String>(
      t.element(find.byType(Scaffold)),
      title: 'Pick',
      options: const [
        PickerOption('a', 'Görüşme 1'),
        PickerOption('b', 'Görüşme 2'),
        PickerOption('c', 'Other'),
      ],
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'gorusme');
    await t.pumpAndSettle();
    expect(find.text('Other'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('Pick'), findsNothing);
    expect(await choice, 'b');
  });

  testWidgets(
    'overview filters and remembered board work on a compact window',
    (t) async {
      final c = await _mount(
        t,
        [
          _note('n', '- [ ] Draft', title: 'Team review'),
          _note('s', 'Team review', title: 'Plan'),
        ],
        NotesOverview(onNavigation: () {}),
        size: const Size(375, 700),
      );
      await _tap(t, find.byTooltip('Board view'));
      final input = find.byType(TextField).first;
      await t.enterText(input, 'Team review');
      await t.pumpAndSettle(const Duration(milliseconds: 350));
      expect(find.byType(SearchFilters), findsOneWidget);
      await _tap(t, find.byTooltip('Filter'));
      await _tap(t, find.text('title:'));
      await t.pump(const Duration(milliseconds: 450));
      await t.pumpAndSettle();
      expect(c.read(searchTextProvider), 'title:"Team review"');
      expect(_key('n'), findsOneWidget);
      expect(_key('s'), findsNothing);
      await _tap(t, find.byTooltip('Filter'));
      await _tap(t, find.text('has:open'));
      await t.pump(const Duration(milliseconds: 450));
      expect(c.read(searchTextProvider), 'title:"Team review" has:open');
      await _tap(t, find.byTooltip('Filter'));
      await _tap(t, find.text('has:open'));
      await t.pump(const Duration(milliseconds: 450));
      expect(c.read(searchTextProvider), 'title:"Team review"');
    },
  );
  test(
    'field search folds Turkish, separates title and content and jumps past prose',
    () {
      final note = _note(
        'a',
        'Yayın planı ve görüşme\n## Yayın planı\n- [ ] Görüşme\n- [x] Belge\n```md\n# Hidden\n- [ ] Secret\n```',
        title: 'İş listesi',
      );
      bool matches(String query, [Note? n]) =>
          SearchQuery.parse(
            query,
          ).match(n ?? note, tagNames: const [], notebookName: null) >=
          0;
      expect(
        matches(
          'title:"is listesi" heading:"yayin plani" task:gorusme has:open has:done',
        ),
        isTrue,
      );
      expect(matches('title:gorusme'), isFalse);
      expect(matches('body:liste'), isFalse);
      expect(matches('content:gorusme -has:done'), isFalse);
      expect(matches('content:gorusme'), isTrue);
      expect(matches('heading:hidden OR task:secret'), isFalse);
      expect(matches('task:gorusme', note.copyWith(lock: _lock)), isFalse);
      expect(
        matches('heading:yayin', note.copyWith(kind: NoteKind.code)),
        isFalse,
      );
      expect(SearchQuery.parse('title:is').revealRange(note), isNull);
      expect(
        SearchQuery.parse('heading:yayin').revealRange(note)?.$1,
        note.body.lastIndexOf('Yayın'),
      );
      expect(
        SearchQuery.parse('task:gorusme').revealRange(note)?.$1,
        note.body.lastIndexOf('Görüşme'),
      );
    },
  );

  test(
    'duplicate heading bookmarks follow edits, hide when trashed and store no heading text',
    () async {
      final note = _note(
        'a',
        '# Decisions\none\n# Decisions\ntwo\n## Details\nthree\n# End',
      );
      final c = await featureLibrary([note]);
      addTearDown(c.dispose);
      final second = noteHeadings(note).values.elementAt(1);
      expect(sectionBody(second), 'two\n## Details\nthree');
      expect(noteHeadings(note.copyWith(lock: _lock)), isEmpty);
      c.read(headingBookmarksProvider.notifier).toggle(second.key);
      expect(
        c.read(headingBookmarksProvider).single,
        isNot(contains('Decisions')),
      );
      c.invalidate(headingBookmarksProvider);
      final library = c.read(libraryProvider.notifier);
      final updated = 'Intro\n${note.body}';
      library.updateContent('a', body: updated);
      expect(
        c.read(savedHeadingsProvider).single.start,
        updated.lastIndexOf('# Decisions'),
      );
      library.trash('a');
      expect(c.read(savedHeadingsProvider), isEmpty);
      library.restore('a');
      expect(c.read(savedHeadingsProvider).single.key, second.key);
      c.read(headingBookmarksProvider.notifier).toggle(second.key);
      expect(c.read(savedHeadingsProvider), isEmpty);
    },
  );

  test(
    'task capture preserves line endings and daily slots, respects fences and a date without a time',
    () {
      final note = Note(
        id: 'd',
        title: 'Day',
        body: '# Tasks\r\n- [ ] \r\n## Journal',
        dailyDate: '2026-11-07',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final body = addChecklistTask(
        note,
        'Call\nAlex',
        id: 'first',
        due: DateTime(2026, 11, 7),
        priority: TaskPriority.high,
      )!;
      expect(body, startsWith('# Tasks\r\n- [ ] Call Alex'));
      expect(body, endsWith('\r\n## Journal'));
      final task = noteTasks(note.copyWith(body: body)).single;
      expect(task.id, 'first');
      expect(task.priority, TaskPriority.high);
      expect(taskOverdue(task, DateTime(2026, 11, 7, 23, 59)), isFalse);
      expect(taskOverdue(task, DateTime(2026, 11, 8)), isTrue);
      for (final n in [
        note.copyWith(body: '```md\nopen fence'),
        note.copyWith(lock: _lock),
        note.copyWith(trashed: true),
        note.copyWith(kind: NoteKind.code),
      ]) {
        expect(addChecklistTask(n, 'Call', id: 'a'), isNull);
      }
    },
  );

  testWidgets(
    'compact blank canvas offers templates and inserts one undoable scene',
    (t) async {
      final (_, ctrl) = await _canvas(
        t,
        CanvasDocument(),
        size: const Size(375, 690),
      );
      await _tap(t, find.text('Templates'));
      await _tap(t, find.text('Brainstorm').last);
      expect(ctrl.document.nodes, hasLength(5));
      expect(ctrl.document.edges, hasLength(4));
      ctrl.undo();
      await t.pumpAndSettle();
      expect(ctrl.document.nodes, isEmpty);
      expect(find.text('Templates'), findsOneWidget);
    },
  );

  testWidgets(
    'focus mode navigates sections with arrows and restores the editing viewport',
    (t) async {
      final (_, ctrl) = await _canvas(
        t,
        CanvasTemplate.roadmap.build((s) => s),
      );
      final original = ctrl.document.viewport;
      await _tap(t, _key('canvas-focus'));
      expect(_key('canvas-outline-toggle'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);
      Rect? spotlight() =>
          (t.widget<CustomPaint>(_key('canvas-surface')).painter!
                  as CanvasScenePainter)
              .presentedSection;
      final first = ctrl.document.viewport;
      final section = spotlight();
      expect(section, isNotNull);
      await _tap(t, find.byTooltip('Next'));
      expect(find.text('2 / 3'), findsOneWidget);
      expect(ctrl.document.viewport.offset, isNot(first.offset));
      expect(spotlight(), isNot(equals(section)));
      await _tap(t, find.byTooltip('Zoom to fit'));
      expect(spotlight(), isNull);
      expect(find.text('All'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(_key('canvas-outline-toggle'), findsOneWidget);
      expect(ctrl.document.viewport.offset, original.offset);
      expect(ctrl.document.viewport.zoom, original.zoom);
    },
  );

  testWidgets(
    'convert a sticky into a live note without breaking edges or losing the note on undo',
    (t) async {
      final (c, ctrl) = await _canvas(
        t,
        CanvasTemplate.brainstorm.build((s) => s),
      );
      final sticky = ctrl.document.nodes.firstWhere(
        (n) => n.kind == CanvasKind.sticky,
      );
      ctrl.select(ids: {sticky.id});
      await t.pumpAndSettle();
      await _tap(t, find.byTooltip('Convert to note'));
      await _tap(t, find.text('Save'));
      final card = ctrl.document.byId[sticky.id]!;
      expect(card.kind, CanvasKind.noteCard);
      expect(
        ctrl.document.edges.where((e) => e.to.node == card.id),
        hasLength(1),
      );
      final created = c.read(libraryProvider).notes[card.noteId]!;
      expect(created.body, sticky.title);
      expect(created.notebookId, 'inbox');
      ctrl.undo();
      await t.pumpAndSettle();
      expect(ctrl.document.byId[sticky.id]!.kind, CanvasKind.sticky);
      expect(c.read(libraryProvider).notes, contains(created.id));
    },
  );

  testWidgets(
    'linked cards resolve just the requested section, follow edits and jump to it',
    (t) async {
      final note = _note(
        'source',
        '# Overview\nOther text\n## Details\nLive content\n# Next\nOther',
      );
      final doc = CanvasDocument(
        nodes: [
          CanvasNode(
            id: 'n',
            kind: CanvasKind.noteCard,
            noteId: 'source',
            rect: const Rect.fromLTWH(0, 0, 260, 130),
          ),
        ],
      );
      final (c, ctrl) = await _canvas(t, doc, notes: [note]);
      CanvasNode rendered() =>
          (t.widget<CustomPaint>(_key('canvas-surface')).painter!
                  as CanvasScenePainter)
              .document()
              .nodes
              .single;
      ctrl.select(ids: {'n'});
      await t.pumpAndSettle();
      await _tap(t, find.byTooltip('Show section'));
      await _tap(t, find.text('Details · 3'));
      expect(rendered().title, 'Details');
      expect(rendered().description, 'Live content');
      final saved = ctrl.document.encode();
      expect(saved, isNot(contains('Live content')));
      expect(
        CanvasDocument.decode(saved).nodes.single.heading,
        noteHeadings(note).values.elementAt(1).key,
      );
      const body = 'Intro\n## Details\nUpdated content';
      c.read(libraryProvider.notifier).updateContent('source', body: body);
      await t.pumpAndSettle();
      expect(rendered().description, 'Updated content');
      await _tap(t, find.byTooltip('Open note'));
      expect(c.read(openNoteIdProvider), 'source');
      expect(
        c.read(libraryProvider.notifier).pendingCursor['source']?.start,
        body.indexOf('##'),
      );
    },
  );

  testWidgets(
    'board drag changes the lane, supports undo and persists layout',
    (t) async {
      final c = await _mount(
        t,
        [_note('n', '- [ ] Review')],
        NotesOverview(onNavigation: () {}),
        size: const Size(1450, 800),
      );
      await _tap(t, find.byTooltip('Board view'));
      expect(
        c.read(sharedPrefsProvider).getString('notes_overview_layout'),
        'board',
      );
      final start = t.getCenter(_key('n'));
      final gesture = await t.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(40, 0));
      await t.pump();
      await gesture.moveTo(t.getCenter(_key('lane-active')));
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
      expect(c.read(libraryProvider).notes['n']!.status, NoteStatus.active);
      await _tap(t, find.text('Undo'));
      expect(c.read(libraryProvider).notes['n']!.status, NoteStatus.none);
      await _tap(t, find.byTooltip('New note · On Hold'));
      expect(
        c.read(libraryProvider).notes[c.read(openNoteIdProvider)]!.status,
        NoteStatus.onHold,
      );
    },
  );

  testWidgets(
    'task dashboard captures a priority and due date into the current note',
    (t) async {
      final c = await _mount(
        t,
        [_note('n', 'Existing paragraph')],
        AppPageHost(onNavigation: () {}, child: const TaskDashboard()),
        current: 'n',
      );
      await _tap(t, _key('task-new'));
      await t.enterText(_key('capture-task-title'), 'Review draft');
      await _tap(t, find.text('Tomorrow').last);
      await _tap(t, find.widgetWithText(ChoiceChip, 'High'));
      await _tap(t, find.text('Add'));
      final note = c.read(libraryProvider).notes['n']!;
      final task = noteTasks(note).single;
      expect(note.body, startsWith('Existing paragraph\n- [ ] Review draft'));
      expect(task.priority, TaskPriority.high);
      final now = DateTime.now();
      expect(task.due, DateTime(now.year, now.month, now.day + 1));
      await _tap(t, find.text('Review draft'));
      expect(
        c.read(libraryProvider.notifier).pendingCursor['n']?.start,
        note.body.indexOf('Review draft'),
      );
    },
  );

  testWidgets(
    'bookmark results open the heading in the right note by keyboard',
    (t) async {
      final note = _note('a', 'Intro\n# Başlık\nDetails');
      final c = await _mount(
        t,
        [note],
        const SizedBox.shrink(),
        size: const Size(395, 660),
      );
      c
          .read(headingBookmarksProvider.notifier)
          .toggle(noteHeadings(note).keys.single);
      showCommandPalette(
        t.element(find.byType(Scaffold)),
        mode: CommandPaletteMode.bookmarks,
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).last, 'baslik');
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(c.read(openNoteIdProvider), 'a');
      expect(c.read(libraryProvider.notifier).pendingCursor['a']?.start, 6);
    },
  );
}
