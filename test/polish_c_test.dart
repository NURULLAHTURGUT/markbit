import 'dart:io';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/shortcuts.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/features/command_palette/command_palette.dart';
import 'package:markbit/features/dialogs/note_picker.dart';
import 'package:markbit/features/editor/note_cover_header.dart';
import 'package:markbit/features/editor/note_editor.dart';
import 'package:markbit/features/editor/note_tabs.dart';
import 'package:shared_preferences/shared_preferences.dart';

Note _note(
  String id, {
  String title = 'Title',
  String body = 'Body',
  bool pinned = false,
  bool starred = false,
}) => Note(
  id: id,
  title: title,
  body: body,
  notebookId: 'general',
  pinned: pinned,
  starred: starred,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Future<(ProviderContainer, Directory)> _makeContainer(
  WidgetTester tester,
  List<Note> notes,
) async {
  SharedPreferences.setMockInitialValues({});
  final (prefs, dir, repo) = (await tester.runAsync(() async {
    final p = await SharedPreferences.getInstance();
    final d = await Directory.systemTemp.createTemp('markbit_polish_c_');
    final r = await FileLibraryRepository.open(root: d);
    return (p, d, r);
  }))!;
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryRepositoryProvider.overrideWithValue(repo),
      initialLibraryProvider.overrideWithValue(
        LibrarySnapshot(
          notes: notes,
          notebooks: const [
            Notebook(id: 'general', name: 'General', isInbox: true),
          ],
          tags: const [],
          templates: const [],
          isFresh: false,
        ),
      ),
    ],
  );
  return (container, dir);
}

