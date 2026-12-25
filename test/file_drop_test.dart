import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/data/note_import_service.dart';
import 'package:markbit/domain/note_crypto.dart';
import 'package:markbit/features/sidebar/sidebar.dart';
import 'package:path/path.dart' as p;

import 'support/app_driver.dart';
import 'support/file_drag.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('markbit_drop'));
  tearDown(() => folder.deleteSync(recursive: true));
  String file(String name, String text) {
    final path = p.join(folder.path, name);
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    return path;
  }

  for (final page in [null, ...AppPage.values]) {
    testWidgets('a Markdown file opens from ${page?.name ?? 'All Notes'}', (
      t,
    ) async {
      final path = file('Plan.md', '# Steps\n\nFirst');
      final c = await pumpApp(t, notes: [textNote('a', 'Alpha')], page: page);
      if (page == null) {
        c.read(navFilterProvider.notifier).select(const NavFilter.all());
        await t.pumpAndSettle();
      }
      await dropFiles(t, [
        path,
      ], until: () => c.read(libraryProvider).notes.length == 2);
      final id = c.read(openNoteIdProvider);
      final note = c.read(noteProvider(id!))!;
      expect(note.title, 'Plan');
      expect(note.body, '# Steps\n\nFirst');
      expect(c.read(appPageProvider), isNull);
      expect(c.read(notesOverviewProvider), isFalse);

      // The same file again opens the note that is there.
      c.read(openNoteProvider.notifier).open('a');
      await t.pumpAndSettle();
      await dropFiles(
        t,
        [path],
        at: const Offset(100, 500),
        until: () => c.read(openNoteIdProvider) == id,
      );
      expect(c.read(libraryProvider).notes, hasLength(2));
      expect(c.read(openNoteIdProvider), id);
      await closeApp(t);
    });
  }

  testWidgets('over a note, Markdown opens and other files are attached', (
    t,
  ) async {
    final md = file('Plan.md', 'Text');
    final pdf = file('Bill.pdf', 'data');
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    c.read(openNoteProvider.notifier).open('a');
    await t.pumpAndSettle();
    const at = Offset(1000, 500);
    await dropFiles(
      t,
      [pdf],
      at: at,
      until: () => c.read(noteProvider('a'))!.attachments.isNotEmpty,
    );
    expect(
      c.read(noteProvider('a'))!.attachments.values.single.name,
      ('Bill.pdf'),
    );
    expect(c.read(libraryProvider).notes, hasLength(1));
    await dropFiles(
      t,
      [md],
      at: at,
      until: () => c.read(libraryProvider).notes.length == 2,
    );
    expect(c.read(noteProvider('a'))!.attachments, hasLength(1));
    expect(c.read(noteProvider(c.read(openNoteIdProvider)!))!.title, 'Plan');
    await closeApp(t);
  });

  for (final payload in DropPayload.values) {
    for (final ratio in [1.0, 1.5]) {
      testWidgets('from ${payload.name} at pixel ratio $ratio land on the '
          'note and open', (t) async {
        final md = file('Yapılacak işler 1.md', 'Text');
        final pdf = file('Fatura ğ.pdf', 'data');
        final c = await pumpApp(
          t,
          notes: [textNote('a', 'Alpha')],
          pixelRatio: ratio,
        );
        c.read(openNoteProvider.notifier).open('a');
        await t.pumpAndSettle();
        // Together: the note takes one, the other opens.
        await dropFiles(
          t,
          [md, pdf],
          at: const Offset(1150, 500),
          payload: payload,
          until: () => c.read(libraryProvider).notes.length == 2,
        );
        expect(
          c.read(noteProvider('a'))!.attachments.values.single.name,
          'Fatura ğ.pdf',
        );
        final opened = c.read(noteProvider(c.read(openNoteIdProvider)!))!;
        expect(opened.title, 'Yapılacak işler 1');
        expect(opened.attachments, isEmpty);
        await closeApp(t);
      });
    }
  }

  testWidgets('the same text is one note, also with pictures', (t) async {
    File(p.join(folder.path, 'dot.png')).writeAsBytesSync(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
        'hgGAWjR9awAAAABJRU5ErkJggg==',
      ),
    );
    final path = file('Plan.md', 'Look\r\n\r\n![dot](dot.png)\r\n');
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    int count() => c.read(libraryProvider).notes.length;
    await dropFiles(t, [path], until: () => count() == 2);
    final id = c.read(openNoteIdProvider);
    c.read(openNoteProvider.notifier).open('a');
    await t.pumpAndSettle();
    await dropFiles(
      t,
      [path],
      at: const Offset(100, 500),
      until: () => c.read(openNoteIdProvider) == id,
    );
    expect(count(), 2);

    // Copies in one drop, and a file with the same name but other text.
    await dropFiles(
      t,
      [
        file('one/Copy.md', 'Same'),
        file('two/Copy.md', 'Same'),
        file('three/Copy.md', 'Other'),
      ],
      at: const Offset(100, 500),
      until: () => count() > 2,
    );
    expect(count(), 4);
    await closeApp(t);
  });

  testWidgets('a locked note is not taken for an empty file', (t) async {
    final path = file('Diary.md', '');
    const lock = NoteLock(
      salt: [1],
      iterations: 1,
      nonce: [1],
      cipherText: [1],
      mac: [1],
    );
    final c = await pumpApp(
      t,
      notes: [
        textNote('a', 'Alpha'),
        textNote('b', 'Diary', body: '').copyWith(lock: lock),
      ],
    );
    await dropFiles(t, [
      path,
    ], until: () => c.read(libraryProvider).notes.length == 3);
    expect(c.read(openNoteIdProvider), isNot('b'));
    expect(c.read(libraryProvider).notes, hasLength(3));
    await closeApp(t);
  });

  testWidgets('text that is not UTF-8 is named', (t) async {
    final path = p.join(folder.path, 'Wide.md');
    File(path).writeAsBytesSync([0xFF, 0xFE, 0x41, 0x00, 0xFC, 0x00]);
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    final notice = find.textContaining('Could not read Wide.md');
    await dropFiles(t, [path], until: () => notice.evaluate().isNotEmpty);
    expect(notice, findsOneWidget);
    expect(find.textContaining('Only Markdown'), findsNothing);
    expect(c.read(libraryProvider).notes, hasLength(1));
    await closeApp(t);
  });

  testWidgets('several folders come with their names', (t) async {
    file('Work/Plan.md', 'One');
    file('Home/Garden/Trees.md', 'Two');
    final loose = file('Loose.md', 'Three');
    final paths = [
      p.join(folder.path, 'Work'),
      p.join(folder.path, 'Home'),
      loose,
    ];
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    final plan = await t.runAsync(
      () => NoteImportService.mixed(paths, c.read(libraryProvider)),
    );
    expect(
      {for (final f in plan!.files) f.note.title: f.folders.join('/')},
      {'Loose': '', 'Plan': 'Work', 'Trees': 'Home/Garden'},
    );
    await dropFiles(
      t,
      paths,
      until: () => find.text('Trees').evaluate().isNotEmpty,
    );
    for (final title in ['Plan', 'Trees', 'Loose']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(c.read(libraryProvider).notes, hasLength(1));
    // Another notebook can be chosen, and the folders again.
    final keep = find.text('Keep folder structure');
    expect(keep, findsOneWidget);
    await t.tap(keep);
    await t.pumpAndSettle();
    expect(keep, findsNWidgets(2));
    await t.tap(find.text('General').last);
    await t.pumpAndSettle();
    expect(keep, findsNothing);
    await t.tap(find.widgetWithText(OutlinedButton, 'General'));
    await t.pumpAndSettle();
    await t.tap(keep);
    await t.pumpAndSettle();
    expect(
      find.widgetWithText(OutlinedButton, 'Keep folder structure'),
      findsOne,
    );
    await closeApp(t);
  });

  testWidgets('a folder on an open note is imported, not attached', (t) async {
    file('Work/Plan.md', 'One');
    final pdf = file('Bill.pdf', 'data');
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    c.read(openNoteProvider.notifier).open('a');
    await t.pumpAndSettle();
    await dropFiles(
      t,
      [p.join(folder.path, 'Work'), pdf],
      at: const Offset(1000, 500),
      until: () => find.text('Plan').evaluate().isNotEmpty,
    );
    expect(find.text('Import preview'), findsOneWidget);
    expect(find.textContaining('Could not attach'), findsNothing);
    expect(
      c.read(noteProvider('a'))!.attachments.values.single.name,
      'Bill.pdf',
    );
    await closeApp(t);
  });

  testWidgets('a note window opens Markdown itself', (t) async {
    final md = file('Plan.md', 'Text');
    final pdf = file('Bill.pdf', 'data');
    final c = await pumpApp(
      t,
      notes: [textNote('a', 'Alpha')],
      size: const Size(800, 700),
      noteWindow: 'a',
    );
    expect(find.byType(Sidebar), findsNothing);
    expect(c.read(openNoteIdProvider), 'a');
    await dropFiles(
      t,
      [md, pdf],
      at: const Offset(400, 500),
      until: () => c.read(libraryProvider).notes.length == 2,
    );
    expect(c.read(noteProvider('a'))!.attachments, hasLength(1));
    final id = c.read(openNoteIdProvider)!;
    expect(c.read(noteProvider(id))!.title, 'Plan');
    expect(editorField('Plan'), findsOneWidget);
    await closeApp(t);
  });

  testWidgets('a dialog on top takes them alone', (t) async {
    final path = file('Plan.md', 'Text');
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    c.read(openNoteProvider.notifier).open('a');
    await t.pumpAndSettle();
    showDialog<void>(
      context: t.element(find.byType(Sidebar)),
      builder: (_) => const Dialog(child: SizedBox(width: 200, height: 200)),
    );
    await t.pumpAndSettle();
    await dropFiles(t, [path], at: const Offset(1000, 500));
    expect(c.read(libraryProvider).notes, hasLength(1));
    expect(c.read(noteProvider('a'))!.attachments, isEmpty);
    await closeApp(t);
  });

  testWidgets('unsupported files say so, a folder shows the preview', (
    t,
  ) async {
    final odd = file('data.xyz', 'x');
    file('One.md', 'One');
    final c = await pumpApp(
      t,
      notes: [textNote('a', 'Alpha')],
      page: AppPage.today,
    );
    await dropFiles(t, [
      odd,
    ], until: () => find.textContaining('Only Markdown').evaluate().isNotEmpty);
    expect(find.textContaining('Only Markdown'), findsOneWidget);
    expect(c.read(libraryProvider).notes, hasLength(1));
    await dropFiles(t, [
      folder.path,
    ], until: () => find.text('One').evaluate().isNotEmpty);
    expect(find.byType(AppDialog), findsNWidgets(2));
    expect(find.text('One'), findsOneWidget);
    expect(c.read(libraryProvider).notes, hasLength(1));
    await closeApp(t);
  });

  testWidgets('the hint and the drop follow the interface zoom', (t) async {
    final path = file('Bill.pdf', 'data');
    final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
    c.read(settingsProvider.notifier).update((s) => s.copyWith(uiScale: 1.5));
    c.read(openNoteProvider.notifier).open('a');
    await t.pumpAndSettle();
    final hint = find.byKey(const ValueKey('file-drop-hint'));
    await dragFiles(t, 'entered', [1150.0, 600.0]);
    await dragFiles(t, 'updated', [1150.0, 600.0]);
    await t.pump();
    expect(hint, findsOneWidget);
    expect(find.textContaining('attached to this note'), findsOneWidget);
    await dragFiles(t, 'exited', null);
    await t.pump();
    expect(hint, findsNothing);
    await dropFiles(
      t,
      [path],
      at: const Offset(1150, 600),
      until: () => c.read(noteProvider('a'))!.attachments.isNotEmpty,
    );
    expect(c.read(noteProvider('a'))!.attachments, hasLength(1));
    await closeApp(t);
  });

  testWidgets('a narrow window opens the note over its list', (t) async {
    final path = file('Plan.md', 'Text');
    final c = await pumpApp(
      t,
      notes: [textNote('a', 'Alpha')],
      size: const Size(480, 800),
      page: AppPage.tasks,
    );
    await dropFiles(
      t,
      [path],
      at: const Offset(240, 500),
      until: () => c.read(libraryProvider).notes.length == 2,
    );
    expect(find.byTooltip('Back to notes'), findsOneWidget);
    await closeApp(t);
  });
}
