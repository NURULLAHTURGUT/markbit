import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryRepository implements LibraryRepository {
  final notes = <String, Note>{};
  final deleted = <String>[];
  @override
  String get location => 'memory';
  @override
  Future<void> saveNote(Note note) async => notes[note.id] = note;
  @override
  Future<void> deleteNote(String id) async {
    deleted.add(id);
    notes.remove(id);
  }

  @override
  Future<void> saveMeta({
    required List<Notebook> notebooks,
    required List<Tag> tags,
    required List<NoteTemplate> templates,
  }) async {}
  @override
  Future<LibrarySnapshot> load() async => LibrarySnapshot(
    notes: notes.values.toList(),
    notebooks: [],
    tags: [],
    templates: [],
    isFresh: false,
  );
}

Note _note(String id, {String title = '', String body = ''}) => Note(
  id: id,
  title: title,
  body: body,
  notebookId: 'inbox',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  late _MemoryRepository repository;
  late ProviderContainer c;

  Future<ProviderContainer> container({List<Note> notes = const []}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        libraryRepositoryProvider.overrideWithValue(repository),
        initialLibraryProvider.overrideWithValue(
          LibrarySnapshot(
            notes: notes,
            notebooks: [
              const Notebook(id: 'inbox', name: 'Inbox', isInbox: true),
            ],
            tags: [],
            templates: [],
            isFresh: false,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() async {
    repository = _MemoryRepository();
    c = await container(notes: [_note('kept', title: 'Kept')]);
    c.read(openNoteProvider.notifier).open('kept');
  });

  test('a new blank note is never written to disk', () async {
    final note = c.read(libraryProvider.notifier).createNote();
    c.read(openNoteProvider.notifier).open(note.id);
    await c.read(persistenceProvider).flush();
    expect(repository.notes, isNot(contains(note.id)));
    expect(c.read(libraryProvider).notes, contains(note.id));
  });

  test('closing the tab of a blank note discards it', () async {
    final note = c.read(libraryProvider.notifier).createNote();
    c.read(openNoteProvider.notifier).open(note.id);
    c.read(openNoteProvider.notifier).closeTab(note.id);
    await c.read(persistenceProvider).flush();
    expect(c.read(libraryProvider).notes, isNot(contains(note.id)));
    expect(repository.notes, isNot(contains(note.id)));
  });

  test('leaving a blank note for another note drops it and its tab', () {
    final note = c.read(libraryProvider.notifier).createNote();
    c.read(openNoteProvider.notifier).open(note.id);
    c.read(openNoteProvider.notifier).open('kept');
    expect(c.read(libraryProvider).notes, isNot(contains(note.id)));
    expect(c.read(openNoteProvider).tabs, isNot(contains(note.id)));
    expect(c.read(openNoteProvider).current, 'kept');
  });

  test('a note that gets a title is saved and kept', () async {
    final library = c.read(libraryProvider.notifier);
    final note = library.createNote();
    c.read(openNoteProvider.notifier).open(note.id);
    library.updateContent(note.id, title: 'Shopping');
    c.read(openNoteProvider.notifier).open('kept');
    c.read(openNoteProvider.notifier).closeTab(note.id);
    await c.read(persistenceProvider).flush();
    expect(repository.notes[note.id]?.title, 'Shopping');
    expect(c.read(libraryProvider).notes, contains(note.id));
  });

  test('a cover alone makes a note worth keeping', () {
    expect(_note('x').isBlank, isTrue);
    expect(_note('x').copyWith(coverImage: 'cover.png').isBlank, isFalse);
    expect(_note('x').copyWith(starred: true).isBlank, isFalse);
    expect(_note('x', body: '  \n ').isBlank, isTrue);
  });

  test('blank notes saved by older versions are removed on load', () async {
    repository = _MemoryRepository();
    final old = _note('old');
    repository.notes['old'] = old;
    final loaded = await container(
      notes: [
        old,
        _note('real', body: 'Hi'),
      ],
    );
    expect(loaded.read(libraryProvider).notes, contains('old'));
    await Future<void>.delayed(Duration.zero);
    await loaded.read(persistenceProvider).flush();
    expect(loaded.read(libraryProvider).notes, isNot(contains('old')));
    expect(loaded.read(libraryProvider).notes, contains('real'));
    expect(repository.deleted, contains('old'));
  });
}