Widget _app(ProviderContainer container, Widget child) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.build(
          Palettes.dark,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(body: child),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // -------------------------------------------------------------------------
  // Item 33: Insert note link picker copy vs AI source picker copy
  // -------------------------------------------------------------------------
  testWidgets(
    'Item 33: NotePicker keeps AI copy by default and hides it for note links',
    (tester) async {
      final (c, dir) = await _makeContainer(tester, [
        _note('a', title: 'Alpha'),
        _note('b', title: 'Beta'),
      ]);
      addTearDown(() {
        c.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        _app(
          c,
          Builder(
            builder: (ctx) => Column(
              children: [
                TextButton(
                  onPressed: () => pickNotes(ctx, exclude: 'a'),
                  child: const Text('Open AI picker'),
                ),
                TextButton(
                  onPressed: () => pickNotes(
                    ctx,
                    exclude: 'a',
                    title: 'Link to note',
                    showSubtitle: false,
                    confirmLabel: 'Insert',
                    icon: LucideIcons.link,
                  ),
                  child: const Text('Open link picker'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default AI caller keeps its title, privacy subtitle, and Apply button.
      await tester.tap(find.text('Open AI picker'));
      await tester.pumpAndSettle();
      expect(find.text('Choose source notes'), findsOneWidget);
      expect(
        tester.widget<AppDialog>(find.byType(AppDialog)).subtitle,
        'Up to 8 notes. Only selected sources are sent.',
      );
      expect(find.text('Apply'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Link caller shows Link to note + Insert, and no AI privacy line.
      await tester.tap(find.text('Open link picker'));
      await tester.pumpAndSettle();
      expect(find.text('Link to note'), findsOneWidget);
      expect(find.text('Insert'), findsOneWidget);
      expect(tester.widget<AppDialog>(find.byType(AppDialog)).subtitle, isNull);
      expect(find.text('Choose source notes'), findsNothing);
    },
  );

  // -------------------------------------------------------------------------
  // Item 35: Wrapping title + keyboard navigation between title and body
  // -------------------------------------------------------------------------
  testWidgets(
    'Item 35a: long title wraps across lines and Enter submits without newline',
    (tester) async {
      tester.view.physicalSize = const Size(420, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final longTitle =
          'A very long note title that should wrap onto multiple lines inside the header';
      final ctrl = TextEditingController(text: longTitle);
      final focus = FocusNode();
      addTearDown(() {
        ctrl.dispose();
        focus.dispose();
      });
      var submitted = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(
            Palettes.dark,
          ).copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
            body: NoteCoverHeader(
              note: _note('n1', title: longTitle),
              controller: ctrl,
              focusNode: focus,
              onChanged: () {},
              onSubmitted: () => submitted++,
              onCoverChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.maxLines, greaterThan(1));
      // Multi-line wrapped height is taller than a single 36px line.
      expect(tester.getSize(find.byType(TextField)).height, greaterThan(44));

      focus.requestFocus();
      ctrl.selection = TextSelection.collapsed(offset: longTitle.length);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(submitted, 1);
      expect(ctrl.text.contains('\n'), isFalse);
    },
  );

  testWidgets(
    'Item 35b: Down from title moves to body start; Up from Source body line 1 moves to title end',
    (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (c, dir) = await _makeContainer(tester, [
        _note('n1', title: 'My Title', body: 'First line\nSecond line'),
      ]);
      addTearDown(() {
        c.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      c.read(openNoteProvider.notifier).open('n1');
      c.read(noteUiProvider('n1').notifier).mode(ViewMode.edit);

      await tester.pumpWidget(_app(c, const NoteEditor(noteId: 'n1')));
      await tester.pumpAndSettle();

      final titleFinder = find.descendant(
        of: find.byType(NoteCoverHeader),
        matching: find.byType(TextField),
      );
      final titleField = tester.widget<TextField>(titleFinder);
      final bodyFinder = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.controller?.text == 'First line\nSecond line',
      );
      final bodyField = tester.widget<TextField>(bodyFinder);

      // Focus title at end and press Down arrow -> body focused at offset 0.
      titleField.focusNode!.requestFocus();
      titleField.controller!.selection = TextSelection.collapsed(
        offset: titleField.controller!.text.length,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(bodyField.focusNode!.hasFocus, isTrue);
      expect(bodyField.controller!.selection.extentOffset, 0);

      // Put caret on line 2 of body and press Up -> stays in body.
      final line2Offset = 'First line\n'.length + 2;
      bodyField.controller!.selection = TextSelection.collapsed(
        offset: line2Offset,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(bodyField.focusNode!.hasFocus, isTrue);

      // Put caret on line 1 of body and press Up -> moves to title end.
      bodyField.controller!.selection = const TextSelection.collapsed(
        offset: 3,
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();

      expect(titleField.focusNode!.hasFocus, isTrue);
      expect(
        titleField.controller!.selection.extentOffset,
        titleField.controller!.text.length,
      );
    },
  );

  // -------------------------------------------------------------------------
  // Item 36: Accessibility (hidden cover buttons & save status liveRegion)
  // -------------------------------------------------------------------------
  testWidgets(
    'Item 36a: hidden cover actions are excluded from focus until hovered or focused',
    (tester) async {
      final ctrl = TextEditingController(text: 'Hello');
      final focus = FocusNode();
      addTearDown(() {
        ctrl.dispose();
        focus.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(
            Palettes.dark,
          ).copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: focus,
              builder: (_, _) => NoteCoverHeader(
                note: _note('n1', title: 'Hello'),
                controller: ctrl,
                focusNode: focus,
                onChanged: () {},
                onSubmitted: () {},
                onCoverChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Not hovered and title not focused -> Add cover button is excluded from focus.
      final excludeFinder = find.ancestor(
        of: find.text('Add cover'),
        matching: find.byType(ExcludeFocus),
      );
      expect(excludeFinder, findsOneWidget);
      expect(tester.widget<ExcludeFocus>(excludeFinder).excluding, isTrue);

      // Focusing the title reveals the actions and makes them focusable.
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(tester.widget<ExcludeFocus>(excludeFinder).excluding, isFalse);
    },
  );

  testWidgets(
    'Item 36b: save status is not a liveRegion when Saved, only on failure',
    (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (c, dir) = await _makeContainer(tester, [
        _note('n1', title: 'Saved note'),
      ]);
      addTearDown(() {
        c.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      c.read(openNoteProvider.notifier).open('n1');

      await tester.pumpWidget(_app(c, const NoteEditor(noteId: 'n1')));
      await tester.pumpAndSettle();

      expect(find.text('Saved'), findsOneWidget);
      final savedLive = find.ancestor(
        of: find.text('Saved'),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      );
      expect(savedLive, findsNothing);

      // Trigger a save failure for this note and verify liveRegion becomes true.
      final persistence = c.read(persistenceProvider);
      await persistence.write(
        'note:n1',
        () => Future<void>.error(Exception('disk full')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not saved'), findsOneWidget);
      final failedLive = find.ancestor(
        of: find.text('Not saved'),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      );
      expect(failedLive, findsOneWidget);
    },
  );

  // -------------------------------------------------------------------------
  // Item 37: Vertical mouse wheel scrolls overflowing NoteTabs horizontally
  // -------------------------------------------------------------------------
  testWidgets(
    'Item 37: vertical mouse wheel scrolls overflowing NoteTabs horizontally',
    (tester) async {
      tester.view.physicalSize = const Size(480, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final notes = [
        for (var i = 0; i < 12; i++) _note('t$i', title: 'Tab $i'),
      ];
      final (c, dir) = await _makeContainer(tester, notes);
      addTearDown(() {
        c.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      for (final n in notes) {
        c.read(openNoteProvider.notifier).open(n.id);
      }
      // Switch back to the first tab so scroll offset starts at 0.
      c.read(openNoteProvider.notifier).open('t0');

      await tester.pumpWidget(_app(c, const NoteTabs(reserveCaption: false)));
      await tester.pumpAndSettle();

      final scroller = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(NoteTabs),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final controller = scroller.controller!;
      expect(controller.position.maxScrollExtent, greaterThan(0));
      expect(controller.offset, 0);

      final center = tester.getCenter(find.byType(SingleChildScrollView));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(pointer.hover(center));
      tester.binding.handlePointerEvent(pointer.scroll(const Offset(0, 120)));
      await tester.pumpAndSettle();

      expect(controller.offset, greaterThan(0));
    },
  );

  // -------------------------------------------------------------------------
  // Item 38: Ctrl+K vs Ctrl+P split & distinct pin/unpin and star/unstar icons
  // -------------------------------------------------------------------------
  test('Item 38a: default shortcuts have no collisions', () {
    final defaults = {
      for (final action in AppShortcut.values) action: action.defaultCombo,
    };
    for (final action in AppShortcut.values) {
      expect(
        shortcutConflicts(action, action.defaultCombo, defaults),
        isEmpty,
        reason: '${action.name} collides with another default shortcut',
      );
      expect(
        FixedShortcut.conflict(action.defaultCombo),
        isNull,
        reason: '${action.name} collides with a fixed shortcut',
      );
    }
    expect(
      AppShortcut.commandPalette.defaultCombo,
      isNot(AppShortcut.quickOpen.defaultCombo),
    );
  });

  testWidgets(
    'Item 38a & 38b: palette modes split commands/notes and pin/star use distinct off icons',
    (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (c, dir) = await _makeContainer(tester, [
        _note('n1', title: 'Alpha Note', pinned: false, starred: false),
        _note('n2', title: 'Beta Note', pinned: true, starred: true),
      ]);
      addTearDown(() {
        c.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      c.read(openNoteProvider.notifier).open('n1');

      await tester.pumpWidget(
        _app(
          c,
          Builder(
            builder: (ctx) => Column(
              children: [
                TextButton(
                  onPressed: () => showCommandPalette(
                    ctx,
                    mode: CommandPaletteMode.commands,
                  ),
                  child: const Text('Open commands'),
                ),
                TextButton(
                  onPressed: () =>
                      showCommandPalette(ctx, mode: CommandPaletteMode.notes),
                  child: const Text('Open notes'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Quick open (notes mode): shows Notes section, not Commands.
      await tester.tap(find.text('Open notes'));
      await tester.pumpAndSettle();
      Finder group(String name) => find.byKey(ValueKey('palette-group-$name'));
      expect(group('Notes'), findsOneWidget);
      expect(group('Commands'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Command palette (commands mode) on unpinned/unstarred note n1.
      await tester.tap(find.text('Open commands'));
      await tester.pumpAndSettle();
      expect(group('Commands'), findsOneWidget);
      expect(group('Notes'), findsNothing);
      expect(find.byIcon(LucideIcons.pin), findsOneWidget);
      expect(find.byIcon(LucideIcons.pinOff), findsNothing);
      expect(find.byIcon(LucideIcons.starOff), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // Switch to pinned & starred note n2 -> shows pinOff and starOff icons.
      c.read(openNoteProvider.notifier).open('n2');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open commands'));
      await tester.pumpAndSettle();
      expect(find.byIcon(LucideIcons.pinOff), findsOneWidget);
      expect(find.byIcon(LucideIcons.starOff), findsOneWidget);
    },
  );
}
