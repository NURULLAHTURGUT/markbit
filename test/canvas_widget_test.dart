import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show kMiddleMouseButton, kSecondaryMouseButton;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/features/canvas/canvas_controller.dart';
import 'package:markbit/features/canvas/canvas_editor.dart';
import 'package:markbit/features/canvas/canvas_home.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repository implements LibraryRepository {
  final notes = <String, Note>{};

  @override
  String get location => 'memory';

  @override
  Future<LibrarySnapshot> load() async => _snapshot;

  @override
  Future<void> saveNote(Note note) async => notes[note.id] = note;

  @override
  Future<void> deleteNote(String id) async => notes.remove(id);

  @override
  Future<void> saveMeta({
    required List<Notebook> notebooks,
    required List<Tag> tags,
    required List<NoteTemplate> templates,
  }) async {}
}

const _snapshot = LibrarySnapshot(
  notes: [],
  notebooks: [Notebook(id: 'inbox', name: 'Inbox', isInbox: true)],
  tags: [],
  templates: [],
  isFresh: false,
);

Finder get _surface => find.byKey(const ValueKey('canvas-surface'));

void main() {
  testWidgets('panning repositions handles and reuses the canvas toolbar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1130, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = canvasNewNode(CanvasKind.rectangle, const Offset(240, 200));
    final c = CanvasController(
      CanvasDocument(
        nodes: [node],
        viewport: const CanvasViewport(offset: Offset(1, 0)),
      ),
    );
    addTearDown(c.dispose);
    c.select(ids: {node.id});
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.light),
        home: Scaffold(
          body: CanvasEditor(controller: c, title: 'Editor'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tool = find.byKey(const ValueKey('canvas-tool-select'));
    final handle = find.byKey(const ValueKey('canvas-anchor-right'));
    final toolbarButton = tester.widget(tool);
    final surface = tester.widget<CustomPaint>(_surface);
    final before = tester.getCenter(handle);

    c.view(const CanvasViewport(offset: Offset(31, 20)));
    await tester.pumpAndSettle();
    expect(tester.getCenter(handle), before + const Offset(30, 20));
    expect(tester.widget(tool), same(toolbarButton));
    expect(tester.widget(_surface), same(surface));
  });

  testWidgets('a lost mouse release does not lock panning', (tester) async {
    tester.view.physicalSize = const Size(1130, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = CanvasController(CanvasDocument());
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.light),
        home: Scaffold(
          body: CanvasEditor(controller: c, title: 'Editor'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final start = tester.getCenter(_surface);
    Future<TestGesture> pan(int pointer) async {
      final before = c.document.viewport.offset;
      final g = await tester.startGesture(
        start,
        pointer: pointer,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await g.moveBy(const Offset(30, 20));
      await tester.pump();
      expect(c.document.viewport.offset, before + const Offset(30, 20));
      return g;
    }

    // The release of the first drag never arrives (it happened outside the
    // window); the next press still pans.
    final lost = await pan(1);
    final next = await pan(2);
    await next.up();
    // A plain mouse move after a lost release also ends that drag.
    final lostAgain = await pan(3);
    tester.binding.handlePointerEvent(
      PointerHoverEvent(
        kind: PointerDeviceKind.mouse,
        device: 1, // The test mouse.
        position: start + const Offset(4, 4),
      ),
    );
    await tester.pump();
    final settled = c.document.viewport.offset;
    await lostAgain.moveBy(const Offset(10, 10));
    await tester.pump();
    expect(c.document.viewport.offset, settled);
    final last = await pan(5);
    await last.up();
    await lost.up();
    await lostAgain.up();
    expect(tester.takeException(), isNull);
  });

  testWidgets('hand and select hand over to each other; a second click on a '
      'tool puts it down', (tester) async {
    tester.view.physicalSize = const Size(1130, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final node = canvasNewNode(CanvasKind.rectangle, const Offset(240, 200));
    final c = CanvasController(
      CanvasDocument(
        nodes: [node],
        viewport: const CanvasViewport(offset: Offset(1, 0)),
      ),
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.light),
        home: Scaffold(
          body: CanvasEditor(controller: c, title: 'Editor'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final origin = tester.getTopLeft(_surface);
    Offset at(Offset world) => origin + c.document.viewport.offset + world;
    // Clicks closer than this in time and space would make a double click.
    Future<void> pause() => tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    Future<void> drag(Offset from) async {
      await tester.dragFrom(
        from,
        const Offset(80, 60),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
    }

    // A drag with the hand pans, even when it starts on a shape.
    await tester.tap(find.byKey(const ValueKey('canvas-tool-hand')));
    await tester.pump();
    var view = c.document.viewport.offset;
    await drag(at(node.rect.center));
    expect(c.document.viewport.offset, view + const Offset(80, 60));
    expect(c.document.nodes.single.rect, node.rect);
    expect(c.selection, isEmpty);

    // A click with the hand picks up the shape it lands on.
    await pause();
    await tester.tapAt(at(node.rect.center), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(c.selection, {node.id});

    // A click on empty canvas lets go of Select: the next drag pans, even
    // one that starts right away on the same spot.
    await pause();
    final empty = at(const Offset(600, 420));
    await tester.tapAt(empty, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(c.selection, isEmpty);
    view = c.document.viewport.offset;
    await drag(empty);
    expect(c.document.viewport.offset, view + const Offset(80, 60));
    expect(c.selection, isEmpty);

    // A second click on the active tool returns to Select, so a drag on
    // empty canvas neither pans nor draws.
    await pause();
    await tester.tap(find.byKey(const ValueKey('canvas-tool-hand')));
    await tester.pump();
    await pause();
    await tester.tap(find.byKey(const ValueKey('canvas-family-shape')));
    await tester.pump();
    await pause();
    await tester.tap(find.byKey(const ValueKey('canvas-family-shape')));
    await tester.pump();
    view = c.document.viewport.offset;
    await drag(at(const Offset(500, 380)));
    expect(c.document.viewport.offset, view);
    expect(c.document.nodes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final palette in [Palettes.light, Palettes.dark]) {
    testWidgets(
      'canvas creates, connects, quick-adds and undoes in ${palette.isDark ? 'dark' : 'light'} mode',
      (tester) async {
        tester.view.physicalSize = const Size(1130, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final c = CanvasController(CanvasDocument());
        addTearDown(c.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(palette),
            home: Scaffold(
              body: CanvasEditor(controller: c, title: 'Editor'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final origin = tester.getTopLeft(_surface);
        Future<void> rectangle(Offset at) async {
          await tester.tap(find.byKey(const ValueKey('canvas-tool-rectangle')));
          await tester.pumpAndSettle();
          // Picking a tool opens its variant tray; Escape closes the tray
          // and keeps the tool.
          expect(find.byKey(const ValueKey('canvas-flyout')), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('canvas-flyout')), findsNothing);
          await tester.dragFrom(origin + at, const Offset(132, 83));
          await tester.pumpAndSettle();
        }

        await rectangle(const Offset(190, 175));
        await rectangle(const Offset(490, 175));
        expect(c.document.nodes, hasLength(2));
        expect(c.document.nodes.first.kind, CanvasKind.rectangle);
        final first = c.document.nodes.first, second = c.document.nodes.last;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: origin + first.rect.center);
        await mouse.moveTo(origin + first.rect.center);
        await tester.pumpAndSettle();
        final from = tester.getCenter(
          find.byKey(const ValueKey('canvas-anchor-right')),
        );
        await mouse.down(from);
        await mouse.moveTo(
          origin + second.rect.centerLeft + const Offset(3, 0),
        );
        await mouse.up();
        await tester.pumpAndSettle();
        expect(c.document.edges, hasLength(1));
        expect(c.document.edges.single.to.node, second.id);
        await mouse.moveTo(origin + first.rect.center);
        await tester.pumpAndSettle();
        await tester.tapAt(
          tester.getCenter(
            find.byKey(const ValueKey('canvas-quick-add-bottom')),
          ),
        );
        await tester.pumpAndSettle();
        expect(c.document.nodes, hasLength(3));
        expect(c.document.edges, hasLength(2));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Undo').first);
        await tester.pumpAndSettle();
        expect(c.document.nodes, hasLength(2));
        await tester.tap(find.byTooltip('Redo').first);
        await tester.pumpAndSettle();
        expect(c.document.nodes, hasLength(3));
        final created = c.document.nodes.last;
        await tester.tapAt(origin + created.rect.center);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pumpAndSettle();
        expect(c.document.nodes, hasLength(2));
        expect(c.document.edges, hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'sidebar opens Canvas home and a template stays readable in its tab',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 940);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final repo = _Repository();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
          libraryRepositoryProvider.overrideWithValue(repo),
          initialLibraryProvider.overrideWithValue(_snapshot),
        ],
      );
      addTearDown(container.dispose);
      final library = container.read(libraryProvider.notifier);
      library.createNote(
        title: 'Existing canvas',
        kind: NoteKind.canvas,
        body: CanvasDocument().encode(),
      );
      final ordinary = library.createNote(
        title: 'Ordinary note',
        body: 'Some text',
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MarkbitApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daily note'), findsNothing);
      await tester.tap(find.text('Canvas').first);
      await tester.pumpAndSettle();
      expect(find.byType(CanvasHome), findsOneWidget);
      expect(find.text('Existing canvas'), findsOneWidget);
      expect(find.text('Ordinary note'), findsNothing);
      await tester.tap(find.text('Pipeline'));
      await tester.pumpAndSettle();
      final id = container.read(openNoteIdProvider)!;
      expect(find.byType(CanvasEditor), findsOneWidget);
      expect(
        container.read(noteProvider(id))!.canvas!.nodes.length,
        greaterThan(4),
      );
      expect(find.textContaining('"version"'), findsNothing);
      expect(find.textContaining('Canvas · '), findsWidgets);
      final count = repo.notes[id]!.canvas!.nodes.length;
      final origin = tester.getTopLeft(_surface);
      await tester.tap(find.byKey(const ValueKey('canvas-tool-rectangle')));
      await tester.dragFrom(
        origin + const Offset(145, 470),
        const Offset(112, 80),
      );
      await tester.pump(const Duration(milliseconds: 320));
      expect(repo.notes[id]!.canvas!.nodes, hasLength(count + 1));
      container.read(openNoteProvider.notifier).open(ordinary.id);
      await tester.pumpAndSettle();
      container.read(openNoteProvider.notifier).open(id);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Undo').first);
      await tester.pump(const Duration(milliseconds: 320));
      expect(repo.notes[id]!.canvas!.nodes, hasLength(count));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'canvases stay out of note views and the Canvas page searches, renames and trashes them',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 940);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(
            await SharedPreferences.getInstance(),
          ),
          libraryRepositoryProvider.overrideWithValue(_Repository()),
          initialLibraryProvider.overrideWithValue(_snapshot),
        ],
      );
      addTearDown(container.dispose);
      final library = container.read(libraryProvider.notifier);
      final roadmap = library.createNote(
        title: 'Roadmap board',
        kind: NoteKind.canvas,
        body: CanvasDocument().encode(),
      );
      library.createNote(
        title: 'Database sketch',
        kind: NoteKind.canvas,
        body: CanvasDocument().encode(),
      );
      final note = library.createNote(title: 'Plain note', body: 'Text');
      library.toggleStar(roadmap.id);

      // Note views and their counts leave canvases out.
      final nav = container.read(navFilterProvider.notifier);
      nav.select(const NavFilter.all());
      expect(container.read(visibleNotesProvider).map((n) => n.id), [note.id]);
      expect(container.read(sidebarCountsProvider).all, 1);
      nav.select(const NavFilter.starred());
      expect(container.read(visibleNotesProvider), isEmpty);
      nav.select(const NavFilter.notebook('inbox'));
      expect(container.read(visibleNotesProvider).map((n) => n.id), [note.id]);
      nav.select(const NavFilter.canvas());
      expect(container.read(visibleNotesProvider), hasLength(2));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MarkbitApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Canvas').first);
      await tester.pumpAndSettle();
      expect(find.byType(CanvasHome), findsOneWidget);

      // Search narrows the list and hides the templates.
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('canvas-home-search')),
          matching: find.byType(TextField),
        ),
        'roadmap',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Roadmap board'), findsOneWidget);
      expect(find.text('Database sketch'), findsNothing);
      expect(find.text('Start from a template'), findsNothing);

      // Right-click → Rename.
      final card = find.byKey(ValueKey('canvas-card-${roadmap.id}'));
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await mouse.addPointer(location: tester.getCenter(card));
      await mouse.down(tester.getCenter(card));
      await mouse.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Product roadmap');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        container.read(noteProvider(roadmap.id))!.title,
        'Product roadmap',
      );

      // Right-click → Move to trash.
      await mouse.down(tester.getCenter(card));
      await mouse.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to trash'));
      await tester.pumpAndSettle();
      expect(container.read(noteProvider(roadmap.id))!.trashed, isTrue);
      expect(card, findsNothing);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
