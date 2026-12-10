import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/note_history_store.dart';
import 'package:markbit/domain/markdown_utils.dart';
import 'package:markbit/domain/note_tasks.dart';
import 'package:markbit/domain/search_query.dart';

Note _note(String body, {String id = 'a', String title = 'A'}) => Note(
  id: id,
  title: title,
  body: body,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  test('word count matches counting non-space runs', () {
    for (final text in [
      '',
      '   ',
      'one',
      '  two words  ',
      'tabs\tand\nnew\r\nlines',
      'nbsp split and　ideographic',
      'ünïcödé wörds — dash',
    ]) {
      expect(
        wordCount(text),
        RegExp(r'\S+').allMatches(text).length,
        reason: text,
      );
    }
  });

  test(
    'a large note history is written and read back off the UI isolate',
    () async {
      final dir = await Directory.systemTemp.createTemp('markbit-history');
      addTearDown(() => dir.delete(recursive: true));
      final store = NoteHistoryStore(dir);
      final big = 'x' * (300 * 1024);
      await store.record(_note('$big 1'), force: true);
      await store.record(_note('$big 2'), force: true);
      final revisions = await store.read('a');
      expect(revisions.map((r) => r.note.body.substring(big.length)), [
        ' 1',
        ' 2',
      ]);
    },
  );

  test('tasks are parsed once per note version and stay read-only', () {
    final note = _note('- [ ] one\n- [x] two\n```\n- [ ] code\n```');
    final first = noteTasks(note);
    expect(first.map((t) => t.text), ['one', 'two']);
    expect(identical(noteTasks(note), first), isTrue);
    expect(() => first.add(first.first), throwsUnsupportedError);
    final edited = note.copyWith(body: '- [ ] three');
    expect(noteTasks(edited).single.text, 'three');
  });

  test('wiki binding leaves bodies without links untouched', () {
    const body = 'No links here.\n```\n[[not a link]]\n```';
    expect(
      identical(bindWikiLinks('plain text', (_) => 'x'), 'plain text'),
      isTrue,
    );
    expect(
      bindWikiLinks('See [[Other]].', (_) => 'id1'),
      'See [[id:id1|Other]].',
    );
    expect(bindWikiLinks(body, (_) => 'id1'), body);
  });

  test('typo matches give the same result when repeated', () {
    final query = SearchQuery.parse('fibonaci');
    final note = _note('A fibonacci sequence in three languages.');
    final first = query.match(note, tagNames: const [], notebookName: null);
    expect(first, greaterThan(0));
    expect(query.match(note, tagNames: const [], notebookName: null), first);
    expect(query.highlightWords(note), contains('fibonacci'));
  });
}
