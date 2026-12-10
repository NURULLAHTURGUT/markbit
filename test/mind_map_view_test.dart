// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/domain/visual_block.dart';
import 'package:markbit/features/editor/preview/mind_map_view.dart';
import 'package:markbit/features/editor/preview/visual_block_view.dart';

final _map = VisualBlock.fromInput(
  kind: VisualKind.mindmap,
  title: 'Future skills',
  input: '''Future skills
  Critical thinking
    Question results
  Problem solving
  Digital literacy
    Data literacy
    Using AI tools
  Human skills
    Empathy
  Lifelong learning
    Adapting''',
);

void main() {
  test('a first topic that repeats the title folds into the root', () {
    final topics = mindMapTopics(_map);
    expect(topics.first.label, 'Critical thinking');
    expect(topics.first.depth, 0);
    expect(topics.map((t) => t.label), isNot(contains('Future skills')));

    final distinct = VisualBlock.fromInput(
      kind: VisualKind.mindmap,
      title: 'Plan',
      input: 'Research\n  Sources',
    );
    expect(mindMapTopics(distinct).map((t) => t.depth), [0, 1]);
  });

  test('layout keeps every node inside the canvas without overlaps', () {
    final layout = MindMapLayout(_map, style: const TextStyle());
    final bounds = Offset.zero & layout.size;
    for (final r in layout.rects) {
      expect(bounds.inflate(.5).contains(r.topLeft), isTrue);
      expect(bounds.inflate(.5).contains(r.bottomRight), isTrue);
    }
    for (var i = 0; i < layout.rects.length; i++) {
      for (var j = i + 1; j < layout.rects.length; j++) {
        expect(
          layout.rects[i].overlaps(layout.rects[j]),
          isFalse,
          reason: 'nodes $i and $j overlap',
        );
      }
    }
    layout.dispose();
  });

  testWidgets('the map fits a narrow note and opens a zoomable full view', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 640,
              child: VisualBlockView(source: _map.json),
            ),
          ),
        ),
      ),
    );
    final view = tester.getSize(find.byType(MindMapView));
    expect(view.width, lessThanOrEqualTo(640));
    // Shrunk to fit: no sideways scrolling needed at this width.
    expect(
      find.descendant(
        of: find.byType(MindMapView),
        matching: find.byType(Scrollbar),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('mindmap-expand')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    final before = viewer.transformationController!.value.getMaxScaleOnAxis();
    await tester.tap(find.byKey(const ValueKey('mindmap-zoom-in')));
    await tester.pump();
    expect(
      viewer.transformationController!.value.getMaxScaleOnAxis(),
      greaterThan(before),
    );
    await tester.tap(find.byKey(const ValueKey('mindmap-fit')));
    await tester.pump();
    expect(
      viewer.transformationController!.value.getMaxScaleOnAxis(),
      closeTo(before, 1e-6),
    );
    expect(tester.takeException(), isNull);
  });
}
