import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide RichText;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/blocks/rich_text_controller.dart';
import 'package:markbit/features/editor/preview/markdown_render.dart';
import 'package:markbit/features/editor/syntax_controller.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<BlockEditorHandle> _pumpEditor(
  WidgetTester tester,
  SyntaxController controller, {
  Iterable<CompletionNote> Function()? notes,
  VoidCallback? onExitTop,
}) async {
  tester.view.physicalSize = const Size(900, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final handle = BlockEditorHandle();
  addTearDown(handle.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.build(
          Palettes.dark,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(
          body: BlockEditor(
            controller: controller,
            handle: handle,
            scrollController: AutoScrollController(),
            renderer: MarkdownRenderer(
              resolveNoteId: (_) => null,
              onOpenNote: (_) {},
              onCreateNote: (_) {},
              onRun: (_, _) {},
            ),
            readOnly: false,
            fontSize: 15,
            onChanged: () {},
            completionNotes: notes,
            onExitTop: onExitTop,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return handle;
}

RichTextController _field(WidgetTester tester, String text) =>
    tester
            .widget<TextField>(
              find.byWidgetPredicate(
                (w) => w is TextField && w.controller?.text == text,
              ),
            )
            .controller!
        as RichTextController;

void main() {
  testWidgets('Find marks the current match apart from the others', (
    tester,
  ) async {
    final body = SyntaxController(
      text: 'foo bar foo\n\nfoo',
      palette: Palettes.dark,
    );
    final handle = await _pumpEditor(tester, body);
    final matches = handle.find('foo');
    expect(matches, hasLength(3));

    handle.navigateFind(matches[1]);
    await tester.pumpAndSettle();
    expect(
      _field(tester, 'foo bar foo').searchMatch,
      const TextRange(start: 8, end: 11),
    );
    expect(_field(tester, 'foo').searchMatch, isNull);

    handle.navigateFind(matches[2]);
    await tester.pumpAndSettle();
    expect(_field(tester, 'foo bar foo').searchMatch, isNull);
    expect(
      _field(tester, 'foo').searchMatch,
      const TextRange(start: 0, end: 3),
    );

    handle.clearSearch();
    await tester.pumpAndSettle();
    expect(_field(tester, 'foo').searchMatch, isNull);
  });

  testWidgets('a caret jump lands after the visible text before it', (
    tester,
  ) async {
    const source = 'Intro\n\n- Summary: **bold** end';
    final body = SyntaxController(text: source, palette: Palettes.dark);
    final handle = await _pumpEditor(tester, body);
    handle.jumpTo(TextRange.collapsed(source.indexOf('end')));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final field = _field(tester, 'Summary: bold end');
    expect(field.selection, const TextSelection.collapsed(offset: 14));
  });

  testWidgets('wiki completion tells notes with the same title apart', (
    tester,
  ) async {
    final body = SyntaxController(text: 'See ', palette: Palettes.dark);
    await _pumpEditor(
      tester,
      body,
      notes: () => const [
        (id: 'a', title: 'Plan', place: 'Work'),
        (id: 'b', title: 'Plan', place: 'Home'),
        (id: 'c', title: 'Ideas', place: 'Work'),
      ],
    );
    final field = find.byType(TextField).first;
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'See [[Pl');
    await tester.pumpAndSettle();
    expect(find.text('Plan · Work'), findsOneWidget);
    expect(find.text('Plan · Home'), findsOneWidget);

    await tester.tap(find.text('Plan · Home'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, 'See [[id:b|Plan]]');
  });

  testWidgets('block type and indent apply to every selected block', (
    tester,
  ) async {
    final body = SyntaxController(
      text: 'One\n\nTwo\n\nThree',
      palette: Palettes.dark,
    );
    final handle = await _pumpEditor(tester, body);
    await tester.tap(find.widgetWithText(TextField, 'One'));
    await tester.pumpAndSettle();
    Future<void> selectAll() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await selectAll();
    handle.convert(BlockType.bulleted);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, '- One\n- Two\n- Three');

    expect(handle.canIndentList, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, '  - One\n  - Two\n  - Three');

    handle.undo();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, '- One\n- Two\n- Three');
  });

  testWidgets('Enter on an empty last callout line leaves the callout', (
    tester,
  ) async {
    final body = SyntaxController(
      text: '> [!note]\n> Text',
      palette: Palettes.dark,
    );
    final handle = await _pumpEditor(tester, body);
    handle.jumpTo(TextRange.collapsed(body.text.length));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final field = find.byType(TextField).first;
    final c = tester.widget<TextField>(field).controller!;
    expect(c.selection, TextSelection.collapsed(offset: c.text.length));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(c.text, endsWith('\n'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.text, isNot(endsWith('\n')));
    // The callout closes and a new empty paragraph takes the caret.
    final focused = tester
        .widgetList<TextField>(find.byType(TextField))
        .where((w) => w.focusNode?.hasFocus ?? false);
    expect(focused.single.controller!.text, '');
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, startsWith('> [!note]\n> Text\n\n'));
  });

  testWidgets('Enter on a selected source block opens its editor', (
    tester,
  ) async {
    final body = SyntaxController(
      text:
          r'Intro'
          '\n\n'
          r'Area $x^2$ here',
      palette: Palettes.dark,
    );
    await _pumpEditor(tester, body);
    await tester.tap(find.widgetWithText(TextField, 'Intro'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    expect(find.text(r'Area $x^2$ here'), findsOneWidget);
  });

  testWidgets('a web address pasted over words links them', (tester) async {
    final body = SyntaxController(text: 'hello world', palette: Palettes.dark);
    final handle = await _pumpEditor(tester, body);
    final field = find.byType(TextField).first;
    await tester.tap(field);
    await tester.pumpAndSettle();
    tester.widget<TextField>(field).controller!.selection = const TextSelection(
      baseOffset: 6,
      extentOffset: 11,
    );
    handle.paste('https://markbit.dev');
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, 'hello [world](https://markbit.dev)');
  });

  testWidgets('Ctrl+Shift+V pastes Markdown as plain characters', (
    tester,
  ) async {
    final body = SyntaxController(text: 'Start', palette: Palettes.dark);
    await _pumpEditor(tester, body);
    final field = find.byType(TextField).first;
    await tester.tap(field);
    await tester.pumpAndSettle();
    final c = tester.widget<TextField>(field).controller!;
    c.selection = const TextSelection.collapsed(offset: 5);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async =>
              call.method == 'Clipboard.getData' ? {'text': ' **b**'} : null,
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(c.text, 'Start **b**');
  });

  testWidgets('a spreadsheet range fills and grows the table', (tester) async {
    final body = SyntaxController(
      text: '| A | B |\n| --- | --- |\n| C | D |',
      palette: Palettes.dark,
    );
    final handle = await _pumpEditor(tester, body);
    await tester.tap(find.widgetWithText(TextField, 'D'));
    await tester.pumpAndSettle();
    handle.paste('1\t2\r\n3\t4\r\n');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      body.text,
      '| A   | B   |     |\n'
      '| --- | --- | --- |\n'
      '| C   | 1   | 2   |\n'
      '|     | 3   | 4   |',
    );
  });

  testWidgets('blocks move with Alt+arrows and duplicate with Ctrl+D', (
    tester,
  ) async {
    final body = SyntaxController(text: 'A\n\nB\n\nC', palette: Palettes.dark);
    await _pumpEditor(tester, body);
    Future<void> keys(
      List<LogicalKeyboardKey> modifiers,
      LogicalKeyboardKey key,
    ) async {
      for (final m in modifiers) {
        await tester.sendKeyDownEvent(m);
      }
      await tester.sendKeyEvent(key);
      for (final m in modifiers.reversed) {
        await tester.sendKeyUpEvent(m);
      }
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.tap(find.widgetWithText(TextField, 'A'));
    await tester.pumpAndSettle();
    await keys([LogicalKeyboardKey.altLeft], LogicalKeyboardKey.arrowDown);
    expect(body.text, 'B\n\nA\n\nC');
    final focused = tester
        .widgetList<TextField>(find.byType(TextField))
        .where((w) => w.focusNode?.hasFocus ?? false);
    expect(focused.single.controller!.text, 'A');

    // Escape selects the block; shortcuts then act on the selection.
    await keys([], LogicalKeyboardKey.escape);
    await keys([LogicalKeyboardKey.altLeft], LogicalKeyboardKey.arrowDown);
    expect(body.text, 'B\n\nC\n\nA');
    // App shortcuts use Cmd on macOS and Ctrl elsewhere.
    final mod = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await keys([mod], LogicalKeyboardKey.keyD);
    expect(body.text, 'B\n\nC\n\nA\n\nA');
  });

  testWidgets('Shift+arrows select text across blocks', (tester) async {
    final body = SyntaxController(
      text: 'One\n\nTwo\n\nThree',
      palette: Palettes.dark,
    );
    await _pumpEditor(tester, body);
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    Future<void> keys(
      List<LogicalKeyboardKey> modifiers,
      LogicalKeyboardKey key,
    ) async {
      for (final m in modifiers) {
        await tester.sendKeyDownEvent(m);
      }
      await tester.sendKeyEvent(key);
      for (final m in modifiers.reversed) {
        await tester.sendKeyUpEvent(m);
      }
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.tap(find.widgetWithText(TextField, 'One'));
    await tester.pumpAndSettle();
    _field(tester, 'One').selection = const TextSelection(
      baseOffset: 1,
      extentOffset: 3,
    );
    await tester.pump();
    await keys([LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.arrowRight);
    await keys([LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.arrowRight);
    // Both ends are drawn as selected; the middle of the note is untouched.
    expect(_field(tester, 'One').span, const TextRange(start: 1, end: 3));
    expect(_field(tester, 'Two').span, const TextRange(start: 0, end: 1));
    expect(_field(tester, 'Three').span, isNull);

    await keys([LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyC);
    expect(copied, 'ne\n\nT');

    // Typing replaces the selected words and joins the two blocks.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX, character: 'x');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, 'Oxwo\n\nThree');

    await keys([LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyZ);
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, 'One\n\nTwo\n\nThree');
  });

  testWidgets('dragging from one paragraph into another selects the words', (
    tester,
  ) async {
    final body = SyntaxController(
      text: 'Alpha beta\n\nGamma delta',
      palette: Palettes.dark,
    );
    await _pumpEditor(tester, body);
    final from = tester.getTopLeft(
      find.widgetWithText(TextField, 'Alpha beta'),
    );
    final to = tester.getTopLeft(find.widgetWithText(TextField, 'Gamma delta'));
    final gesture = await tester.startGesture(from + const Offset(30, 8));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(from + const Offset(60, 8));
    await tester.pump();
    await gesture.moveTo(to + const Offset(30, 8));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    final first = _field(tester, 'Alpha beta').span;
    final second = _field(tester, 'Gamma delta').span;
    expect(first, isNotNull);
    expect(first!.start, greaterThan(0));
    expect(first.end, 10);
    expect(second, isNotNull);
    expect(second!.start, 0);
    expect(second.end, greaterThan(0));
  });

  testWidgets('Up on the first line of the note leaves for the title', (
    tester,
  ) async {
    final body = SyntaxController(text: 'One\n\nTwo', palette: Palettes.dark);
    var exits = 0;
    await _pumpEditor(tester, body, onExitTop: () => exits++);
    await tester.tap(find.widgetWithText(TextField, 'Two'));
    await tester.pumpAndSettle();
    _field(tester, 'Two').selection = const TextSelection.collapsed(offset: 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // From the second block Up only reaches the first one.
    expect(exits, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(exits, 1);
  });

  group('table keyboard', () {
    String focused(WidgetTester tester) => tester
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((w) => w.focusNode?.hasFocus ?? false)
        .controller!
        .text;

    // Moving to another block focuses it after the next frame.
    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    testWidgets('arrows move between rows and leave the table', (tester) async {
      final body = SyntaxController(
        text: 'Before\n\n| A | B |\n| --- | --- |\n| C | D |\n\nAfter',
        palette: Palettes.dark,
      );
      await _pumpEditor(tester, body);
      await tester.tap(find.widgetWithText(TextField, 'B'));
      await tester.pumpAndSettle();
      expect(focused(tester), 'B');

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester), 'D');
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(tester), 'After');
      await tester.tap(find.widgetWithText(TextField, 'A'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(focused(tester), 'Before');
    });

    testWidgets('Escape and Shift+Tab leave the table', (tester) async {
      final body = SyntaxController(
        text: 'Before\n\n| A | B |\n| --- | --- |\n| C | D |',
        palette: Palettes.dark,
      );
      await _pumpEditor(tester, body);
      await tester.tap(find.widgetWithText(TextField, 'C'));
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.escape);
      expect(focused(tester), '');
      await tester.pump(const Duration(milliseconds: 300));
      expect(body.text, startsWith('Before\n\n| A'));

      await tester.tap(find.widgetWithText(TextField, 'A'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(focused(tester), 'Before');
    });

    testWidgets('wide tables scroll sideways', (tester) async {
      final header = List.generate(9, (i) => 'H$i').join(' | ');
      final rule = List.filled(9, '---').join(' | ');
      final body = SyntaxController(
        text: '| $header |\n| $rule |',
        palette: Palettes.dark,
      );
      await _pumpEditor(tester, body);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal &&
              w.key.toString().contains('live-table-scroll'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
