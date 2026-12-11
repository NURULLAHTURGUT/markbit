import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/domain/ai/ai_note_tools.dart';
import 'package:markbit/domain/markdown_callout.dart';
import 'package:markbit/domain/markdown_utils.dart';
import 'package:markbit/domain/mermaid.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/format_toolbar.dart';
import 'package:markbit/features/editor/markdown_commands.dart';
import 'package:markbit/features/editor/note_tools.dart';
import 'package:markbit/features/editor/preview/callout_view.dart';
import 'package:markbit/features/editor/preview/markdown_render.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import 'support/toolbar.dart';

MarkdownRenderer _renderer() => MarkdownRenderer(
  resolveNoteId: (_) => null,
  onOpenNote: (_) {},
  onCreateNote: (_) {},
  onRun: (_, _) {},
);

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.build(
    Palettes.dark,
  ).copyWith(platform: TargetPlatform.windows),
  home: Scaffold(body: child),
);

Future<void> _pumpLive(
  WidgetTester tester,
  TextEditingController controller,
  BlockEditorHandle handle,
) async {
  final scroll = AutoScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    _app(
      BlockEditor(
        controller: controller,
        handle: handle,
        scrollController: scroll,
        renderer: _renderer(),
        onChanged: () {},
        readOnly: false,
        fontSize: 15,
      ),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
}

void main() {
  test('callout header parses Obsidian types, titles and fold flags', () {
    final header = CalloutHeader.parse('[!CAUTION]+ Check the source')!;
    expect(header.type, CalloutType.caution);
    expect(header.title, 'Check the source');
    expect(header.fold, CalloutFold.expanded);
    expect(header.markdown, '[!caution]+ Check the source');
    expect(CalloutHeader.parse('[!tip]')?.title, isEmpty);
    expect(CalloutHeader.parse('[!unknown]'), isNull);
  });

  test(
    'Mermaid toolbar templates are supported and AI instructions stay compact',
    () {
      for (final template in MermaidTemplate.values) {
        expect(MermaidDiagram.parse(template.source), isNotNull);
      }
      expect(aiNoteToolInstructions.length, lessThan(1800));
    },
  );

  test('footnotes use the first unused label and retain the selected text', () {
    final c = TextEditingController(
      text: 'Copy[^1] this.\n\n[^1]: First\n[^3]: Third',
    );
    addTearDown(c.dispose);
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
    MarkdownCommands.footnote(c);
    expect(c.text, 'Copy[^2][^1] this.\n\n[^1]: First\n[^3]: Third\n\n[^2]: ');
    expect(c.selection.extentOffset, 8);
    expect(MarkdownCommands.nextFootnote(c.text), 4);
    expect(MarkdownCommands.nextFootnote('```md\n[^1]: Example\n```'), 1);
  });

  test('clear formatting keeps block syntax, links and unselected marks', () {
    final c = TextEditingController(
      text: '# **Uno Dos** [*link*](https://example.com)',
    );
    addTearDown(c.dispose);
    c.selection = TextSelection(
      baseOffset: c.text.indexOf('Dos'),
      extentOffset: c.text.length,
    );
    MarkdownCommands.clearFormatting(c);
    expect(c.text, '# **Uno** Dos [link](https://example.com)');
    expect(c.selection.textInside(c.text), 'Dos [link](https://example.com)');
  });

  testWidgets(
    'callout body renders as Markdown and toggles follow their initial flags',
    (tester) async {
      const markdown =
          '> [!tip]\n> **Formatted**\n\n'
          '> [!note]- Closed summary\n> Hidden details\n\n'
          '> [!info]+ Open summary\n> Visible details';
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => _renderer().prose(
              context,
              const TextSegment(markdown, 0, 7),
              markdownStyleSheet(context),
            ),
          ),
        ),
      );
      expect(find.byType(CalloutView), findsNWidgets(3));
      expect(find.text('Tip'), findsOneWidget);
      expect(find.text('Formatted', findRichText: true), findsOneWidget);
      expect(find.text('Hidden details', findRichText: true), findsNothing);
      expect(find.text('Visible details', findRichText: true), findsOneWidget);
      await tester.tap(find.text('Closed summary'));
      await tester.pumpAndSettle();
      expect(find.text('Hidden details', findRichText: true), findsOneWidget);
      await tester.tap(find.text('Closed summary'));
      await tester.pumpAndSettle();
      expect(find.text('Hidden details', findRichText: true), findsNothing);
    },
  );

  testWidgets('live callouts keep the quote syntax when editing the body', (
    tester,
  ) async {
    final body = TextEditingController(text: '> [!warning] Check\n> Body');
    final handle = BlockEditorHandle();
    addTearDown(body.dispose);
    addTearDown(handle.dispose);
    await _pumpLive(tester, body, handle);
    expect(find.byType(CalloutFrame), findsOneWidget);
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '[!warning] Check\n**Updated**\nSecond line',
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(body.text, '> [!warning] Check\n> **Updated**\n> Second line');
  });

  testWidgets(
    'live inline math renders next to prose and retains surrounding formatting',
    (tester) async {
      final body = TextEditingController(text: '**Label**:value');
      final handle = BlockEditorHandle();
      addTearDown(body.dispose);
      addTearDown(handle.dispose);
      await _pumpLive(tester, body, handle);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      handle.target!.controller.selection = const TextSelection.collapsed(
        offset: 6,
      );
      handle.inlineMath();
      await tester.pump(const Duration(milliseconds: 200));
      expect(body.text, r'**Label**:$x$ value');
      expect(find.byType(Math), findsOneWidget);
    },
  );

  testWidgets(
    'live footnote insertion and undo update the reference and definition together',
    (tester) async {
      final body = TextEditingController(text: 'Text');
      final handle = BlockEditorHandle();
      addTearDown(body.dispose);
      addTearDown(handle.dispose);
      await _pumpLive(tester, body, handle);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      handle.target!.controller.selection = const TextSelection.collapsed(
        offset: 4,
      );
      handle.footnote();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      expect(body.text, 'Text[^1]\n\n[^1]: ');
      // The footnote's text is asked for right away.
      await tester.enterText(
        find.byWidgetPredicate((w) => w is TextField && w.autofocus),
        'Source',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      expect(body.text, 'Text[^1]\n\n[^1]: Source');
      handle.undo();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      expect(body.text, 'Text');
    },
  );

  testWidgets('context menu exposes the note tools and callout choices', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final body = TextEditingController(text: '- Item');
    final handle = BlockEditorHandle();
    addTearDown(body.dispose);
    addTearDown(handle.dispose);
    await _pumpLive(tester, body, handle);
    final field = find.byType(TextField);
    await tester.tapAt(
      tester.getTopLeft(field) + const Offset(12, 10),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('block-context-menu'));
    Future<void> open(String label) async {
      await tester.tap(find.descendant(of: menu, matching: find.text(label)));
      await tester.pumpAndSettle();
    }

    await open('Formatting');
    expect(find.text('Clear formatting'), findsOneWidget);
    await open('Paragraph');
    expect(find.text('Indent'), findsOneWidget);
    expect(find.text('Outdent'), findsOneWidget);
    await open('Insert');
    for (final label in [
      'Callout',
      'Toggle',
      'Divider',
      'Math',
      'Diagram',
      'Footnote',
      'Link to note',
      'Insert date',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Callout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warning'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(body.text, '- Item\n\n> [!warning]\n> Text');
  });

  final date = noteDate(DateTime.now());
  for (final (action, choice, input, select, expected) in [
    ('Callout', 'Tip', '', false, '> [!tip]\n> Text'),
    ('Toggle', null, '', false, '> [!note]- Summary\n> Text'),
    ('Divider', null, '', false, '\n\n---\n\n'),
    ('Math', 'Inline math', 'x^2', true, r'$x^2$'),
    ('Math', 'Math block', '', false, '```math\nx^2\n```'),
    (
      'Mermaid diagram',
      'Flowchart',
      '',
      false,
      MermaidTemplate.flowchart.markdown,
    ),
    (
      'Mermaid diagram',
      'Sequence diagram',
      '',
      false,
      MermaidTemplate.sequence.markdown,
    ),
    ('Footnote', null, 'Text', false, 'Text[^1]\n\n[^1]: '),
    ('Link to note', null, '', false, '[[]]'),
    ('Insert date', null, '', false, date),
    (
      'Clear formatting',
      null,
      '**Bold** *italic* ~~strike~~ ==highlight== `code` '
          '<span style="color: #123456; font-size: 18pt; font-family: Inter;">style</span>',
      true,
      'Bold italic strike highlight code style',
    ),
    ('Indent', null, '- List', false, '  - List'),
    ('Outdent', null, '  - List', false, '- List'),
  ]) {
    testWidgets('source toolbar inserts $action ${choice ?? ''}', (
      tester,
    ) async {
      final c = TextEditingController(text: input)
        ..selection = TextSelection(
          baseOffset: select ? 0 : input.length,
          extentOffset: input.length,
        );
      final focus = FocusNode();
      addTearDown(c.dispose);
      addTearDown(focus.dispose);
      final changes = <String>[];
      await tester.pumpWidget(
        _app(
          Column(
            children: [
              FormatToolbar(
                controller: c,
                focusNode: focus,
                onChanged: changes.add,
              ),
              TextField(controller: c, focusNode: focus),
            ],
          ),
        ),
      );
      await tapToolbarAction(tester, action);
      await tester.pumpAndSettle();
      if (choice != null) {
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
      }
      expect(c.text, expected);
      expect(changes, [expected]);
      if (action == 'Link to note') expect(c.selection.extentOffset, 2);
    });
  }
}
