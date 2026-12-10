// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/domain/note_crypto.dart';
import 'package:markbit/features/editor/note_info.dart';

import 'support/feature_library.dart';

Note _note(String id, String title, String body) => Note(
  id: id,
  title: title,
  body: body,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  testWidgets('shows link context and links the first plain mention', (
    tester,
  ) async {
    final target = _note('target', 'Café plan', '');
    final source = _note(
      'source',
      'Plain source',
      'A very useful CAFÉ PLAN today. Another café plan follows.',
    );
    final container = await featureLibrary([
      target,
      source,
      _note(
        'backlink',
        'Backlink source',
        'Before [[id:target|the plan]] after.',
      ),
      _note('prefix', 'No whole word', 'Décafé plan and café planner'),
      _note('inline', 'Inline code', '`Café plan` and [[Other|Café plan]]'),
      _note('fence', 'Fenced code', '```\nCafé plan\n```'),
      _note('trashed', 'Trashed source', 'Café plan').copyWith(trashed: true),
      _note(
        'canvas',
        'Canvas source',
        'Café plan',
      ).copyWith(kind: NoteKind.canvas),
      _note('code', 'Code source', 'Café plan').copyWith(kind: NoteKind.code),
      _note('locked', 'Locked source', 'Café plan').copyWith(
        lock: const NoteLock(
          salt: [],
          iterations: 1,
          nonce: [],
          cipherText: [],
          mac: [],
        ),
      ),
    ]);
    addTearDown(container.dispose);
    final opened = <String>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(Palettes.light),
          home: Scaffold(
            body: NoteInfo(note: target, body: '', onOpenNote: opened.add),
          ),
        ),
      ),
    );
    expect(find.text('Before the plan after.'), findsOneWidget);
    expect(find.text('Plain source'), findsNothing);
    await tester.tap(find.text('Unlinked mentions'));
    await tester.pumpAndSettle();
    expect(find.text(source.body), findsOneWidget);
    expect(find.text('Link'), findsOneWidget);
    await tester.tap(find.text('Plain source'));
    expect(opened, ['source']);

    final persistence = container.read(persistenceProvider);
    final library = container.read(libraryProvider.notifier);
    persistence.registerEditor(source, () {
      persistence.unregisterEditor(source);
      library.updateContent('source', body: 'New text. ${source.body}');
    });
    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    expect(
      container.read(libraryProvider).notes['source']!.body,
      'New text. A very useful [[id:target|Café plan]] today. Another café plan follows.',
    );
    expect(find.text('No unlinked mentions'), findsOneWidget);
    expect(opened, ['source']);
  });
}
