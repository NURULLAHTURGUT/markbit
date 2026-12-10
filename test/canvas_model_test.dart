import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/library_notifier.dart';
import 'package:markbit/data/export_service.dart';
import 'package:markbit/data/html_export.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/domain/markdown_utils.dart';
import 'package:markbit/domain/note_tasks.dart';
import 'package:markbit/domain/search_query.dart';
import 'package:markbit/features/canvas/canvas_controller.dart';
import 'package:markbit/features/canvas/canvas_geometry.dart';
import 'package:markbit/features/canvas/canvas_layout.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/canvas/canvas_sql.dart';
import 'package:markbit/features/canvas/canvas_templates.dart';

void main() {
  test('viewport changes reuse node data and preserve the selection', () {
    final document = CanvasTemplate.database.build((s) => s);
    final controller = CanvasController(document);
    addTearDown(controller.dispose);
    controller.select(ids: {document.nodes.first.id});
    var scenes = 0, views = 0, edits = 0;
    controller.sceneChanges.addListener(() => scenes++);
    controller.viewportChanges.addListener(() => views++);
    controller.onEdit = () => edits++;
    final index = document.byId;
    final bounds = document.bounds;
    controller.view(const CanvasViewport(offset: Offset(10, 20), zoom: 2));
    expect(controller.document.byId, same(index));
    expect(controller.document.bounds, same(bounds));
    expect(controller.selectedNode, same(document.nodes.first));
    expect(controller.canUndo, isFalse);
    expect((scenes, views, edits), (0, 1, 1));

    controller.commit(controller.document.copyWith(nodes: const []));
    expect(controller.document.byId, isEmpty);
    expect(controller.selection, isEmpty);
    expect((scenes, views, edits), (1, 1, 2));
  });

  test('versioned canvas JSON keeps nodes, column anchors and viewport', () {
    final document = CanvasTemplate.database
        .build((s) => s)
        .copyWith(
          viewport: const CanvasViewport(offset: Offset(-43, 156), zoom: 2.4),
          snapToGrid: true,
        );
    final encoded = document.encode();
    final decoded = CanvasDocument.decode(encoded);
    expect(decoded.encode(), encoded);
    expect(decoded.viewport.offset, const Offset(-43, 156));
    expect(decoded.edges.first.from.column, isNotNull);
    expect(decoded.snapToGrid, isTrue);
    expect(
      () => CanvasDocument.decode(
        encoded.replaceFirst('"version":1', '"version":2'),
      ),
      throwsFormatException,
    );
    expect(CanvasDocument.tryDecode('broken'), isNull);
  });

  test(
    'elbow leaves outward, stays orthogonal and bends around its endpoints',
    () {
      const a = Rect.fromLTWH(0, 0, 100, 100);
      const b = Rect.fromLTWH(220, 20, 100, 100);
      final route = elbowPoints(
        a.centerLeft,
        b.centerLeft,
        CanvasSide.left,
        CanvasSide.left,
        a,
        b,
      );
      expect(route.first, a.centerLeft);
      expect(route.last, b.centerLeft);
      expect(route[1].dx, lessThan(a.left));
      for (var i = 1; i < route.length; i++) {
        final start = route[i - 1], end = route[i];
        expect(start.dx == end.dx || start.dy == end.dy, isTrue);
        expect(a.deflate(.01).contains(Offset.lerp(start, end, .5)!), isFalse);
        expect(b.deflate(.01).contains(Offset.lerp(start, end, .5)!), isFalse);
      }
      expect(
        roundedElbow(route).computeMetrics().single.length,
        greaterThan(200),
      );
    },
  );

  test('snap yields edge guides, spacing guides and grid fallback', () {
    final (correction, guides) = snapCanvas(
      const Rect.fromLTWH(104, 26, 70, 40),
      [const Rect.fromLTWH(100, 105, 70, 40)],
    );
    expect(correction.dx, -4);
    expect(guides.single.from.dx, 100);
    final (spacing, equalGuides) = snapCanvas(
      const Rect.fromLTWH(146, 5, 50, 40),
      [const Rect.fromLTWH(0, 0, 50, 50), const Rect.fromLTWH(72, 0, 50, 50)],
      tolerance: 3,
    );
    expect(spacing.dx, -2);
    expect(equalGuides.any((g) => g.from.dy == 25 && g.to.dy == 25), isTrue);
    expect(
      snapCanvas(const Rect.fromLTWH(43, 16, 50, 40), [], grid: true).$1,
      const Offset(-3, 4),
    );
  });

  test(
    'imports quoted SQLite, MySQL and PostgreSQL tables and reports unsupported statements',
    () {
      final result = importCanvasSql(
        '''
-- independent tables and two kinds of references
CREATE TABLE public.accounts ("id" INTEGER NOT NULL, email TEXT, PRIMARY KEY(id), UNIQUE(email));
CREATE TABLE [payments] (id INTEGER PRIMARY KEY, account_id INTEGER REFERENCES public.accounts(id),
  amount DECIMAL(10, 2) NOT NULL);
CREATE TABLE %orders% (%id% INTEGER PRIMARY KEY, %buyer% INTEGER NOT NULL,
  CONSTRAINT %fk% FOREIGN KEY (%buyer%) REFERENCES public.accounts(%id%)) ENGINE=InnoDB;
CREATE INDEX ignored ON payments (amount);
this is junk;
'''
            .replaceAll('%', String.fromCharCode(96)),
      );
      final doc = result.document;
      expect(result.skipped, 2);
      expect(
        doc.nodes.map((n) => n.title),
        containsAll(['public.accounts', 'payments', 'orders']),
      );
      expect(doc.nodes.first.columns.first.primary, isTrue);
      expect(doc.nodes.first.columns[1].unique, isTrue);
      expect(doc.edges, hasLength(2));
      expect(
        doc.edges.every((e) => e.from.column != null && e.to.column != null),
        isTrue,
      );
      expect(doc.nodes[1].columns[2].type, 'DECIMAL(10, 2)');
      for (final dialect in CanvasSqlDialect.values) {
        final again = importCanvasSql(exportCanvasSql(doc, dialect));
        expect(again.skipped, 0, reason: dialect.label);
        expect(again.document.nodes, hasLength(3));
        expect(again.document.edges, hasLength(2));
        expect(again.document.nodes[2].columns[1].nullable, isFalse);
      }
      expect(importCanvasSql('CREATE TABLE invalid (').document.nodes, isEmpty);
    },
  );

  test('compound keys and cyclic relationships survive SQL export', () {
    final initial = importCanvasSql('''
CREATE TABLE left_table (a INTEGER, b INTEGER, ref INTEGER,
  PRIMARY KEY (b, a), FOREIGN KEY (ref) REFERENCES right_table(id));
CREATE TABLE right_table (id INTEGER PRIMARY KEY, x INTEGER, y INTEGER,
  UNIQUE (x, y), FOREIGN KEY (x, y) REFERENCES left_table);
''');
    expect(initial.skipped, 0);
    expect(initial.document.edges, hasLength(3));
    for (final dialect in CanvasSqlDialect.values) {
      final sql = exportCanvasSql(initial.document, dialect);
      expect(sql, contains('PRIMARY KEY ('));
      expect(sql.contains('ALTER TABLE'), dialect != CanvasSqlDialect.sqlite);
      final next = importCanvasSql(sql);
      expect(next.skipped, 0, reason: dialect.label);
      expect(next.document.edges, hasLength(3));
      final left = next.document.nodes.firstWhere(
        (n) => n.title == 'left_table',
      );
      final right = next.document.nodes.firstWhere(
        (n) => n.title == 'right_table',
      );
      expect(left.primaryColumns.map((c) => c.name), ['b', 'a']);
      expect(right.uniqueGroups.single, hasLength(2));
      final compound = next.document.edges
          .where((e) => e.relationship != null)
          .toList();
      expect(compound, hasLength(2));
      expect(compound.first.relationship, compound.last.relationship);
    }
  });

  test('automatic graph and grid layouts do not overlap their nodes', () {
    final original = CanvasTemplate.database.build((s) => s);
    for (final data in [original, original.copyWith(edges: [])]) {
      final nodes = layoutCanvas(data, {}).nodes;
      for (var i = 0; i < nodes.length; i++) {
        for (var j = i + 1; j < nodes.length; j++) {
          expect(nodes[i].rect.overlaps(nodes[j].rect), isFalse);
        }
      }
    }
  });

  test(
    'canvas outline feeds search and note export while tasks ignore diagrams',
    () {
      final doc = CanvasTemplate.database.build((s) => s);
      final canvas = Note(
        id: 'board',
        title: 'Data model',
        body: doc.encode(),
        kind: NoteKind.canvas,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(
        canvas.readableBody,
        contains('customers.id → orders.customer_id'),
      );
      expect(canvas.readableBody, contains('email TEXT UNIQUE'));
      expect(NoteDigest.of(canvas).snippet, 'Canvas · 3 items');
      expect(
        SearchQuery.parse(
          'customer_id',
        ).match(canvas, tagNames: [], notebookName: null),
        greaterThanOrEqualTo(0),
      );
      expect(
        SearchQuery.parse(
          'viewport',
        ).match(canvas, tagNames: [], notebookName: null),
        -1,
      );
      expect(
        ExportService.fileContent(
          canvas,
          const Library(notes: {}, notebooks: [], tags: [], templates: []),
        ),
        contains('quantity'),
      );
      expect(HtmlExport.page(canvas), contains('customer_id'));
      expect(HtmlExport.page(canvas), isNot(contains('"version":1')));
      expect(noteTasks(canvas), isEmpty);
    },
  );

  test('history retains at least 200 edits and records a drag as one edit', () {
    final c = CanvasController(CanvasDocument());
    addTearDown(c.dispose);
    final n = CanvasNode(
      kind: CanvasKind.rectangle,
      rect: const Rect.fromLTWH(10, 20, 90, 50),
    );
    c.insert(n);
    for (var i = 0; i < 201; i++) {
      c.updateNode(c.selectedNode!.copyWith(title: '$i'));
    }
    c.beginGesture();
    c.nudge(const Offset(5, 0));
    c.nudge(const Offset(5, 0));
    c.endGesture();
    c.undo();
    expect(c.selectedNode!.rect, n.rect);
    c.redo();
    expect(c.selectedNode!.rect.left, n.rect.left + 10);
    for (var i = 0; i < 201; i++) {
      expect(c.canUndo, isTrue);
      c.undo();
    }
  });
}
