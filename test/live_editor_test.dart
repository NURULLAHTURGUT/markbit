import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/kit/pressable.dart';
import 'package:markbit/core/widgets/kit/toggles.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/note_images.dart';
import 'package:markbit/data/repository/settings_store.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/find_replace_bar.dart';
import 'package:markbit/features/editor/format_toolbar.dart';
import 'package:markbit/features/editor/image_size_dialog.dart';
import 'package:markbit/features/editor/preview/markdown_preview.dart';
import 'package:markbit/features/editor/preview/markdown_render.dart';
import 'package:markbit/features/editor/preview/note_image_view.dart';
import 'package:markbit/features/editor/syntax_controller.dart';
import 'package:markbit/features/editor/table_commands.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Editor {
  _Editor(String text)
    : body = SyntaxController(text: text, palette: Palettes.dark);

  final SyntaxController body;
  final handle = BlockEditorHandle();
  final scroll = AutoScrollController();
  final sourceFocus = FocusNode();
  int changes = 0;

  Future<void> mount(
    WidgetTester tester, {
    bool readOnly = false,
    bool findReplace = false,
    void Function([bool Function()? prepare])? onInsertImage,
    ValueChanged<String>? onOpenNote,
  }) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      body.dispose();
      handle.dispose();
      scroll.dispose();
      sourceFocus.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          Palettes.dark,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(
          body: Column(
            children: [
              if (findReplace)
                FindReplaceBar(
                  blocks: handle,
                  controller: body,
                  replace: true,
                  readOnly: readOnly,
                  onNavigate: (_) {},
                  onChanged: () => changes++,
                  onClose: handle.clearSearch,
                ),
              if (!readOnly)
                TextFieldTapRegion(
                  child: FormatToolbar(
                    controller: body,
                    focusNode: sourceFocus,
                    live: handle,
                    onChanged: (_) {},
                  ),
                ),
              Expanded(
                child: BlockEditor(
                  controller: body,
                  handle: handle,
                  scrollController: scroll,
                  renderer: MarkdownRenderer(
                    resolveNoteId: onOpenNote == null
                        ? (_) => null
                        : (id) => id,
                    onOpenNote: onOpenNote ?? (_) {},
                    onCreateNote: (_) {},
                    onRun: (_, _) {},
                  ),
                  completionNoteTitles: () => ['Project Plan', 'Meeting Notes'],
                  readOnly: readOnly,
                  fontSize: 15,
                  onChanged: () => changes++,
                  onInsertImage: onInsertImage,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String text) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.controller?.text == text,
  );

  Finder get focused => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.focusNode?.hasFocus == true,
  );

  Future<void> activate(WidgetTester tester, String text, {int? at}) async {
    await tester.tap(field(text));
    await tester.pump();
    if (at != null) active.selection = TextSelection.collapsed(offset: at);
  }

  TextEditingController get active => handle.target!.controller;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 160));
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await _settle(tester);
}

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(tester);
}

Future<void> _click(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).hitTestable().first);
  await _settle(tester);
}

