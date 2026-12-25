import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/features/canvas/canvas_controller.dart';
import 'package:markbit/features/canvas/canvas_editor.dart';
import 'package:markbit/features/canvas/canvas_export.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/canvas/canvas_painters.dart';
import 'package:path/path.dart' as p;

import 'support/app_driver.dart';
import 'support/file_drag.dart';

const _hint = 'Drop to add to the canvas';

/// An uncompressed picture, the way Windows keeps screenshots.
Uint8List _bmp(int width, int height) {
  final row = (width * 3 + 3) & ~3;
  final data = ByteData(54 + row * height);
  data
    ..setUint16(0, 0x424D)
    ..setUint32(2, data.lengthInBytes, Endian.little)
    ..setUint32(10, 54, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, width, Endian.little)
    ..setInt32(22, height, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little)
    ..setUint32(34, row * height, Endian.little);
  return data.buffer.asUint8List()..fillRange(54, 54 + row * height, 120);
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('markbit_canvas'));
  tearDown(() => folder.deleteSync(recursive: true));
  String file(String name, List<int> bytes) {
    final path = p.join(folder.path, name);
    File(path).writeAsBytesSync(bytes);
    return path;
  }

  Future<(ProviderContainer, CanvasController)> openBoard(
    WidgetTester t, {
    double pixelRatio = 1,
    double zoom = 1,
    CanvasDocument? board,
  }) async {
    final date = DateTime(2026, 9);
    final c = await pumpApp(
      t,
      notes: [
        textNote('a', 'Alpha'),
        Note(
          id: 'board',
          title: 'Board',
          body: (board ?? CanvasDocument()).encode(),
          kind: NoteKind.canvas,
          notebookId: 'inbox',
          createdAt: date,
          updatedAt: date,
        ),
      ],
      pixelRatio: pixelRatio,
      zoom: zoom,
    );
    c.read(openNoteProvider.notifier).open('board');
    await t.pumpAndSettle();
    final editor = t.widget<CanvasEditor>(find.byType(CanvasEditor));
    return (c, editor.controller);
  }

  /// Where a point of the window is on the board.
  Offset world(WidgetTester t, CanvasController board, Offset at) {
    final box = t.renderObject<RenderBox>(
      find.byKey(const ValueKey('canvas-surface')),
    );
    return board.document.viewport.toWorld(box.globalToLocal(at));
  }

  for (final (payload, ratio, zoom) in [
    (DropPayload.windows, 1.0, 1.0),
    (DropPayload.windows, 1.5, 1.25),
    (DropPayload.macos, 2.0, .8),
    (DropPayload.linux, 1.0, 1.0),
  ]) {
    testWidgets('a picture from ${payload.name} lands on the canvas at pixel '
        'ratio $ratio and zoom $zoom', (t) async {
      final (c, board) = await openBoard(t, pixelRatio: ratio, zoom: zoom);
      final path = file('Ekran görüntüsü 1.BMP', _bmp(800, 400));
      const at = Offset(900, 450);
      final expected = world(t, board, at);
      await dropFiles(
        t,
        [path],
        at: at,
        payload: payload,
        until: () => board.document.nodes.isNotEmpty,
      );
      final picture = board.document.nodes.single;
      expect(picture.kind, CanvasKind.image);
      expect(picture.rect.size, const Size(360, 180));
      expect((picture.rect.center - expected).distance, lessThan(1));
      expect(board.selection, {picture.id});
      expect(base64Decode(picture.image).take(4), [137, 80, 78, 71]);
      // Nothing was imported, and the board is still open.
      expect(c.read(libraryProvider).notes, hasLength(2));
      expect(c.read(openNoteIdProvider), 'board');
      expect(find.byKey(const ValueKey('file-drop-hint')), findsNothing);
      board.undo();
      expect(board.document.nodes, isEmpty);
      await closeApp(t);
    });
  }

  testWidgets('several pictures keep their proportions, sit side by side and '
      'are one step to undo', (t) async {
    final (_, board) = await openBoard(t);
    await dropFiles(
      t,
      [
        file('wide.bmp', _bmp(200, 100)),
        file('tall.bmp', _bmp(300, 900)),
        file('dot.bmp', _bmp(4, 4)),
        file('last.bmp', _bmp(90, 60)),
      ],
      at: const Offset(900, 450),
      until: () => board.document.nodes.length == 4,
    );
    final nodes = board.document.nodes;
    expect(
      [for (final n in nodes) n.rect.size],
      const [Size(200, 100), Size(120, 360), Size(48, 48), Size(90, 60)],
    );
    for (final (i, a) in nodes.indexed) {
      for (final b in nodes.skip(i + 1)) {
        expect(a.rect.overlaps(b.rect), isFalse);
      }
    }
    expect(board.selection, hasLength(4));
    board.undo();
    expect(board.document.nodes, isEmpty);
    await closeApp(t);
  });

  testWidgets('a picture dropped on a section belongs to it', (t) async {
    final section = canvasNewNode(
      CanvasKind.section,
      Offset.zero,
      rect: const Rect.fromLTWH(0, 0, 900, 700),
    );
    final (_, board) = await openBoard(
      t,
      board: CanvasDocument(nodes: [section]),
    );
    await dropFiles(
      t,
      [file('a.bmp', _bmp(20, 20))],
      at: const Offset(900, 450),
      until: () => board.document.nodes.length == 2,
    );
    expect(board.document.nodes.last.parent, section.id);
    await closeApp(t);
  });

  testWidgets('the hint says what happens, Markdown still opens as a note', (
    t,
  ) async {
    final (c, board) = await openBoard(t);
    await dragFiles(t, 'entered', [900.0, 450.0]);
    await dragFiles(t, 'updated', [900.0, 450.0]);
    await t.pump();
    expect(find.text(_hint), findsOneWidget);
    final hint = t.getRect(find.byKey(const ValueKey('file-drop-hint')));
    final surface = t.getRect(find.byKey(const ValueKey('canvas-surface')));
    expect(hint, surface);
    await dragFiles(t, 'updated', [60.0, 450.0]);
    await t.pump();
    expect(find.text(_hint), findsNothing);
    expect(find.text('Drop to open as a note'), findsOneWidget);
    await dragFiles(t, 'exited', null);
    await t.pump();

    // Together: the picture stays here and the text opens.
    await dropFiles(
      t,
      [file('Plan.md', utf8.encode('Text')), file('a.bmp', _bmp(20, 20))],
      at: const Offset(900, 450),
      until: () => c.read(libraryProvider).notes.length == 3,
    );
    expect(board.document.nodes.single.kind, CanvasKind.image);
    expect(c.read(noteProvider(c.read(openNoteIdProvider)!))!.title, 'Plan');
    await closeApp(t);
    expect(
      CanvasDocument.decode(c.read(noteProvider('board'))!.body).nodes,
      hasLength(1),
    );
  });

  testWidgets('damaged and unknown pictures say so and add nothing', (t) async {
    final (c, board) = await openBoard(t);
    await dropFiles(
      t,
      [file('logo.svg', utf8.encode('<svg/>'))],
      at: const Offset(900, 450),
      until: () => find
          .text('Use a PNG, JPEG, WebP, GIF or BMP image.')
          .evaluate()
          .isNotEmpty,
    );
    expect(
      find.text('Use a PNG, JPEG, WebP, GIF or BMP image.'),
      findsOneWidget,
    );
    // Messages wait for each other.
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    await dropFiles(
      t,
      [file('broken.png', utf8.encode('nothing'))],
      at: const Offset(900, 450),
      until: () =>
          find.text('Could not open this image.').evaluate().isNotEmpty,
    );
    expect(find.text('Could not open this image.'), findsOneWidget);
    expect(board.document.nodes, isEmpty);
    expect(c.read(libraryProvider).notes, hasLength(2));
    await closeApp(t);
  });

  testWidgets('nothing can be dropped on the canvas in focus mode', (t) async {
    final (_, board) = await openBoard(
      t,
      board: CanvasDocument(
        nodes: [canvasNewNode(CanvasKind.rectangle, const Offset(100, 100))],
      ),
    );
    await t.tap(find.byTooltip('Focus mode'));
    await t.pumpAndSettle();
    await dropFiles(t, [
      file('a.bmp', _bmp(20, 20)),
    ], at: const Offset(900, 450));
    expect(board.document.nodes, hasLength(1));
    await closeApp(t);
  });

  group('a text box', () {
    CanvasNode text({
      CanvasTone fill = CanvasTone.none,
      CanvasTone stroke = CanvasTone.none,
    }) => CanvasNode(
      id: 'text',
      kind: CanvasKind.text,
      rect: const Rect.fromLTWH(0, 0, 160, 60),
      title: 'Hello',
      style: CanvasStyle(fill: fill, stroke: stroke),
    );

    test('has no box at first, also on boards from older versions', () {
      final fresh = canvasNewNode(CanvasKind.text, Offset.zero);
      expect(fresh.hasBox, isFalse);
      final old = CanvasDocument.decode(
        '{"version":1,"nodes":[{"id":"t","kind":"text","rect":[0,0,90,32],'
        '"title":"Hi","style":{"fill":"neutral","stroke":"neutral"}},'
        '{"id":"r","kind":"rectangle","rect":[0,90,90,32]}]}',
      );
      expect(old.nodes.first.hasBox, isFalse);
      expect(old.nodes.last.style.stroke, CanvasTone.neutral);
      // Colours chosen since then stay, also plain ones.
      for (final node in [
        text(fill: CanvasTone.amber),
        text(stroke: CanvasTone.neutral),
        text(fill: CanvasTone.neutral, stroke: CanvasTone.red),
      ]) {
        final copy = CanvasDocument.decode(
          CanvasDocument(nodes: [node]).encode(),
        ).nodes.single;
        expect(copy.style.fill, node.style.fill);
        expect(copy.style.stroke, node.style.stroke);
      }
    });

    testWidgets('draws its colours on the canvas and in exports', (t) async {
      final assets = CanvasAssets();
      addTearDown(assets.dispose);
      Future<int> corner(CanvasNode node) async => (await t.runAsync(() async {
        final png = await canvasPng(
          CanvasDocument(nodes: [node]),
          Palettes.light,
          assets,
          background: false,
        );
        final codec = await ui.instantiateImageCodec(png);
        final image = (await codec.getNextFrame()).image;
        final data = await image.toByteData();
        // Inside the box, away from the words in its middle.
        final x = image.width ~/ 2, y = (image.height * .36).round();
        return data!.getUint32((y * image.width + x) * 4);
      }))!;
      final plain = await corner(text());
      final amber = await corner(text(fill: CanvasTone.amber));
      final blue = await corner(text(fill: CanvasTone.blue));
      expect({plain, amber, blue}, hasLength(3));

      Future<String> svg(CanvasNode node) async => (await t.runAsync(
        () => canvasSvg(CanvasDocument(nodes: [node]), Palettes.light, assets),
      ))!;
      expect(await svg(text()), isNot(contains('stroke-linejoin')));
      expect(
        await svg(text(fill: CanvasTone.amber)),
        contains('stroke-linejoin'),
      );
    });

    testWidgets('takes a fill from its properties and the colour menu', (
      t,
    ) async {
      t.view.physicalSize = const Size(1130, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final board = CanvasController(CanvasDocument(nodes: [text()]));
      addTearDown(board.dispose);
      board.select(ids: {'text'});
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(Palettes.light),
          home: Scaffold(
            body: CanvasEditor(controller: board, title: 'Editor'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Colour'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Green'));
      await t.pumpAndSettle();
      expect(board.document.nodes.single.style.fill, CanvasTone.green);

      await t.tap(find.byTooltip('Show properties').first);
      await t.pumpAndSettle();
      expect(find.text('Fill'), findsOneWidget);
      expect(find.text('Corners'), findsOneWidget);
      // The first row of colours is the fill, the second the stroke.
      await t.tap(find.byTooltip('Amber').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Red').at(1));
      await t.pumpAndSettle();
      final style = board.document.nodes.single.style;
      expect((style.fill, style.stroke), (CanvasTone.amber, CanvasTone.red));
      board
        ..undo()
        ..undo()
        ..undo();
      expect(board.document.nodes.single.hasBox, isFalse);
    });
  });
}
