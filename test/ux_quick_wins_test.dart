import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/shortcuts.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/util/friendly_error.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/features/canvas/canvas_controller.dart';
import 'package:markbit/features/canvas/canvas_editor.dart';
import 'package:markbit/features/canvas/canvas_export.dart';
import 'package:markbit/features/canvas/canvas_find.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/editor/find_replace_bar.dart';
import 'package:markbit/features/editor/syntax_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repository implements LibraryRepository {
  @override
  String get location => 'memory';
  @override
  Future<void> saveNote(Note note) async {}
  @override
  Future<void> deleteNote(String id) async {}
  @override
  Future<void> saveMeta({
    required List<Notebook> notebooks,
    required List<Tag> tags,
    required List<NoteTemplate> templates,
  }) async {}
  @override
  Future<LibrarySnapshot> load() async => throw UnimplementedError();
}

Note _note(String id) => Note(
  id: id,
  title: id,
  body: 'Body of $id',
  notebookId: 'inbox',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Future<ProviderContainer> _container(List<String> ids) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryRepositoryProvider.overrideWithValue(_Repository()),
      initialLibraryProvider.overrideWithValue(
        LibrarySnapshot(
          notes: [for (final id in ids) _note(id)],
          notebooks: [
            const Notebook(id: 'inbox', name: 'Inbox', isInbox: true),
          ],
          tags: [],
          templates: [],
          isFresh: false,
        ),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('no two default shortcuts share a key', () {
    final seen = <KeyCombo, AppShortcut>{};
    for (final action in AppShortcut.values) {
      final other = seen[action.defaultCombo];
      expect(other, isNull, reason: '$action and $other');
      seen[action.defaultCombo] = action;
    }
    // Ctrl+K stays the command palette; links moved off it.
    expect(
      AppShortcut.insertLink.defaultCombo,
      isNot(AppShortcut.commandPalette.defaultCombo),
    );
  });

  group('tabs', () {
    test('close others, close to the right and reopen closed tabs', () async {
      final c = await _container(['a', 'b', 'c', 'd']);
      final tabs = c.read(openNoteProvider.notifier);
      for (final id in ['a', 'b', 'c', 'd']) {
        tabs.open(id);
      }
      tabs.closeTabsToRight('b');
      expect(c.read(openNoteProvider).tabs, ['a', 'b']);
      expect(c.read(openNoteProvider).current, 'b');

      tabs.closeOtherTabs('a');
      expect(c.read(openNoteProvider).tabs, ['a']);
      expect(c.read(openNoteProvider).current, 'a');

      // Newest closed first.
      expect(tabs.reopenClosedTab(), isTrue);
      expect(c.read(openNoteProvider).current, 'b');
      expect(tabs.reopenClosedTab(), isTrue);
      expect(c.read(openNoteProvider).current, 'd');

      tabs.closeTab('d');
      expect(tabs.reopenClosedTab(), isTrue);
      expect(c.read(openNoteProvider).current, 'd');
    });

    test('a trashed note is not reopened', () async {
      final c = await _container(['a', 'b']);
      final tabs = c.read(openNoteProvider.notifier)
        ..open('a')
        ..open('b')
        ..closeTab('b');
      c.read(libraryProvider.notifier).trash('b');
      expect(tabs.reopenClosedTab(), isFalse);
    });
  });

  group('find in note', () {
    test('whole words skip matches inside longer words', () {
      const text = 'cat category Cat bobcat çat';
      expect(findTextMatches(text, 'cat'), hasLength(4));
      expect(
        findTextMatches(text, 'cat', wholeWord: true).map((r) => r.start),
        [0, 13],
      );
      expect(
        findTextMatches(text, 'cat', wholeWord: true, caseSensitive: true),
        hasLength(1),
      );
      // A Turkish letter is part of the word.
      expect(findTextMatches('çat', 'at', wholeWord: true), isEmpty);
    });

    test('regular expressions match, and invalid ones find nothing', () {
      expect(findTextMatches('id 12 and 345', r'\d+', regex: true).length, 2);
      expect(findTextMatches('a+b', 'a+b').length, 1);
      expect(findTextMatches('aab', 'a+b', regex: true).length, 1);
      expect(findTextMatches('text', '(', regex: true), isEmpty);
      // Empty matches are never reported.
      expect(findTextMatches('abc', 'x*', regex: true), isEmpty);
    });
  });

  group('canvas', () {
    test('find walks nodes and labels in reading order', () {
      final low = canvasNewNode(
        CanvasKind.card,
        const Offset(0, 400),
        title: 'Payment service',
      );
      final high = canvasNewNode(
        CanvasKind.card,
        const Offset(300, 0),
        title: 'Auth',
      ).copyWith(description: 'Calls the payment API');
      final other = canvasNewNode(
        CanvasKind.card,
        const Offset(600, 0),
        title: 'Users',
      );
      final doc = CanvasDocument(nodes: [low, high, other]);
      final hits = findOnCanvas(doc, 'PAYMENT');
      expect(hits.map((h) => h.id), [high.id, low.id]);
      expect(findOnCanvas(doc, '  '), isEmpty);
    });

    test('png export checks its size at each scale', () {
      final huge = CanvasDocument(
        nodes: [
          canvasNewNode(CanvasKind.rectangle, Offset.zero),
          canvasNewNode(CanvasKind.rectangle, const Offset(12000, 3000)),
        ],
      );
      expect(canvasPngFits(huge), isFalse);
      expect(canvasPngFits(huge, scale: 1), isTrue);
      expect(
        canvasPngFits(
          CanvasDocument(
            nodes: [canvasNewNode(CanvasKind.rectangle, Offset.zero)],
          ),
        ),
        isTrue,
      );
    });

    testWidgets('Ctrl+F finds and selects a node on the board', (tester) async {
      tester.view.physicalSize = const Size(1130, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final target = canvasNewNode(
        CanvasKind.card,
        const Offset(2400, 1800),
        title: 'Billing',
      );
      final c = CanvasController(
        CanvasDocument(
          nodes: [
            canvasNewNode(CanvasKind.card, Offset.zero, title: 'Home'),
            target,
          ],
        ),
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(Palettes.light),
          home: Scaffold(
            body: CanvasEditor(controller: c, title: 'Board'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Focus the board, then search.
      final surface = find.byKey(const ValueKey('canvas-surface'));
      await tester.tapAt(
        tester.getTopLeft(surface) + const Offset(500, 500),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('canvas-find-field')),
        matching: find.byType(TextField),
      );
      expect(field, findsOneWidget);
      await tester.enterText(field, 'bill');
      await tester.pumpAndSettle();
      expect(c.selection, {target.id});
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('canvas-find-count')))
            .data,
        '1/1',
      );
      // The match is brought into view.
      final view = c.document.viewport;
      final center = view.toScreen(target.rect.center);
      expect(center.dx, inInclusiveRange(0, 1130));
      expect(center.dy, inInclusiveRange(0, 760));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('canvas-find-field')), findsNothing);
    });
  });

  testWidgets('errors read as sentences, not Dart types', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      friendlyError(context, const SocketException('Failed host lookup')),
      'Could not reach the server. Check your connection and try again.',
    );
    expect(
      friendlyError(context, TimeoutException('x')),
      'This took too long. Try again.',
    );
    expect(
      friendlyError(context, const FileSystemException('denied', r'C:\a.md')),
      r'Could not read or write C:\a.md.',
    );
    expect(friendlyError(context, Exception('Plain words')), 'Plain words');
    expect(friendlyError(context, StateError('Nope')), 'Nope');
  });

  testWidgets('find bar: selection prefill, Shift+Enter and Esc', (
    tester,
  ) async {
    final text = SyntaxController(
      text: 'one two one three one',
      palette: Palettes.light,
    )..selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    addTearDown(text.dispose);
    final ranges = <TextRange>[];
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.light),
        home: Scaffold(
          body: FindReplaceBar(
            controller: text,
            replace: false,
            readOnly: false,
            onNavigate: ranges.add,
            onChanged: () {},
            onClose: () => closed = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('one'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.text('3/3'), findsOneWidget);
    expect(ranges.last.start, 18);
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(closed, isTrue);
  });
}
