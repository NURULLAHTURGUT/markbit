import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/library_notifier.dart';
import 'package:markbit/data/importers.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/note_import_service.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;

const _id = '0123456789abcdef0123456789abcdef';

/// The text of every cell, as a GitHub-flavoured renderer reads the table.
List<String> _cells(String table) {
  final out = <String>[];
  void visit(md.Node node) {
    if (node is! md.Element) return;
    if (node.tag == 'th' || node.tag == 'td') {
      out.add(node.textContent);
      return;
    }
    node.children?.forEach(visit);
  }

  md.Document(
    encodeHtml: false,
    extensionSet: md.ExtensionSet.gitHubFlavored,
  ).parse(table).forEach(visit);
  return out;
}

void main() {
  group('csvToMarkdownTable', () {
    test('quoted values, doubled quotes, unicode and empty cells', () {
      expect(
        csvToMarkdownTable(
          '\uFEFFName,Note,Empty\r\n"Çağrı, 日本 🎉","said ""hi""",\r\n',
        ),
        '| Name | Note | Empty |\n'
        '| --- | --- | --- |\n'
        '| Çağrı, 日本 🎉 | said "hi" |  |',
      );
    });

    test('line breaks stay inside their cell', () {
      final table = csvToMarkdownTable('A,B\n"one\r\ntwo\n\nthree",x');
      expect(table.split('\n'), hasLength(3));
      expect(table, contains('| one<br>two<br><br>three | x |'));
    });

    test('pipes, backslashes and markup are literal', () {
      const values = [
        'a|b',
        r'a\|b',
        r'C:\temp\',
        '**not bold** _x_',
        '[a](b.md)',
        '![i](secret.png)',
        '<br>',
      ];
      final table = csvToMarkdownTable(
        'A,B,C,D,E,F,G\n${values.map((v) => '"$v"').join(',')}',
      );
      expect(_cells(table).skip(7), values);
    });

    test('web addresses are not escaped', () {
      expect(
        csvToMarkdownTable('Link\nhttps://example.com/a_b_c?x=1&y=2'),
        contains('| https://example.com/a_b_c?x=1&y=2 |'),
      );
    });

    test('uneven records keep every value', () {
      expect(
        csvToMarkdownTable('A,B\n1\n\n2,3,4\n'),
        '| A | B |  |\n'
        '| --- | --- | --- |\n'
        '| 1 |  |  |\n'
        '| 2 | 3 | 4 |',
      );
    });

    test('a header alone is a table', () {
      expect(csvToMarkdownTable('A,B'), '| A | B |\n| --- | --- |');
    });

    test('invalid input is refused', () {
      for (final bad in ['', '\uFEFF', 'A\n"open', 'A\n"x"y', '""x']) {
        expect(
          () => csvToMarkdownTable(bad),
          throwsFormatException,
          reason: bad,
        );
      }
      expect(
        () => csvToMarkdownTable('${',' * 1000}\n${'x\n' * 1000}'),
        throwsFormatException,
      );
    });
  });

  group('import', () {
    late Directory dir;
    setUp(
      () async => dir = await Directory.systemTemp.createTemp('markbit_csv_'),
    );
    tearDown(() async => dir.delete(recursive: true));

    final library = Library(
      notebooks: const [],
      tags: const [],
      notes: const {},
      templates: const [],
    );

    test('Notion zip imports databases and reports broken ones', () async {
      final zip = Archive()
        ..addFile(
          ArchiveFile.string(
            'Home $_id.md',
            '# Home\n\n[Görevler](G%C3%B6revler%20$_id.csv) '
                '[web](https://example.com/data.csv)',
          ),
        )
        ..addFile(
          ArchiveFile.string('Görevler $_id.csv', '\uFEFFAd,Durum\nİş,Açık\n'),
        )
        ..addFile(
          ArchiveFile.string(
            'Görevler ${_id}_all.csv',
            '\uFEFFAd,Durum\nİş,Açık\n',
          ),
        )
        ..addFile(ArchiveFile.string('Home $_id/Bad $_id.csv', 'A\n"open'))
        ..addFile(ArchiveFile.string('Home $_id/Empty $_id.csv', ''))
        ..addFile(ArchiveFile.bytes('Latin $_id.csv', [0x41, 0x0A, 0xFF]));
      final path = p.join(dir.path, 'export.zip');
      await File(path).writeAsBytes(ZipEncoder().encode(zip));

      final plan = await importNotion(path, library);

      final tables = plan.files
          .where((f) => f.note.title == 'Görevler')
          .toList();
      expect(tables, hasLength(2));
      expect(tables.first.note.kind, NoteKind.markdown);
      expect(
        tables.first.note.body,
        '| Ad | Durum |\n| --- | --- |\n| İş | Açık |',
      );
      // The "_all" copy of an unfiltered database is the same table.
      expect(tables.map((f) => f.duplicate), [false, true]);
      final home = plan.files.firstWhere((f) => f.note.title == 'Home');
      expect(
        home.note.body,
        '[[Görevler]] [web](https://example.com/data.csv)',
      );
      expect(plan.skipped.map(p.basename).toList()..sort(), [
        'Bad $_id.csv',
        'Empty $_id.csv',
        'Latin $_id.csv',
      ]);
    });

    test('other imports still do not take CSV', () async {
      final path = p.join(dir.path, 'data.csv');
      await File(path).writeAsString('A,B\n1,2');
      final files = await NoteImportService.prepare([path], library);
      expect(files.files, isEmpty);
      expect(files.skipped, [path]);
      final vault = await importObsidian(dir.path, library);
      expect(vault.files, isEmpty);
    });
  });
}
