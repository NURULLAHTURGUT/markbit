import 'dart:convert';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/domain/note_tasks.dart';
import 'package:markbit/features/backdrop/ascii_backdrop.dart';
import 'package:markbit/features/backdrop/ascii_scenes.dart';
import 'package:markbit/features/canvas/canvas_editor.dart';
import 'package:markbit/features/canvas/canvas_model.dart';
import 'package:markbit/features/canvas/canvas_painters.dart';
import 'package:markbit/features/dialogs/task_dashboard.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repository implements LibraryRepository {
  @override
  String get location => 'memory';
  @override
  Future<void> saveNote(Note note) async {}
  @override
  Future<void> deleteNote(String id) async {}
  @override
  Future<void> saveMeta({
    required List<Notebook> notebooks,
    required List<Tag> tags,
    required List<NoteTemplate> templates,
  }) async {}
  @override
  Future<LibrarySnapshot> load() async => throw UnimplementedError();
}

Note _note(String id, String body) => Note(
  id: id,
  title: id,
  body: body,
  notebookId: 'inbox',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

LibrarySnapshot _snapshot(List<Note> notes) => LibrarySnapshot(
  notes: notes,
  notebooks: const [Notebook(id: 'inbox', name: 'Inbox', isInbox: true)],
  tags: const [],
  templates: const [],
  isFresh: false,
);

Future<ProviderContainer> _container(LibrarySnapshot snapshot) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryRepositoryProvider.overrideWithValue(_Repository()),
      initialLibraryProvider.overrideWithValue(snapshot),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('the startup note list is released once the library has it', () async {
    final handed = _snapshot([_note('a', 'A'), _note('b', 'B')]).handOver();
    final c = await _container(handed);
    expect(c.read(libraryProvider).notes.keys, {'a', 'b'});
    expect(handed.notes, isEmpty);

    // Snapshots that were not handed over (tests, const lists) stay intact.
    final kept = _snapshot([_note('c', 'C')]);
    final other = await _container(kept);
    expect(other.read(libraryProvider).notes.keys, {'c'});
    expect(kept.notes, hasLength(1));
  });

  testWidgets('canvas pictures no board shows any more are freed', (
    tester,
  ) async {
    final png = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.red, BlendMode.src);
      final image = await recorder.endRecording().toImage(8, 8);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return base64Encode(data!.buffer.asUint8List());
    });
    final assets = CanvasAssets();
    addTearDown(assets.dispose);
    final node = canvasNewNode(
      CanvasKind.image,
      Offset.zero,
    ).copyWith(image: png);
    await tester.runAsync(() => assets.load(CanvasDocument(nodes: [node])));
    expect(assets.images, contains(png));

    assets.prune([node]);
    expect(assets.images, contains(png));
    assets.prune(const []);
    expect(assets.images, isEmpty);
  });

  testWidgets('an in-app reminder fires at its due time without polling', (
    tester,
  ) async {
    final due = DateTime.now().add(const Duration(seconds: 2));
    final plain = _note('n', '- [ ] Pay rent');
    final body = changeTask(
      plain,
      noteTasks(plain).single,
      due: due,
      setDate: true,
    );
    final c = await _container(_snapshot([plain.copyWith(body: body)]));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.build(Palettes.light),
          home: const Scaffold(body: TaskReminderHost(child: SizedBox())),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Pay rent'), findsNothing);
    // Real time has to pass for the task to be due; the timer is fake.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3200)),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.textContaining('Pay rent'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 15));
  });

  for (final (opacity, animates) in [(0.0, false), (1.0, true)]) {
    testWidgets('a backdrop at opacity $opacity animates: $animates', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AsciiBackdrop(
            kind: AsciiSceneKind.clouds,
            color: Colors.white,
            opacity: opacity,
          ),
        ),
      );
      await tester.pump();
      // Let time pass without drawing: a running backdrop asks for a frame.
      final binding = tester.binding as AutomatedTestWidgetsFlutterBinding;
      await binding.delayed(const Duration(milliseconds: 200));
      expect(tester.binding.hasScheduledFrame, animates);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
