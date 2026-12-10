import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/library_notifier.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/note_attachment_service.dart';

Note _note(
  String id,
  String title, {
  bool trashed = false,
  NoteKind kind = NoteKind.markdown,
}) => Note(
  id: id,
  title: title,
  body: '',
  kind: kind,
  trashed: trashed,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  group('Library lookups', () {
    final lib = Library(
      notes: {
        for (final n in [
          _note('a', 'Plan'),
          _note('b', ' plan '),
          _note('c', 'Solo'),
          _note('d', 'Gone', trashed: true),
          _note('e', 'Board', kind: NoteKind.canvas),
        ])
          n.id: n,
      },
      notebooks: const [
        Notebook(id: 'nb', name: 'First'),
        Notebook(id: 'nb', name: 'Shadowed'),
      ],
      tags: const [Tag(id: 't', name: 'work', colorValue: 0)],
      templates: const [],
    );

    test('title lookups match the linear scan they replace', () {
      expect(lib.findNoteIdByTitle('PLAN'), 'a');
      expect(lib.uniqueNoteIdByTitle('plan'), isNull);
      expect(lib.uniqueNoteIdByTitle(' solo'), 'c');
      expect(lib.findNoteIdByTitle('Gone'), isNull);
      expect(lib.findNoteIdByTitle('Board'), isNull);
      expect(lib.findNoteIdByTitle('id:c'), 'c');
      expect(lib.findNoteIdByTitle('missing'), isNull);
    });

    test('notebook and tag lookups keep the first match', () {
      expect(lib.notebook('nb')!.name, 'First');
      expect(lib.notebook(null), isNull);
      expect(lib.tag('t')!.name, 'work');
      expect(lib.tag('x'), isNull);
    });

    test('a new library sees its own notes', () {
      final next = Library(
        notes: {...lib.notes, 'f': _note('f', 'Solo')},
        notebooks: lib.notebooks,
        tags: lib.tags,
        templates: lib.templates,
      );
      expect(lib.uniqueNoteIdByTitle('Solo'), 'c');
      expect(next.uniqueNoteIdByTitle('Solo'), isNull);
    });
  });

  group('Attachment names', () {
    test('shell-run types are blocked however they are spelled', () {
      for (final name in [
        'run.exe',
        'RUN.JS',
        'a.exe.',
        'a.exe  ',
        'invoice.pdf:evil.exe',
        'x.settingcontent-ms',
        'disk.iso',
        'link.url',
        'macro.vbe',
      ]) {
        expect(NoteAttachmentService.isBlocked(name), isTrue, reason: name);
      }
      for (final name in ['report.pdf', 'photo.JPG', 'notes.md', 'a.zip']) {
        expect(NoteAttachmentService.isBlocked(name), isFalse, reason: name);
      }
    });

    test('safe names keep the extension and drop path parts', () {
      expect(
        NoteAttachmentService.safeFileName('..\\..\\evil.txt'),
        'evil.txt',
      );
      expect(NoteAttachmentService.safeFileName('a/b:c?.pdf'), 'b_c_.pdf');
      expect(NoteAttachmentService.safeFileName('CON.txt'), '_CON.txt');
      final long = NoteAttachmentService.safeFileName('${'x' * 300}.docx');
      expect(long, endsWith('.docx'));
      expect(long.length, lessThanOrEqualTo(105));
    });
  });
}
