import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/app_menu_item.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/features/canvas/canvas_controller.dart';
import 'package:markbit/features/canvas/canvas_editor.dart';
import 'package:markbit/features/canvas/canvas_export.dart';
import 'package:markbit/features/canvas/canvas_geometry.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/canvas/canvas_painters.dart';
import 'package:markbit/features/canvas/canvas_properties.dart';
import 'package:markbit/features/canvas/canvas_text.dart';
import 'package:markbit/features/sidebar/sidebar.dart';

import 'support/app_driver.dart';

const _long =
    'A sentence that is much longer than its box, so it needs several lines '
    'to show every word of it.';

// The smallest picture there is: one transparent pixel.
const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
    'awAAAABJRU5ErkJggg==';

CanvasNode _node(
  String id,
  Rect rect, {
  CanvasKind kind = CanvasKind.rectangle,
  String title = '',
  CanvasStyle style = const CanvasStyle(),
  String? parent,
  String image = '',
  bool locked = false,
}) => CanvasNode(
  id: id,
  kind: kind,
  rect: rect,
  title: title,
  style: style,
  parent: parent,
  image: image,
  locked: locked,
  points: kind.isLine ? const [Offset.zero, Offset(1, 1)] : const [],
);

Finder _key(String value) => find.byKey(ValueKey(value));

Future<CanvasController> _open(
  WidgetTester t,
  List<CanvasNode> nodes, {
  List<CanvasEdge> edges = const [],
  CanvasViewport viewport = const CanvasViewport(offset: Offset(1, 0)),
  Size size = const Size(1130, 900),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final board = CanvasController(
    CanvasDocument(nodes: nodes, edges: edges, viewport: viewport),
  );
  addTearDown(board.dispose);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(Palettes.light),
      home: Scaffold(
        body: CanvasEditor(controller: board, title: 'Board'),
      ),
    ),
  );
  await t.pumpAndSettle();
  return board;
}

/// A point of the board in the window.
Offset _at(WidgetTester t, CanvasController board, Offset world) =>
    t.getTopLeft(_key('canvas-surface')) +
    board.document.viewport.toScreen(world);

Future<void> _drag(WidgetTester t, Offset from, Offset by) async {
  await t.dragFrom(from, by, kind: PointerDeviceKind.mouse);
  await t.pumpAndSettle();
}

