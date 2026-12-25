import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> featureLibrary(
  List<Note> notes, {
  List<Notebook> notebooks = const [
    Notebook(id: 'inbox', name: 'Inbox', isInbox: true),
  ],
  List<NoteTemplate> templates = const [],
  String? noteWindow,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final snapshot = LibrarySnapshot(
    notes: notes,
    notebooks: notebooks,
    tags: const [],
    templates: templates,
    isFresh: false,
  );
  return ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      initialLibraryProvider.overrideWithValue(snapshot),
      libraryRepositoryProvider.overrideWithValue(_MemoryRepository(snapshot)),
      noteWindowProvider.overrideWithValue(noteWindow),
    ],
  );
}

class _MemoryRepository implements LibraryRepository {
  _MemoryRepository(this.snapshot);

  final LibrarySnapshot snapshot;

  @override
  String get location => 'memory';

  @override
  Future<LibrarySnapshot> load() async => snapshot;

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
}
