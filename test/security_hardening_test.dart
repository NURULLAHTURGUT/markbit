import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/data/html_sanitizer.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/note_attachment_service.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/domain/note_crypto.dart';
import 'package:path/path.dart' as p;

final _now = DateTime(2026, 12, 10);

NoteLock _lock({int iterations = 1000}) => NoteLock(
  salt: List.filled(16, 1),
  iterations: iterations,
  nonce: List.filled(12, 2),
  cipherText: List.filled(8, 3),
  mac: List.filled(16, 4),
);

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('markbit-security');
    await Directory(p.join(root.path, 'notes')).create();
  });
  tearDown(() => root.delete(recursive: true));

  test('locking a note leaves no plain-text copy next to it', () async {
    final repo = FileLibraryRepository(root);
    final plain = Note(
      id: 'diary',
      title: 'Diary',
      body: 'my secret plans',
      createdAt: _now,
      updatedAt: _now,
    );
    await repo.saveNote(plain);
    await repo.saveNote(plain.copyWith(body: 'my secret plans, edited'));
    final file = p.join(root.path, 'notes', 'diary.json');
    expect(File('$file.bak').existsSync(), isTrue);

    await repo.saveNote(plain.copyWith(body: '', lock: _lock()));
    await repo.flush();
    for (final suffix in ['', '.bak', '.tmp', '.corrupt']) {
      final f = File('$file$suffix');
      if (f.existsSync()) {
        expect(f.readAsStringSync(), isNot(contains('secret')), reason: suffix);
      }
    }
    expect(File('$file.bak').existsSync(), isFalse);
  });

  test('a cover pointing outside the library is ignored on load', () async {
    final outside = File(p.join(root.path, 'private.png'))
      ..writeAsBytesSync([1, 2, 3]);
    final note = Note(
      id: 'synced',
      title: 'Synced',
      body: 'x',
      createdAt: _now,
      updatedAt: _now,
      coverImage: outside.uri.toString(),
    );
    File(
      p.join(root.path, 'notes', 'synced.json'),
    ).writeAsStringSync(jsonEncode(note.toJson()));
    final loaded = await FileLibraryRepository(root).load();
    expect(loaded.notes.single.coverImage, isNull);
  });

  test('a stored lock may not ask for an absurd number of rounds', () {
    expect(
      () => NoteLock.fromJson(_lock(iterations: 1000000000).toJson()),
      throwsFormatException,
    );
    expect(NoteLock.fromJson(_lock().toJson()).iterations, 1000);
  });

  test('a CSS comment across lines does not hide a url() in export', () {
    final out = HtmlSanitizer.clean(
      '<span style="background: u/*\nx*/rl(https://example.com/t.png)">a</span>',
    );
    expect(out, isNot(contains('example.com')));
  });

  test('active web documents are never opened from an attachment', () {
    for (final name in [
      'report.html',
      'logo.svg',
      'page.mhtml',
      'a.xml',
      'share.search-ms',
      'office.rdp',
      'install.sh',
    ]) {
      expect(NoteAttachmentService.isBlocked(name), isTrue, reason: name);
    }
    expect(NoteAttachmentService.isBlocked('photo.png'), isFalse);
    expect(NoteAttachmentService.isBlocked('notes.pdf'), isFalse);
  });
}