void main() {
  testWidgets(
    'HTML is editable in its code card and headings use preview styles',
    (tester) async {
      final editor = _Editor(
        '<div>Text</div>\n\n#### Four\n\n##### Five\n\n###### Six',
      );
      await editor.mount(tester);
      expect(find.text('HTML'), findsOneWidget);
      final html = editor.field('<div>Text</div>');
      await tester.enterText(html, '<div>Edited\ntext</div>');
      await _settle(tester);
      expect(
        editor.body.text,
        startsWith('<div>Edited\ntext</div>\n\n#### Four'),
      );
      expect(find.byType(Dialog), findsNothing);
      for (final (title, size) in [
        ('Four', 16.5),
        ('Five', 15.0),
        ('Six', 14.0),
      ]) {
        final field = tester.widget<TextField>(editor.field(title));
        expect(field.style!.fontSize, size);
        if (title == 'Six') expect(field.style!.color, Palettes.dark.textMuted);
      }
      await tester.enterText(editor.field('Six'), 'Six edited');
      await _settle(tester);
      expect(editor.body.text, endsWith('###### Six edited'));
    },
  );

  testWidgets('empty blocks inserted with Enter survive reopening', (
    tester,
  ) async {
    final editor = _Editor('First\n\nSecond');
    await editor.mount(tester);
    await editor.activate(tester, 'First', at: 5);
    await _press(tester, LogicalKeyboardKey.enter);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(editor.body.text, 'First\n\n&nbsp;\n\n&nbsp;\n\nSecond');

    final reopened = _Editor(editor.body.text);
    await reopened.mount(tester);
    expect(reopened.field(''), findsNWidgets(2));
  });

  testWidgets(
    'Live image handles persist width, height, proportional scale and reset',
    (tester) async {
      final png = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawColor(Colors.blue, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(120, 80);
        picture.dispose();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return base64Encode(bytes!.buffer.asUint8List());
      });
      final editor = _Editor('![Photo](data:image/png;base64,$png)');
      await editor.mount(tester);
      final image = find.descendant(
        of: find.byType(NoteImageView),
        matching: find.byType(Image),
      );
      await tester.runAsync(() async {
        final widget = tester.widget<Image>(image);
        await precacheImage(widget.image, tester.element(image));
      });
      await _settle(tester);
      expect(tester.getSize(image), const Size(120, 80));
      await tester.tap(image);
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 310));

      Future<void> drag(String edge, Offset delta, Size expected) async {
        final handle = find.byKey(ValueKey('image-resize-$edge'));
        final gesture = await tester.startGesture(tester.getCenter(handle));
        await gesture.moveBy(delta);
        await tester.pump();
        expect(tester.getSize(image), expected);
        expect(
          find.text('${expected.width.round()} × ${expected.height.round()}'),
          findsOneWidget,
        );
        await gesture.up();
        await _settle(tester);
        expect(
          editor.body.text,
          contains(
            'width=${expected.width.round()}px;height=${expected.height.round()}px',
          ),
        );
        expect(tester.widget<Image>(image).fit, BoxFit.cover);
      }

      await drag('right', const Offset(40, 20), const Size(160, 80));
      await drag('bottom', const Offset(20, 20), const Size(160, 100));
      await drag('corner', const Offset(80, 50), const Size(240, 150));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await drag('right', const Offset(48, 0), const Size(288, 180));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      final resizedMarkdown = editor.body.text;
      await tester.tap(image);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(image);
      await _settle(tester);
      expect(editor.body.text, contains('width=auto'));
      expect(tester.getSize(image), const Size(120, 80));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(Palettes.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 144,
                child: MarkdownPreview(
                  body: resizedMarkdown,
                  resolveNoteId: (_) => null,
                  onOpenNote: (_) {},
                  onCreateNote: (_) {},
                  onRun: (_, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      final previewSize = tester.getSize(image);
      expect(previewSize.width, lessThanOrEqualTo(144));
      expect(previewSize.aspectRatio, closeTo(288 / 180, .001));
      expect(tester.widget<Image>(image).fit, BoxFit.cover);
    },
  );

  testWidgets('image dialog supports independent dimensions and ratio lock', (
    tester,
  ) async {
    ImageOptions? applied;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                applied = await showImageSizeDialog(
                  context,
                  initial: const ImageOptions(widthPixels: 200, height: 100),
                  layout: (
                    columnWidth: 400,
                    natural: const Size(200, 100),
                    displayed: const Size(200, 100),
                  ),
                  editing: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await _settle(tester);
    final width = find.byKey(const ValueKey('image-width'));
    final height = find.byKey(const ValueKey('image-height'));
    await tester.enterText(height, '150');
    expect(tester.widget<TextField>(width).controller!.text, '200');
    await tester.tap(find.byTooltip('Lock aspect ratio'));
    await tester.enterText(width, '320');
    expect(tester.widget<TextField>(height).controller!.text, '160');
    await tester.tap(find.text('Apply'));
    await _settle(tester);
    expect((applied!.widthPixels, applied!.height), (320, 160));
  });

  test(
    'image options store independent pixels and retain legacy percentage widths',
    () {
      const options = ImageOptions(
        widthPixels: 320,
        height: 180,
        align: 'center',
        caption: 'Caption',
      );
      expect(
        options.markdown('attachment:test', 'Photo'),
        '![Caption](attachment:test "width=320px;height=180px;align=center;caption=1")',
      );
      final restored = ImageOptions.parse(options.title, alt: 'Caption');
      expect(
        (
          restored.widthPixels,
          restored.height,
          restored.align,
          restored.caption,
        ),
        (320, 180, 'center', 'Caption'),
      );
      final legacy = ImageOptions.parse('width=50%;align=right');
      expect(
        (legacy.width, legacy.widthPixels, legacy.height, legacy.align),
        (50, null, null, 'right'),
      );
      expect(legacy.title, 'width=50%;align=right');
    },
  );

  testWidgets('editing a rich block never reveals its original Markdown', (
    tester,
  ) async {
    final editor = _Editor('# Title\r\n \r\nSecond **block**\r\n\r\nThird');
    await editor.mount(tester);
    await editor.activate(tester, 'Second block');
    expect(editor.active.text, 'Second block');
    expect(editor.handle.target!.controller.marks.single.type, MarkType.bold);
    await tester.enterText(editor.focused, 'New second block');
    expect(editor.changes, 0);
    await _settle(tester);
    expect(
      editor.body.text,
      '# Title\r\n \r\nNew second **block**\r\n\r\nThird',
    );
    expect(editor.changes, 1);
  });

  testWidgets(
    'vertical arrows move between visual lines and keep horizontal position',
    (tester) async {
      final editor = _Editor('First\n\nSecond\n\nThird');
      await editor.mount(tester);
      await editor.activate(tester, 'Second', at: 0);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(editor.active.text, 'First');
      expect(editor.active.selection.baseOffset, 0);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(editor.active.text, 'Second');
      expect(editor.active.selection.baseOffset, 0);
    },
  );

  testWidgets(
    'Enter splits a heading into a paragraph and Backspace joins it',
    (tester) async {
      final editor = _Editor('# Heading\n\nAfter');
      await editor.mount(tester);
      await editor.activate(tester, 'Heading', at: 7);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(editor.handle.target!.type, BlockType.paragraph);
      expect(editor.active.text, '');
      await tester.enterText(editor.focused, 'Next');
      editor.active.selection = const TextSelection.collapsed(offset: 0);
      await _press(tester, LogicalKeyboardKey.backspace);
      expect(editor.body.text, '# HeadingNext\n\nAfter');
      expect(editor.active.selection.baseOffset, 7);
    },
  );

  for (final (prefix, type) in [
    ('- ', BlockType.bulleted),
    ('1. ', BlockType.numbered),
    ('- [x] ', BlockType.todo),
  ]) {
    testWidgets(
      'Enter continues ${type.label}, Tab indents and Backspace outdents',
      (tester) async {
        final editor = _Editor('${prefix}Item');
        await editor.mount(tester);
        await editor.activate(tester, 'Item', at: 2);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(editor.handle.target!.type, type);
        expect(editor.active.text, 'em');
        if (type == BlockType.todo) {
          expect(editor.body.text, contains('- [ ] em'));
        }
        await _press(tester, LogicalKeyboardKey.tab);
        expect(
          editor.body.text.split('\n').last,
          startsWith(type == BlockType.numbered ? '   ' : '  '),
        );
        await _press(tester, LogicalKeyboardKey.backspace);
        expect(editor.body.text.split('\n').last, isNot(startsWith(' ')));
        await _press(tester, LogicalKeyboardKey.backspace);
        expect(editor.handle.target!.type, BlockType.paragraph);
      },
    );
  }

  testWidgets(
    'empty quote exits on Enter and Shift+Enter inserts a soft line break',
    (tester) async {
      final editor = _Editor('> ');
      await editor.mount(tester);
      await editor.activate(tester, '', at: 0);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(editor.handle.target!.type, BlockType.paragraph);
      await tester.enterText(editor.focused, 'line');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await _settle(tester);
      expect(editor.active.text, 'line\n');
      expect(editor.body.text, 'line<br>');
    },
  );

  testWidgets('task checkbox updates Markdown and keeps an editable label', (
    tester,
  ) async {
    final editor = _Editor('# Heading\n\n- [ ] Todo');
    await editor.mount(tester);
    await tester.tap(find.byType(AppCheckbox));
    await _settle(tester);
    expect(editor.body.text, endsWith('- [x] Todo'));
    expect(editor.field('Todo'), findsOneWidget);
  });

  testWidgets('table cells edit rich text and the toolbar changes their grid', (
    tester,
  ) async {
    final editor = _Editor(
      'Before\n\n| A | B |\n| :--- | ---: |\n| **C** | D |\n\nAfter',
    );
    await editor.mount(tester);
    await editor.activate(tester, 'C', at: 1);
    expect(editor.handle.target!.controller.marks.single.type, MarkType.bold);
    await tester.enterText(editor.focused, 'x|y');
    await _settle(tester);
    expect(editor.body.text, contains(r'\|'));
    await _click(tester, '+ Row');
    await _click(tester, '+ Column');
    MarkdownTable parse() =>
        MarkdownTable.at(editor.body.text, 'Before\n\n'.length)!;
    expect(parse().rows.length, 3);
    expect(parse().aligns, [
      TableAlign.left,
      TableAlign.none,
      TableAlign.right,
    ]);
    await _click(tester, '\u2212 Row');
    await _click(tester, '\u2212 Column');
    expect(parse().rows.length, 2);
    expect(parse().aligns, [TableAlign.left, TableAlign.right]);
    expect(editor.body.text, endsWith('\n\nAfter'));
  });

  testWidgets('undo coalesces typing and restores selection across blocks', (
    tester,
  ) async {
    final editor = _Editor('First\n\nSecond');
    await editor.mount(tester);
    await editor.activate(tester, 'First');
    await tester.enterText(editor.focused, 'First!');
    await tester.enterText(editor.focused, 'First!!');
    await editor.activate(tester, 'Second');
    await tester.enterText(editor.focused, 'Second!');
    await _ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(editor.body.text, 'First!!\n\nSecond');
    expect(editor.active.text, 'Second');
    await _ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(editor.body.text, 'First\n\nSecond');
    expect(editor.active.text, 'First');
    await _ctrl(tester, LogicalKeyboardKey.keyY);
    expect(editor.body.text, 'First!!\n\nSecond');
  });

  testWidgets(
    'the toolbar converts the active block and undo restores its type',
    (tester) async {
      final editor = _Editor('First\n\nSecond');
      await editor.mount(tester);
      await editor.activate(tester, 'First');
      await _click(tester, 'Text');
      await _click(tester, 'Heading 2');
      expect(editor.body.text, '## First\n\nSecond');
      await _click(tester, 'Heading 2');
      await _click(tester, 'To-do list');
      expect(editor.body.text, '- [ ] First\n\nSecond');
      editor.handle.undo();
      await _settle(tester);
      expect(editor.body.text, '## First\n\nSecond');
    },
  );

  testWidgets('read-only blocks render without taking focus', (tester) async {
    final editor = _Editor('# Heading\n\nReadonly');
    await editor.mount(tester, readOnly: true);
    await tester.tap(find.text('Readonly'));
    await tester.pump();
    expect(editor.focused, findsNothing);
    expect(editor.handle.target, isNull);
  });

  testWidgets('slash commands filter and insert at the caret', (tester) async {
    final editor = _Editor('');
    await editor.mount(tester);
    await tester.enterText(find.byType(TextField), '/heading');
    await tester.pumpAndSettle();
    expect(find.text('Heading 1'), findsOneWidget);
    expect(find.text('Bulleted list'), findsNothing);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(editor.body.text, '## ');
    expect(editor.active.text, '');
    expect(editor.handle.target!.type, BlockType.heading2);
  });

  testWidgets('empty blocks need two presses of Ctrl+A to select the note', (
    tester,
  ) async {
    final editor = _Editor('Before\n\n&nbsp;\n\nAfter');
    await editor.mount(tester);
    await editor.activate(tester, '');

    await _ctrl(tester, LogicalKeyboardKey.keyA);
    expect(editor.focused, findsOneWidget);
    await tester.enterText(editor.focused, 'Local edit');
    await _settle(tester);
    expect(editor.body.text, 'Before\n\nLocal edit\n\nAfter');

    await tester.enterText(editor.focused, '');
    await _ctrl(tester, LogicalKeyboardKey.keyA);
    await _ctrl(tester, LogicalKeyboardKey.keyA);
    await _press(tester, LogicalKeyboardKey.delete);
    expect(editor.field('Before'), findsNothing);
    expect(editor.field('After'), findsNothing);
  });

  testWidgets('table header row actions are unavailable and preserve labels', (
    tester,
  ) async {
    const original = '| Column A | Column B |\n| --- | --- |\n| x | y |';
    final editor = _Editor(original);
    await editor.mount(tester);
    await editor.activate(tester, 'Column A');
    await _settle(tester);
    expect(editor.handle.canTableAction(TableOp.deleteRow), isFalse);
    expect(editor.handle.canTableAction(TableOp.rowAbove), isFalse);
    expect(
      tester
          .widget<AppPressable>(
            find.widgetWithText(AppPressable, '\u2212 Row').first,
          )
          .onTap,
      isNull,
    );
    editor.handle.tableAction(TableOp.rowAbove);
    editor.handle.tableAction(TableOp.deleteRow);
    expect(editor.body.text, original);

    await editor.activate(tester, 'x');
    expect(editor.handle.canTableAction(TableOp.rowAbove), isTrue);
    expect(editor.handle.canTableAction(TableOp.deleteRow), isTrue);
    editor.handle.tableAction(TableOp.deleteRow);
    await _settle(tester);
    expect(MarkdownTable.at(editor.body.text, 0)!.rows, [
      ['Column A', 'Column B'],
    ]);
  });

  test('source table commands leave the header row unchanged', () {
    const text = '| A | B |\n| --- | --- |\n| x | y |';
    final controller = TextEditingController(text: text)
      ..selection = const TextSelection.collapsed(offset: 2);
    addTearDown(controller.dispose);
    expect(TableCommands.apply(controller, TableOp.rowAbove), isFalse);
    expect(TableCommands.apply(controller, TableOp.deleteRow), isFalse);
    expect(controller.text, text);
  });

  testWidgets(
    'Live code indents selections, outdents and continues whitespace',
    (tester) async {
      final editor = _Editor(
        '\x60\x60\x60dart\n  first\n  second\n\x60\x60\x60',
      );
      await editor.mount(tester);
      await editor.activate(tester, '  first\n  second');
      editor.active.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 16,
      );
      await _press(tester, LogicalKeyboardKey.tab);
      expect(editor.active.text, '    first\n    second');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _press(tester, LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(editor.active.text, '  first\n  second');
      editor.active.selection = const TextSelection.collapsed(offset: 7);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(editor.active.text, '  first\n  \n  second');
      expect(editor.active.selection.baseOffset, 10);
    },
  );

  testWidgets('Live copy code reports clipboard success', (tester) async {
    final editor = _Editor('\x60\x60\x60dart\nexample\n\x60\x60\x60');
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await editor.mount(tester);
    await tester.tap(find.byTooltip('Copy code'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(copied, 'example');
    expect(find.text('Code copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('editing a wikilink updates its target and preserves its alias', (
    tester,
  ) async {
    final editor = _Editor('[[Old target|Display label]]');
    await editor.mount(tester);
    await editor.activate(tester, 'Display label', at: 3);
    editor.handle.link();
    await tester.pumpAndSettle();
    expect(editor.field('Old target'), findsOneWidget);
    await tester.enterText(editor.field('Old target'), 'New target');
    await _click(tester, 'Save');
    expect(editor.body.text, '[[New target|Display label]]');
  });

  testWidgets('the link action remains reachable after crossing plain text', (
    tester,
  ) async {
    final opened = <String>[];
    final editor = _Editor('[[Target]] followed by ordinary text');
    await editor.mount(tester, onOpenNote: opened.add);
    await editor.activate(tester, 'Target followed by ordinary text');
    final field = tester
        .state<EditableTextState>(
          find.descendant(
            of: editor.focused,
            matching: find.byType(EditableText),
          ),
        )
        .renderEditable;
    final linkBox = field
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 6),
        )
        .first
        .toRect();
    final hover = field.localToGlobal(linkBox.center);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: hover);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(hover + const Offset(1, 0));
    await tester.pump();
    final action = find.text('Open link');
    expect(action, findsOneWidget);
    final target = tester.getCenter(action);
    await mouse.moveTo(Offset((hover.dx + target.dx) / 2, hover.dy));
    await tester.pump(const Duration(milliseconds: 100));
    expect(action, findsOneWidget);
    await mouse.moveTo(target);
    await tester.pump(const Duration(milliseconds: 550));
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(opened, ['Target']);
  });

  testWidgets('slash aliases work mid-line and show an empty result', (
    tester,
  ) async {
    final editor = _Editor('');
    await editor.mount(tester, onInsertImage: ([prepare]) {});
    final field = find.byType(TextField);
    for (final (alias, label) in [
      ('h1', 'Heading 1'),
      ('h2', 'Heading 2'),
      ('ul', 'Bulleted list'),
      ('ol', 'Numbered list'),
      ('todo', 'To-do list'),
      ('task', 'To-do list'),
      ('hr', 'Divider'),
      ('img', 'Image'),
      ('quote', 'Quote'),
      ('code', 'Code block'),
      ('table', 'Table'),
    ]) {
      await tester.enterText(field, 'Prefix /$alias');
      await tester.pump();
      expect(find.text(label), findsOneWidget, reason: '/$alias');
    }
    await tester.enterText(field, 'Prefix /zzzzzz');
    await tester.pump();
    expect(find.text('No results'), findsOneWidget);
    await tester.enterText(field, 'Prefix /hr');
    await _press(tester, LogicalKeyboardKey.enter);
    expect(editor.body.text, 'Prefix \n\n---');
  });

  testWidgets(
    'block type picker preserves text when inserting Table or Divider',
    (tester) async {
      final editor = _Editor('Keep **this** text');
      await editor.mount(tester);
      await editor.activate(tester, 'Keep this text');
      await tester.tap(find.byTooltip('Block type'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Table').last);
      await tester.pumpAndSettle();
      await _click(tester, 'Table');
      expect(editor.body.text, startsWith('Keep **this** text\n\n|'));

      await editor.activate(tester, 'Keep this text');
      await _settle(tester);
      await tester.tap(find.byTooltip('Block type'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Divider').last);
      await tester.pumpAndSettle();
      await _click(tester, 'Divider');
      expect(editor.body.text, startsWith('Keep **this** text\n\n---\n\n|'));
    },
  );

  testWidgets('find replaces visible text and preserves covering marks', (
    tester,
  ) async {
    final editor = _Editor('Before\n\nA **rare** phrase\n\nAfter');
    await editor.mount(tester, findReplace: true);
    final fields = find.descendant(
      of: find.byType(FindReplaceBar),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.first, 'rare');
    await _settle(tester);
    expect(find.text('1/1'), findsOneWidget);
    expect(tester.widget<TextField>(fields.first).focusNode!.hasFocus, isTrue);
    await tester.enterText(fields.last, 'new');
    await _click(tester, 'Replace');
    expect(editor.body.text, 'Before\n\nA **new** phrase\n\nAfter');
    expect(editor.field('A new phrase'), findsOneWidget);
  });

  testWidgets('typing 200 characters in a 2,000-block document stays local', (
    tester,
  ) async {
    final body = List.generate(2000, (i) => 'Line $i').join('\n\n');
    final editor = _Editor(body);
    await editor.mount(tester);
    final neighbor = tester.widget(editor.field('Line 1'));
    await editor.activate(tester, 'Line 0');
    final elapsed = Stopwatch()..start();
    for (var i = 1; i <= 200; i++) {
      tester.testTextInput.enterText('a' * i);
      await tester.pump(const Duration(milliseconds: 16));
    }
    elapsed.stop();
    debugPrint(
      'Live typing benchmark: ${elapsed.elapsedMilliseconds} ms for 200 edits',
    );
    expect(elapsed.elapsed, lessThan(const Duration(seconds: 15)));
    expect(identical(tester.widget(editor.field('Line 1')), neighbor), isTrue);
    expect(editor.changes, 0);
    await _settle(tester);
    expect(editor.changes, 1);
    editor.handle.jumpTo(
      TextRange.collapsed(editor.body.text.indexOf('Line 1999')),
    );
    await tester.pumpAndSettle();
    expect(editor.active.text, 'Line 1999');
  });

  testWidgets('autoformat undo restores literal marker text', (tester) async {
    final editor = _Editor('');
    await editor.mount(tester);
    await tester.enterText(find.byType(TextField), '**bold**');
    await _settle(tester);
    expect(editor.active.text, 'bold');
    expect(editor.body.text, '**bold**');
    await _ctrl(tester, LogicalKeyboardKey.keyZ);
    expect(editor.active.text, '**bold**');
    expect(editor.body.text, r'\*\*bold\*\*');
    await _ctrl(tester, LogicalKeyboardKey.keyY);
    expect(editor.active.text, 'bold');
  });

  testWidgets('note links and Ctrl+Space suggestions work in Live', (
    tester,
  ) async {
    final editor = _Editor('');
    await editor.mount(tester);
    await tester.enterText(find.byType(TextField), '[[pro');
    await tester.pumpAndSettle();
    expect(find.text('Project Plan'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(editor.active.text, 'Project Plan');
    expect(editor.body.text, '[[Project Plan]]');
    await _ctrl(tester, LogicalKeyboardKey.space);
    expect(find.text('Heading 1'), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Heading 1'), findsNothing);
  });

  testWidgets(
    'two select-all commands copy Markdown and Delete removes the blocks',
    (tester) async {
      final editor = _Editor('# One\n\n**Two**');
      var clipboard = '';
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await editor.mount(tester);
      await editor.activate(tester, 'One', at: 0);
      await _ctrl(tester, LogicalKeyboardKey.keyA);
      await _ctrl(tester, LogicalKeyboardKey.keyA);
      await _ctrl(tester, LogicalKeyboardKey.keyC);
      expect(clipboard, '# One\n\n**Two**');
      await _press(tester, LogicalKeyboardKey.delete);
      expect(editor.body.text, '');
    },
  );

  testWidgets('Markdown paste creates rich inline text and multiple blocks', (
    tester,
  ) async {
    final editor = _Editor('');
    await editor.mount(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    editor.handle.paste('**Rich**');
    await _settle(tester);
    expect(editor.active.text, 'Rich');
    expect(editor.handle.target!.controller.marks.single.type, MarkType.bold);
    editor.active.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 4,
    );
    editor.handle.paste('# Heading\n\n- [x] task');
    await _settle(tester);
    expect(editor.body.text, '# Heading\n\n- [x] task');
    expect(editor.field('Heading'), findsOneWidget);
    expect(editor.field('task'), findsOneWidget);
  });

  testWidgets('block prefixes disappear and code Tab and Escape work', (
    tester,
  ) async {
    final editor = _Editor('');
    await editor.mount(tester);
    await tester.enterText(find.byType(TextField), '# ');
    await _settle(tester);
    expect(editor.active.text, '');
    expect(editor.body.text, '# ');
    await tester.enterText(editor.focused, 'Heading');
    await _press(tester, LogicalKeyboardKey.enter);
    await tester.enterText(editor.focused, '\x60\x60\x60dart');
    await _press(tester, LogicalKeyboardKey.enter);
    expect(editor.handle.target!.type, BlockType.code);
    expect(editor.active.text, '');
    await _press(tester, LogicalKeyboardKey.tab);
    expect(editor.active.text, '  ');
    await _press(tester, LogicalKeyboardKey.escape);
    expect(editor.handle.target!.type, BlockType.paragraph);
  });

  testWidgets('external Markdown updates retain the focused block controller', (
    tester,
  ) async {
    final editor = _Editor('Before\n\n**Focus**');
    await editor.mount(tester);
    await editor.activate(tester, 'Focus', at: 2);
    final field = editor.active;
    editor.body.text = '# Added\n\nBefore\n\n**Focus**';
    await _settle(tester);
    expect(editor.active, same(field));
    expect(editor.active.selection, const TextSelection.collapsed(offset: 2));
    expect(
      tester.widget(editor.focused),
      same(tester.widget(editor.field('Focus'))),
    );
  });

  test('Live is the default and stored Split migrates only once', () async {
    expect(const AppSettings().defaultViewMode, ViewMode.live);
    SharedPreferences.setMockInitialValues({
      'settings_v1': '{"defaultViewMode":"split","editorFontSize":19}',
    });
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = SettingsStore(prefs);
    expect(store.load().defaultViewMode, ViewMode.live);
    await store.initialize();
    expect(
      jsonDecode(prefs.getString('settings_v1')!)['liveModeMigrated'],
      true,
    );
    expect(store.load().editorFontSize, 19);
    await store.save(store.load().copyWith(defaultViewMode: ViewMode.split));
    await SettingsStore(prefs).initialize();
    expect(store.load().defaultViewMode, ViewMode.split);
  });
}