Future<void> _press(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  PhysicalKeyboardKey? physical,
  String platform = 'windows',
}) async {
  if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(key, physicalKey: physical, platform: platform);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

void main() {
  group('the properties panel', () {
    testWidgets('leaves the board as large as it was', (t) async {
      // Wide enough to be fitted to the window.
      final board = await _open(t, [
        _node('left', const Rect.fromLTWH(0, 0, 150, 90)),
        _node('right', const Rect.fromLTWH(1400, 0, 150, 90)),
      ], viewport: const CanvasViewport());
      final fitted = board.document.viewport;
      expect(board.fittedToContent, isTrue);

      board.select(ids: {'left'});
      await t.pumpAndSettle();
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      expect(find.byType(CanvasProperties), findsOneWidget);
      expect(board.document.viewport.offset, fitted.offset);
      expect(board.document.viewport.zoom, fitted.zoom);

      // The other one would be covered: the view moves aside, nothing more.
      board.select(ids: {'right'});
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      final panel = t.getRect(find.byType(CanvasProperties));
      expect(board.document.viewport.zoom, fitted.zoom);
      expect(
        _at(t, board, const Offset(1550, 45)).dx,
        lessThanOrEqualTo(panel.left),
      );
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      expect(board.document.viewport.offset, fitted.offset);
    });

    testWidgets('gives back a view the user chose', (t) async {
      final board = await _open(t, [
        _node('a', const Rect.fromLTWH(850, 200, 150, 90)),
      ]);
      final before = board.document.viewport;
      expect(board.fittedToContent, isFalse);
      await t.tapAt(_at(t, board, const Offset(925, 245)));
      await t.pumpAndSettle();
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      expect(board.document.viewport.zoom, before.zoom);
      expect(board.document.viewport.offset.dx, lessThan(before.offset.dx));
      expect(board.document.viewport.offset.dy, before.offset.dy);
      await t.tap(
        find.descendant(
          of: find.byType(CanvasProperties),
          matching: find.byTooltip('Close'),
        ),
      );
      await t.pumpAndSettle();
      expect(board.document.viewport.offset, before.offset);

      // Not after moving the board oneself.
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      board.view(const CanvasViewport(offset: Offset(-200, 40)));
      await t.pumpAndSettle();
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      expect(board.document.viewport.offset, const Offset(-200, 40));
    });

    testWidgets('shows only what changes something', (t) async {
      final board = await _open(t, [
        _node('shape', const Rect.fromLTWH(0, 0, 150, 90), title: 'Box'),
        _node(
          'round',
          const Rect.fromLTWH(200, 0, 150, 90),
          kind: CanvasKind.ellipse,
        ),
        _node('pen', const Rect.fromLTWH(400, 0, 90, 90), kind: CanvasKind.pen),
        _node(
          'image',
          const Rect.fromLTWH(0, 200, 200, 100),
          kind: CanvasKind.image,
          image: _pixel,
        ),
        _node(
          'section',
          const Rect.fromLTWH(0, 400, 300, 200),
          kind: CanvasKind.section,
        ),
        _node(
          'text',
          const Rect.fromLTWH(400, 400, 150, 60),
          kind: CanvasKind.text,
          style: const CanvasStyle(
            fill: CanvasTone.none,
            stroke: CanvasTone.none,
          ),
        ),
      ]);
      board.select(ids: {'shape'});
      await t.pumpAndSettle();
      await t.tap(_key('canvas-inspector-toggle'));
      Future<Set<String>> settings(String id) async {
        board.select(ids: {id});
        await t.pumpAndSettle();
        return {
          for (final name in const [
            'Title',
            'Text',
            'Fill',
            'Fill style',
            'Stroke colour',
            'Stroke width',
            'Corners',
            'Text colour',
            'Text size',
            'Text weight',
            'Text align',
          ])
            if (find.text(name).evaluate().isNotEmpty) name,
        };
      }

      const text = {'Text colour', 'Text size', 'Text weight', 'Text align'};
      const stroke = {'Stroke colour', 'Stroke width'};
      expect(await settings('shape'), {
        'Text',
        'Fill',
        ...stroke,
        'Corners',
        ...text,
      });
      expect(await settings('round'), {'Text', 'Fill', ...stroke, ...text});
      expect(await settings('pen'), stroke);
      expect(find.byTooltip('None'), findsNothing);
      expect(await settings('section'), {
        'Title',
        'Fill',
        ...stroke,
        'Corners',
        'Text colour',
      });
      expect(await settings('text'), {
        'Text',
        'Fill',
        'Stroke colour',
        ...text,
      });
      board.recolor(CanvasTone.amber);
      expect(await settings('text'), {
        'Text',
        'Fill',
        'Fill style',
        'Stroke colour',
        'Corners',
        ...text,
      });
      expect(await settings('image'), {'Title', ...stroke, 'Corners'});
    });

    testWidgets('gives a picture its proportions back', (t) async {
      final board = await _open(t, [
        _node(
          'image',
          const Rect.fromLTWH(100, 200, 200, 100),
          kind: CanvasKind.image,
          image: _pixel,
        ),
      ]);
      board.select(ids: {'image'});
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await t.pumpAndSettle();
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      await t.tap(find.text('Original proportions'));
      await t.pumpAndSettle();
      expect(
        board.document.nodes.single.rect,
        const Rect.fromLTWH(150, 200, 100, 100),
      );
    });

    testWidgets('changes several items at once', (t) async {
      final board = await _open(t, [
        _node('a', const Rect.fromLTWH(0, 0, 100, 90), title: 'A'),
        _node(
          'b',
          const Rect.fromLTWH(150, 0, 100, 90),
          style: const CanvasStyle(fill: CanvasTone.green, bold: false),
        ),
        _node('pen', const Rect.fromLTWH(300, 0, 90, 90), kind: CanvasKind.pen),
        _node('fixed', const Rect.fromLTWH(0, 200, 90, 90), locked: true),
      ]);
      board.select(ids: {'a', 'b', 'pen', 'fixed'});
      await t.pumpAndSettle();
      await t.tap(_key('canvas-inspector-toggle'));
      await t.pumpAndSettle();
      expect(find.text('4 items selected'), findsOneWidget);
      CanvasTones tones(String key) => t.widget(_key(key));
      // They differ in their fill and agree about the outline.
      expect(tones('canvas-fill').selected, isNull);
      expect(tones('canvas-stroke').selected, CanvasTone.neutral);

      Future<void> pick(String row, String tone) async {
        await t.tap(find.descendant(of: _key(row), matching: _key(tone)));
        await t.pumpAndSettle();
      }

      await pick('canvas-fill', 'canvas-tone-blue');
      CanvasStyle style(String id) => board.document.byId[id]!.style;
      expect(style('a').fill, CanvasTone.blue);
      expect(style('b').fill, CanvasTone.blue);
      expect(style('b').bold, isFalse);
      expect(style('pen').fill, CanvasTone.neutral);
      expect(style('fixed').fill, CanvasTone.neutral);
      expect(tones('canvas-fill').selected, CanvasTone.blue);
      // Choosing what is chosen is not a step.
      await pick('canvas-fill', 'canvas-tone-blue');
      // Without a colour the pen would be gone, so it keeps its own.
      await pick('canvas-stroke', 'canvas-tone-red');
      await pick('canvas-stroke', 'canvas-tone-none');
      expect(style('a').stroke, CanvasTone.none);
      expect(style('pen').stroke, CanvasTone.red);
      board
        ..undo()
        ..undo()
        ..undo();
      expect(style('a').fill, CanvasTone.neutral);
      expect(style('b').fill, CanvasTone.green);
      expect(board.canUndo, isFalse);
    });
  });

  group('a text box', () {
    CanvasNode text(double height, {String title = 'One line'}) => _node(
      'text',
      Rect.fromLTWH(100, 100, 200, height),
      kind: CanvasKind.text,
      title: title,
      style: const CanvasStyle(
        fill: CanvasTone.amber,
        stroke: CanvasTone.none,
        align: TextAlign.left,
      ),
    );
    CanvasNode only(CanvasController board) => board.document.nodes.single;
    bool shows(CanvasController board) {
      final font = AppTheme.build(Palettes.light).textTheme.bodyMedium;
      return only(board).rect.height >=
          only(board).textBoxHeight(font?.fontFamily);
    }

    testWidgets('grows with its text and shrinks with it again', (t) async {
      final board = await _open(t, [text(30)]);
      final small = only(board).rect;
      await t.tapAt(_at(t, board, small.center));
      await t.pump(const Duration(milliseconds: 60));
      await t.tapAt(_at(t, board, small.center));
      await t.pumpAndSettle();
      final field = _key('canvas-inline-editor');
      final before = t.getSize(field).height;
      await t.enterText(field, _long);
      await t.pumpAndSettle();
      // Already while writing.
      expect(t.getSize(field).height, greaterThan(before * 2));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(only(board).title, _long);
      expect(only(board).rect.height, greaterThan(small.height * 2));
      expect(only(board).rect.topLeft, small.topLeft);
      expect(only(board).rect.width, small.width);
      expect(shows(board), isTrue);

      board.updateNode(only(board).copyWith(title: 'One line'));
      expect(shows(board), isTrue);
      final exact = only(board).rect.height;
      expect(exact, lessThan(40));
      // Larger letters need more room, and undo takes it back.
      board.restyle({'text'}, (s) => s.copyWith(textSize: 24));
      expect(only(board).rect.height, greaterThan(exact));
      expect(shows(board), isTrue);
      board.undo();
      expect(only(board).rect.height, exact);
    });

    testWidgets('keeps a height the user gave it', (t) async {
      final board = await _open(t, [text(300)]);
      board.updateNode(only(board).copyWith(title: _long));
      expect(only(board).rect.height, 300);
      board.move({'text': only(board).rect.shift(const Offset(40, 40))});
      expect(only(board).rect.height, 300);
    });

    testWidgets('from an older board opens with all of its text', (t) async {
      final board = await _open(t, [text(40, title: _long)]);
      expect(shows(board), isTrue);
      expect(board.canUndo, isFalse);
      expect(only(board).rect.topLeft, const Offset(100, 100));
    });

    testWidgets('cannot be made too small for its text', (t) async {
      final board = await _open(t, [text(40, title: _long)]);
      board.select(ids: {'text'});
      await t.pumpAndSettle();
      final tall = only(board).rect;
      // The lower right corner, up and to the right: wider and flatter.
      await _drag(
        t,
        t.getCenter(_key('canvas-resize-7')),
        const Offset(150, -400),
      );
      expect(only(board).rect.width, closeTo(350, 2));
      expect(only(board).rect.height, lessThan(tall.height));
      expect(shows(board), isTrue);
      expect(only(board).rect.topLeft, tall.topLeft);
      // The left side: narrower, so it needs more lines.
      final wide = only(board).rect;
      await _drag(
        t,
        t.getCenter(_key('canvas-resize-3')),
        const Offset(120, 0),
      );
      expect(only(board).rect.right, closeTo(wide.right, .1));
      expect(only(board).rect.height, greaterThan(wide.height));
      expect(shows(board), isTrue);
    });

    testWidgets('breaks its lines in an SVG as on the canvas', (t) async {
      final board = await _open(t, [text(40, title: '$_long\n\nEnd')]);
      final font = AppTheme.build(Palettes.light).textTheme.bodyMedium;
      final lines = only(board).wrappedText(font?.fontFamily);
      expect(lines.length, greaterThan(4));
      expect(lines.skip(lines.length - 2), ['', 'End']);
      expect(lines.take(lines.length - 2).join(' '), _long);
      final assets = CanvasAssets();
      addTearDown(assets.dispose);
      final svg = (await t.runAsync(
        () => canvasSvg(
          board.document,
          Palettes.light,
          assets,
          fontFamily: font?.fontFamily,
        ),
      ))!;
      expect(
        '<text '.allMatches(svg).length,
        lines.where((l) => l.isNotEmpty).length,
      );
    });
  });

  testWidgets('colours are one row beside the shape, with the current one '
      'marked', (t) async {
    final board = await _open(t, [
      _node(
        'a',
        const Rect.fromLTWH(400, 300, 150, 90),
        style: const CanvasStyle(fill: CanvasTone.blue),
      ),
      _node('pen', const Rect.fromLTWH(700, 300, 90, 90), kind: CanvasKind.pen),
    ]);
    board.select(ids: {'a'});
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Colour'));
    await t.pumpAndSettle();
    final row = _key('canvas-colours');
    final shape = Rect.fromPoints(
      _at(t, board, const Offset(400, 300)),
      _at(t, board, const Offset(550, 390)),
    );
    expect(t.getRect(row).overlaps(shape), isFalse);
    expect(t.widget<CanvasTones>(row).selected, CanvasTone.blue);
    // It stays open to try several.
    for (final tone in ['green', 'red']) {
      await t.tap(_key('canvas-tone-$tone'));
      await t.pumpAndSettle();
      expect(board.document.nodes.first.style.fill.name, tone);
      expect(t.widget<CanvasTones>(row).selected?.name, tone);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(row, findsNothing);
    expect(board.selection, {'a'});

    // Another selection starts with the actions; a pen has no "None".
    await t.tap(find.byTooltip('Colour'));
    await t.pumpAndSettle();
    board.select(ids: {'pen'});
    await t.pumpAndSettle();
    expect(row, findsNothing);
    await t.tap(find.byTooltip('Colour'));
    await t.pumpAndSettle();
    expect(_key('canvas-tone-none'), findsNothing);
    await t.tap(_key('canvas-tone-violet'));
    await t.pumpAndSettle();
    expect(board.document.nodes.last.style.stroke, CanvasTone.violet);
  });

  testWidgets('the start guide stays until something is on the board', (
    t,
  ) async {
    final board = await _open(t, []);
    final guide = _key('canvas-start');
    expect(guide, findsOneWidget);
    // A click turns to the hand, as before, and the guide still works.
    await t.tapAt(const Offset(900, 780), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(guide, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyR);
    await t.pumpAndSettle();
    expect(guide, findsOneWidget);
    // While a tool is in hand it does not get in the way.
    final option = t.getCenter(find.text('Sticky note'));
    await _drag(t, option, const Offset(120, 80));
    expect(board.document.nodes.single.kind, CanvasKind.rectangle);
    expect(guide, findsNothing);
    board.undo();
    await t.pumpAndSettle();
    expect(guide, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyH);
    await t.pumpAndSettle();
    await t.tap(find.text('Sticky note'));
    await t.pumpAndSettle();
    expect(board.document.nodes.single.kind, CanvasKind.sticky);
  });

  testWidgets('the outline is a tree that opens and closes', (t) async {
    final board = await _open(t, [
      _node(
        'loose',
        const Rect.fromLTWH(700, 0, 90, 60),
        title: 'Loose',
        kind: CanvasKind.cloud,
      ),
      _node(
        'second',
        const Rect.fromLTWH(200, 20, 90, 60),
        title: 'Second',
        parent: 'section',
      ),
      // A little lower than its neighbour, but the first of the row.
      _node(
        'first',
        const Rect.fromLTWH(20, 30, 90, 60),
        title: 'First',
        parent: 'section',
      ),
      _node(
        'section',
        const Rect.fromLTWH(0, 0, 400, 300),
        title: 'Section A',
        kind: CanvasKind.section,
      ),
    ]);
    await t.tap(_key('canvas-outline-toggle'));
    await t.pumpAndSettle();
    List<String> rows() =>
        [
          for (final id in ['section', 'first', 'second', 'loose'])
            if (_key('outline-$id').evaluate().isNotEmpty) id,
        ]..sort(
          (a, b) => t
              .getTopLeft(_key('outline-$a'))
              .dy
              .compareTo(t.getTopLeft(_key('outline-$b')).dy),
        );
    expect(rows(), ['section', 'first', 'second', 'loose']);
    double name(String title) => t.getTopLeft(find.text(title)).dx;
    expect(name('Second'), greaterThan(name('Section A')));
    expect(name('Loose'), name('Section A'));

    await t.tap(_key('outline-toggle-section'));
    await t.pumpAndSettle();
    expect(rows(), ['section', 'loose']);
    expect(board.selection, isEmpty);
    await t.tap(_key('outline-toggle-section'));
    await t.pumpAndSettle();
    await t.tap(_key('outline-second'));
    await t.pumpAndSettle();
    expect(board.selection, {'second'});

    // A damaged file with sections in each other still lists everything.
    board.commit(
      CanvasDocument(
        nodes: [
          _node(
            'a',
            Rect.zero,
            kind: CanvasKind.section,
            title: 'A',
            parent: 'b',
          ),
          _node(
            'b',
            Rect.zero,
            kind: CanvasKind.section,
            title: 'B',
            parent: 'a',
          ),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(_key('outline-a'), findsOneWidget);
    expect(_key('outline-b'), findsOneWidget);
    board.commit(CanvasDocument());
    await t.pumpAndSettle();
    expect(
      find.text('Items you add to the canvas appear here.'),
      findsOneWidget,
    );
  });

  testWidgets('a rectangle has square corners, a rounded box does not', (
    t,
  ) async {
    final board = await _open(t, []);
    for (final preset in ['rectangle', 'rounded']) {
      await t.tap(_key('canvas-family-shape'));
      await t.pumpAndSettle();
      await t.tap(_key('canvas-preset-$preset'));
      await t.pumpAndSettle();
      await _drag(
        t,
        Offset(300, preset == 'rounded' ? 500 : 200),
        const Offset(150, 90),
      );
    }
    bool corner(CanvasNode n) =>
        canvasNodePath(n).contains(n.rect.topLeft + const Offset(1, 1));
    expect(board.document.nodes.map(corner), [true, false]);
    // Rectangles that exist keep their look.
    expect(corner(_node('old', const Rect.fromLTWH(0, 0, 90, 60))), isFalse);
  });

  test('neutral shapes stand out from the board in every theme', () {
    double contrast(Color a, Color b) {
      final light = math.max(a.computeLuminance(), b.computeLuminance());
      final dark = math.min(a.computeLuminance(), b.computeLuminance());
      return (light + .05) / (dark + .05);
    }

    for (final p in Palettes.all) {
      final ground = p.editorBg.withValues(alpha: 1);
      for (final (kind, least) in [
        (CanvasKind.rectangle, 1.7),
        (CanvasKind.section, 1.45),
      ]) {
        final node = _node('n', const Rect.fromLTWH(0, 0, 90, 60), kind: kind);
        final border = Color.alphaBlend(canvasBorder(p, node), ground);
        expect(
          contrast(border, ground),
          greaterThan(least),
          reason: '${p.id} ${kind.name}',
        );
      }
    }
  });

  testWidgets('items go all the way to the front and to the back', (t) async {
    final board = await _open(t, [
      for (final (i, id) in ['a', 'b', 'c', 'd'].indexed)
        _node(id, Rect.fromLTWH(i * 40, 100, 100, 90)),
    ]);
    String order() => board.document.nodes.map((n) => n.id).join();
    board.select(ids: {'a', 'c'});
    await t.pumpAndSettle();
    await _press(t, LogicalKeyboardKey.bracketRight, ctrl: true, shift: true);
    expect(order(), 'bdac');
    // What macOS and Linux report for Shift and the same key.
    await _press(
      t,
      LogicalKeyboardKey.braceLeft,
      ctrl: true,
      shift: true,
      physical: PhysicalKeyboardKey.bracketLeft,
      platform: 'macos',
    );
    expect(order(), 'acbd');
    await _press(t, LogicalKeyboardKey.bracketRight, ctrl: true);
    expect(order(), 'bacd');
    // The Turkish layout has a letter there.
    await _press(
      t,
      LogicalKeyboardKey(0x11f),
      ctrl: true,
      physical: PhysicalKeyboardKey.bracketLeft,
      platform: 'macos',
    );
    expect(order(), 'acbd');
    final steps = board.document;
    await _press(t, LogicalKeyboardKey.bracketLeft, ctrl: true, shift: true);
    expect(board.document, same(steps));
  });

  testWidgets('text has a colour and a weight', (t) async {
    final board = await _open(t, [
      _node('shape', const Rect.fromLTWH(100, 100, 150, 90), title: 'Shape'),
      _node(
        'text',
        const Rect.fromLTWH(300, 100, 150, 90),
        kind: CanvasKind.text,
        title: 'Text',
      ),
    ]);
    CanvasNode node(String id) => board.document.byId[id]!;
    expect((node('shape').bold, node('text').bold), (true, false));
    board.select(ids: {'shape', 'text'});
    await t.pumpAndSettle();
    await _press(t, LogicalKeyboardKey.keyB, ctrl: true);
    expect((node('shape').bold, node('text').bold), (true, true));
    await _press(t, LogicalKeyboardKey.keyB, ctrl: true);
    expect((node('shape').bold, node('text').bold), (false, false));
    board.restyle({'text'}, (s) => s.copyWith(ink: CanvasTone.red));

    final p = Palettes.light;
    expect(canvasInk(p, node('text')), canvasTone(p, CanvasTone.red));
    expect(canvasInk(p, node('shape')), p.text);
    final saved = CanvasDocument.decode(board.document.encode());
    expect(saved.byId['text']!.style.ink, CanvasTone.red);
    expect(saved.byId['shape']!.bold, isFalse);
    // Boards that never used it stay as small as they were.
    final plain = CanvasDocument(
      nodes: [_node('n', const Rect.fromLTWH(0, 0, 90, 60))],
    ).encode();
    expect(plain, isNot(contains('ink')));
    expect(plain, isNot(contains('bold')));

    final assets = CanvasAssets();
    addTearDown(assets.dispose);
    final svg = (await t.runAsync(() => canvasSvg(board.document, p, assets)))!;
    final red = canvasTone(p, CanvasTone.red).toARGB32() & 0xffffff;
    expect(svg, contains('fill="#${red.toRadixString(16).padLeft(6, '0')}"'));
  });

  testWidgets('a picture keeps its proportions, with Shift it does not', (
    t,
  ) async {
    final board = await _open(t, [
      _node(
        'image',
        const Rect.fromLTWH(200, 200, 200, 100),
        kind: CanvasKind.image,
        image: _pixel,
      ),
      _node('shape', const Rect.fromLTWH(200, 500, 200, 100)),
    ]);
    Rect rect(String id) => board.document.byId[id]!.rect;
    Future<void> resize(String id, int handle, Offset by) async {
      board.select(ids: {id});
      await t.pumpAndSettle();
      await _drag(t, t.getCenter(_key('canvas-resize-$handle')), by);
    }

    await resize('image', 7, const Offset(100, 10));
    expect(rect('image').width, closeTo(300, 1));
    expect(rect('image').size.aspectRatio, closeTo(2, .001));
    await resize('image', 4, const Offset(-100, 0));
    expect(rect('image').width, closeTo(200, 1));
    expect(rect('image').size.aspectRatio, closeTo(2, .001));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await resize('image', 7, const Offset(0, 100));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(rect('image').width, closeTo(200, 1));
    expect(rect('image').height, closeTo(200, 1));

    await resize('shape', 7, const Offset(100, 10));
    expect(rect('shape').size.aspectRatio, isNot(closeTo(2, .1)));
  });

  testWidgets('the handle of a connector leaves its label free', (t) async {
    final board = await _open(
      t,
      [
        _node('a', const Rect.fromLTWH(100, 200, 120, 80)),
        _node('b', const Rect.fromLTWH(700, 200, 120, 80)),
        _node('c', const Rect.fromLTWH(100, 330, 120, 80)),
      ],
      edges: [
        CanvasEdge(
          id: 'wide',
          from: const CanvasAnchor('a', side: CanvasSide.right),
          to: const CanvasAnchor('b', side: CanvasSide.left),
          label: 'A label',
        ),
        CanvasEdge(
          id: 'short',
          from: const CanvasAnchor('a', side: CanvasSide.bottom),
          to: const CanvasAnchor('c', side: CanvasSide.top),
          label: 'Yes',
        ),
        CanvasEdge(
          id: 'plain',
          from: const CanvasAnchor('c', side: CanvasSide.right),
          to: const CanvasAnchor('b', side: CanvasSide.bottom),
        ),
      ],
    );
    final handle = _key('canvas-edge-midpoint');
    final font = AppTheme.build(
      Palettes.light,
    ).textTheme.bodyMedium?.fontFamily;
    for (final id in ['wide', 'short', 'plain']) {
      board.select(edge: id);
      await t.pumpAndSettle();
      final edge = board.selectedEdge!;
      final middle = edgeGeometry(board.document, edge)!.midpoint;
      final center = t.getCenter(handle);
      if (edge.label.isEmpty) {
        expect((center - _at(t, board, middle)).distance, lessThan(.5));
        continue;
      }
      final label = canvasLabelRect(edge, middle, font);
      final shown = Rect.fromPoints(
        _at(t, board, label.topLeft),
        _at(t, board, label.bottomRight),
      );
      expect(shown.overlaps(t.getRect(handle)), isFalse, reason: id);
      expect((center - shown.center).distance, lessThan(120), reason: id);
    }
    // It still bends the connector.
    board.select(edge: 'plain');
    await t.pumpAndSettle();
    await _drag(t, t.getCenter(handle), const Offset(0, 60));
    expect(board.selectedEdge!.bend, isNot(0));
  });

  testWidgets('handles make room on a small shape', (t) async {
    final board = await _open(t, [
      _node('small', const Rect.fromLTWH(400, 300, 30, 30)),
      _node('large', const Rect.fromLTWH(600, 300, 150, 90)),
    ]);
    int handles() => [
      for (var i = 0; i < 8; i++)
        if (_key('canvas-resize-$i').evaluate().isNotEmpty) i,
    ].length;
    board.select(ids: {'small'});
    await t.pumpAndSettle();
    expect(handles(), 4);
    board.select(ids: {'large'});
    await t.pumpAndSettle();
    expect(handles(), 8);
    expect(
      t
          .getRect(_key('canvas-anchor-right'))
          .overlaps(t.getRect(_key('canvas-resize-4'))),
      isFalse,
    );
  });

  group('menus', () {
    test('name the keys of a Mac', () {
      expect(canvasKeys('Ctrl+Shift+G', mac: false), 'Ctrl+Shift+G');
      expect(canvasKeys('Ctrl+Shift+G', mac: true), '⌘+Shift+G');
      expect(canvasKeys('Strg + Mausrad', mac: true), '⌘ + Mausrad');
      expect(canvasKeys('Alt+Enter', mac: true), '⌥+Enter');
      expect(canvasKeys('Del', mac: true), '⌫');
      expect(canvasKeys('Del', mac: false), 'Del');
    });

    testWidgets('offer grouping only where it does something', (t) async {
      final board = await _open(t, [
        for (final (i, id) in ['a', 'b', 'c'].indexed)
          _node(id, Rect.fromLTWH(300 + i * 120, 300, 100, 90)),
      ]);
      Future<(bool, bool)> open(Set<String> ids) async {
        board.select(ids: ids);
        await t.pumpAndSettle();
        await t.tapAt(
          _at(t, board, board.document.byId[ids.first]!.rect.center),
          buttons: kSecondaryMouseButton,
        );
        await t.pumpAndSettle();
        bool enabled(String label) => t
            .widget<AppMenuItem<String>>(
              find.ancestor(
                of: find.text(label),
                matching: find.byType(AppMenuItem<String>),
              ),
            )
            .enabled;
        final result = (enabled('Group'), enabled('Ungroup'));
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        return result;
      }

      expect(await open({'a'}), (false, false));
      expect(await open({'a', 'b'}), (true, false));
      board.group(true);
      expect(await open({'a', 'b'}), (false, true));
      expect(await open({'a', 'b', 'c'}), (true, true));
      final before = board.document;
      board
        ..select(ids: {'c'})
        ..group(false);
      expect(board.document, same(before));
    });

    testWidgets('use every icon once', (t) async {
      await _open(t, [_node('a', const Rect.fromLTWH(300, 300, 100, 90))]);
      final icons = [
        for (final tooltip in ['Snap to grid', 'Zoom to fit', 'Focus mode'])
          t
              .widget<Icon>(
                find
                    .descendant(
                      of: find.byTooltip(tooltip),
                      matching: find.byType(Icon),
                    )
                    .first,
              )
              .icon,
      ];
      await t.tap(_key('canvas-more'));
      await t.pumpAndSettle();
      final menu = [
        for (final icon in t.widgetList<Icon>(
          find.descendant(
            of: find.byType(AppMenuItem<String>),
            matching: find.byType(Icon),
          ),
        ))
          if (icon.icon != LucideIcons.check) icon.icon,
      ];
      expect(icons.toSet(), hasLength(3));
      expect(menu.toSet(), hasLength(menu.length));
    });
  });

  testWidgets('focus mode leaves only the board and puts the sidebar back', (
    t,
  ) async {
    final date = DateTime(2026, 9);
    final c = await pumpApp(
      t,
      notes: [
        textNote('a', 'Alpha'),
        Note(
          id: 'board',
          title: 'Board',
          body: CanvasDocument(
            nodes: [
              _node('left', const Rect.fromLTWH(0, 0, 150, 90)),
              _node('right', const Rect.fromLTWH(1500, 0, 150, 90)),
            ],
          ).encode(),
          kind: NoteKind.canvas,
          notebookId: 'inbox',
          createdAt: date,
          updatedAt: date,
        ),
      ],
    );
    final notes = c.read(openNoteProvider.notifier);
    notes.open('a');
    notes.open('board');
    await t.pumpAndSettle();
    double sidebar() => find.byType(Sidebar).evaluate().isEmpty
        ? 0
        : t.getTopLeft(_key('canvas-surface')).dx;
    expect(sidebar(), greaterThan(190));

    Future<void> enter() async {
      await t.tap(_key('canvas-focus'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(_key('canvas-surface')).dx, lessThan(2));
    }

    await enter();
    // The board uses the space that became free.
    final board = t.widget<CanvasEditor>(find.byType(CanvasEditor)).controller;
    final left = _at(t, board, Offset.zero).dx;
    final right = _at(t, board, const Offset(1650, 0)).dx;
    expect(left, closeTo(1280 - right, 3));
    expect(right - left, greaterThan(1100));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(sidebar(), greaterThan(190));
    expect(c.read(focusModeProvider), isFalse);

    // Going to a note ends it too, also when coming back.
    await enter();
    notes.open('a');
    await t.pumpAndSettle();
    expect(find.byType(Sidebar), findsOneWidget);
    notes.open('board');
    await t.pumpAndSettle();
    expect(sidebar(), greaterThan(190));
    expect(_key('canvas-outline-toggle'), findsOneWidget);

    // As does closing the canvas.
    await enter();
    notes.closeTab('board');
    await t.pumpAndSettle();
    expect(find.byType(Sidebar), findsOneWidget);
    await closeApp(t);
  });
}
