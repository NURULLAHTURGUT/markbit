// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/domain/markdown_extras.dart';
import 'package:markbit/domain/markdown_utils.dart';
import 'package:markbit/domain/visual_block.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/preview/markdown_render.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

Future<({TextEditingController text, BlockEditorHandle handle})> _editor(
  WidgetTester tester, {
  ValueChanged<String>? onCreate,
}) async {
  final text = TextEditingController(text: 'Start');
  final handle = BlockEditorHandle();
  final scroll = AutoScrollController();
  addTearDown(text.dispose);
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(Palettes.light),
      home: Scaffold(
        body: BlockEditor(
          controller: text,
          handle: handle,
          scrollController: scroll,
          renderer: MarkdownRenderer(
            resolveNoteId: (_) => null,
            onOpenNote: (_) {},
            onCreateNote: (_) {},
            onRun: (_, _) {},
          ),
          readOnly: false,
          fontSize: 15,
          onChanged: () {},
          completionNoteTitles: () => ['Project plan'],
          onCreateWikiNote: onCreate,
        ),
      ),
    ),
  );
  return (text: text, handle: handle);
}

void main() {
  for (final (query, label, icon) in [
    ('callout', 'Callout', LucideIcons.stickyNote),
    ('chart', 'Chart', LucideIcons.chartColumn),
    ('mind map', 'Mind map', LucideIcons.listTree),
    ('footnote', 'Footnote', LucideIcons.superscript),
  ]) {
    testWidgets('Tab accepts the $label command and inserts rendered syntax', (
      tester,
    ) async {
      final editor = await _editor(tester);
      await tester.enterText(find.byType(TextField).first, '/$query');
      await tester.pump();
      expect(find.text(label), findsOneWidget);
      expect(find.byIcon(icon), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      editor.handle.flush();
      final body = editor.text.text;
      expect(body, isNot(contains('/$query')));
      switch (query) {
        case 'callout':
          expect(body, startsWith('> [!note]'));
        case 'footnote':
          final prepared = prepareMarkdown(body);
          expect(prepared.numbers, {'1': 1});
          expect(body, contains('[^1]:'));
        default:
          final fence = splitSegments(body).whereType<CodeSegment>().single;
          expect(fence.info, VisualBlock.fence);
          final block = VisualBlock.parse(fence.code)!;
          expect(
            block.kind,
            query == 'chart' ? VisualKind.chart : VisualKind.mindmap,
          );
      }
    });
  }

  testWidgets('wiki suggestions create only a missing exact title', (
    tester,
  ) async {
    final created = <String>[];
    final editor = await _editor(tester, onCreate: created.add);
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'See [[project plan');
    await tester.pump();
    expect(find.text('Project plan'), findsOneWidget);
    expect(find.textContaining('Create note'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    editor.handle.flush();
    expect(editor.text.text, 'See [[Project plan]]');
    expect(created, isEmpty);

    await tester.enterText(field, 'See [[Project');
    await tester.pump();
    expect(find.text('Create note “Project”'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    editor.handle.flush();
    expect(editor.text.text, 'See [[Project]]');
    expect(created, ['Project']);
  });
}
