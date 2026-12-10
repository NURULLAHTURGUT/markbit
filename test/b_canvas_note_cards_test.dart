// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/features/canvas/canvas_export.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/canvas/canvas_note.dart';
import 'package:markbit/features/canvas/canvas_painters.dart';

import 'support/feature_library.dart';

void main() {
  test(
    'note card IDs round-trip in v1 and projected content reaches the outline and exports',
    () async {
      final legacy = CanvasDocument.decode(
        '{"version":1,"nodes":[{"id":"legacy","kind":"card","rect":[0,0,206,96]}]}',
      );
      expect(legacy.nodes.single.kind, CanvasKind.card);
      expect(legacy.nodes.single.noteId, isEmpty);
      final source = legacy.copyWith(
        nodes: [
          ...legacy.nodes,
          CanvasNode(
            id: 'reference',
            kind: CanvasKind.noteCard,
            rect: const Rect.fromLTWH(250, 0, 206, 96),
            title: 'Original title',
            noteId: 'note-id',
          ),
        ],
      );
      final decoded = CanvasDocument.decode(source.encode());
      expect(decoded.nodes.last.kind, CanvasKind.noteCard);
      expect(decoded.nodes.last.noteId, 'note-id');
      final rendered = decoded.resolveNoteCards(
        (id) => (title: 'Current title', snippet: 'Short text'),
        'Note not found',
      );
      expect(
        rendered.outline((key) => key),
        contains('Current title (Note card) — Short text'),
      );
      final assets = CanvasAssets();
      addTearDown(assets.dispose);
      final svg = await canvasSvg(rendered, Palettes.light, assets);
      expect(svg, contains('Current title'));
      expect(svg, contains('Short text'));
      final png = await canvasPng(rendered, Palettes.light, assets);
      final originalPng = await canvasPng(decoded, Palettes.light, assets);
      expect(png.take(4), [137, 80, 78, 71]);
      expect(listEquals(png, originalPng), isFalse);
      expect(decoded.nodes.last.description, isEmpty);
      expect(decoded.nodes.last.title, 'Original title');
    },
  );

  testWidgets(
    'searchable picker inserts a live note card and double-click opens its tab',
    (tester) async {
      tester.view.physicalSize = const Size(1130, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final date = DateTime(2026);
      final container = await featureLibrary([
        Note(
          id: 'board',
          title: 'Board',
          body: CanvasDocument().encode(),
          kind: NoteKind.canvas,
          createdAt: date,
          updatedAt: date,
        ),
        Note(
          id: 'linked',
          title: 'Planning notes',
          body: '# Milestones\n**First** step',
          createdAt: date,
          updatedAt: date,
        ),
      ]);
      addTearDown(container.dispose);
      container.read(openNoteProvider.notifier).open('board');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.build(Palettes.light),
            home: const Scaffold(body: CanvasNote(noteId: 'board')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('canvas-tool-insert-note')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'planning');
      await tester.pump();
      await tester.tap(find.text('Planning notes'));
      await tester.pumpAndSettle();
      final surface = find.byKey(const ValueKey('canvas-surface'));
      CanvasDocument shown() =>
          (tester.widget<CustomPaint>(surface).painter! as CanvasScenePainter)
              .document();
      expect(shown().nodes.single.description, 'Milestones First step');
      final node = shown().nodes.single;
      final center =
          tester.getTopLeft(surface) +
          shown().viewport.toScreen(node.rect.center);
      await tester.tapAt(center);
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(container.read(openNoteProvider).current, 'linked');
      expect(
        container.read(openNoteProvider).tabs,
        containsAll(['board', 'linked']),
      );

      container
          .read(libraryProvider.notifier)
          .updateContent(
            'linked',
            title: 'Renamed',
            body: 'Updated **snippet**',
          );
      await tester.pump();
      expect(shown().nodes.single.title, 'Renamed');
      expect(shown().nodes.single.description, 'Updated snippet');
      container.read(libraryProvider.notifier).deleteForever('linked');
      await tester.pump();
      expect(shown().nodes.single.title, 'Planning notes');
      expect(shown().nodes.single.description, 'Note not found');
    },
  );
}
