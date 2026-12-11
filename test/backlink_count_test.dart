import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/library_notifier.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';

void main() {
  final now = DateTime(2026);
  Note note(String id, String title, String body) =>
      Note(id: id, title: title, body: body, createdAt: now, updatedAt: now);
  Library library(Iterable<Note> notes) => Library(
    notes: {for (final n in notes) n.id: n},
    notebooks: const [Notebook(id: 'inbox', name: 'Inbox', isInbox: true)],
    tags: const [],
    templates: const [],
  );

  test('backlink count follows edits, trash and renames', () {
    final target = note('t', 'Target', 'body');
    var lib = library([
      target,
      note('a', 'A', 'See [[Target]]'),
      note('b', 'B', 'nothing'),
      note('c', 'C', '[x](markbit://note/t)'),
    ]);
    int expected(Library lib, Note n) => lib.backlinkReferencesTo(n).length;
    expect(lib.backlinkCount(target), 2);

    // A note that starts linking is counted on the next library.
    lib = lib.copyWith(
      notes: {
        ...lib.notes,
        'b': lib.notes['b']!.copyWith(body: '[[Target]]'),
      },
    );
    expect(lib.backlinkCount(target), 3);

    // Trashed and deleted sources drop out.
    lib = lib.copyWith(
      notes: {...lib.notes, 'a': lib.notes['a']!.copyWith(trashed: true)}
        ..remove('c'),
    );
    expect(lib.backlinkCount(target), expected(lib, target));
    expect(lib.backlinkCount(target), 1);

    // Renaming the target searches every note again for the new title.
    final renamed = target.copyWith(title: 'Other');
    lib = lib.copyWith(notes: {...lib.notes, 't': renamed});
    expect(lib.backlinkCount(renamed), 0);
    expect(lib.backlinkCount(renamed), expected(lib, renamed));
  });
}
