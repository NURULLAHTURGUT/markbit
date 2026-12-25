// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';
import 'package:markbit/application/note_vault.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/domain/note_tasks.dart';
import 'package:markbit/features/dialogs/calendar_view.dart';
import 'package:markbit/features/dialogs/task_dashboard.dart';

import 'package:markbit/features/dialogs/task_row.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/code_text_editor.dart';
import 'package:markbit/features/editor/note_editor.dart';
import 'package:markbit/features/editor/preview/markdown_render.dart';
import 'package:markbit/features/editor/syntax_controller.dart';
import 'package:markbit/features/today/today_page.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import 'support/feature_library.dart';

const _meta = '<!-- task:t1 due:2031-05-04T00:00:00.000 prio:high -->';

Note _note(String id, String body, {String title = 'Plan'}) => Note(
  id: id,
  title: title,
  body: body,
  notebookId: 'inbox',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Finder _key(String value) => find.byKey(ValueKey(value));

String _due(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days).toIso8601String();
}

Future<ProviderContainer> _library(
  WidgetTester t,
  List<Note> notes, {
  Size size = const Size(1280, 800),
  String language = 'en',
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = await featureLibrary(notes);
  addTearDown(c.dispose);
  c
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(language: language));
  return c;
}

Future<void> _app(WidgetTester t, ProviderContainer c) async {
  await t.pumpWidget(
    UncontrolledProviderScope(container: c, child: const MarkbitApp()),
  );
  await t.pumpAndSettle();
}

/// Lets delayed saves and notices finish before the test ends.
Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 40));
}

Future<(SyntaxController, BlockEditorHandle)> _editor(
  WidgetTester t,
  String text,
) async {
  t.view.physicalSize = const Size(900, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final body = SyntaxController(text: text, palette: Palettes.dark);
  final handle = BlockEditorHandle();
  addTearDown(handle.dispose);
  final c = await featureLibrary([]);
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.build(
          Palettes.dark,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(
          body: BlockEditor(
            controller: body,
            handle: handle,
            scrollController: AutoScrollController(),
            renderer: MarkdownRenderer(
              resolveNoteId: (_) => null,
              onOpenNote: (_) {},
              onCreateNote: (_) {},
              onRun: (_, _) {},
            ),
            readOnly: false,
            fontSize: 15,
            onChanged: () {},
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return (body, handle);
}

/// Puts the caret at [offset] of the block that reads [text].
Future<void> _caret(WidgetTester t, String text, int offset) async {
  final field = find.byWidgetPredicate(
    (w) => w is TextField && w.controller?.text == text,
  );
  await t.tap(field.first);
  await t.pumpAndSettle();
  t.widget<TextField>(field.first).controller!.selection =
      TextSelection.collapsed(offset: offset);
  await t.pump();
}

Future<void> _press(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool shift = false,
}) async {
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(key);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.pump(const Duration(milliseconds: 300));
  await t.pumpAndSettle();
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  group('editing keeps the data of a task', () {
    testWidgets('Delete in the empty line above it', (t) async {
      final (body, _) = await _editor(t, '&nbsp;\n\n- [x] Pay $_meta');
      await _caret(t, '', 0);
      await _press(t, LogicalKeyboardKey.delete);
      expect(body.text, '- [x] Pay $_meta');
    });

    testWidgets('Enter in front of it', (t) async {
      final (body, _) = await _editor(t, '- [x] Pay $_meta');
      await _caret(t, 'Pay', 0);
      await _press(t, LogicalKeyboardKey.enter);
      expect(body.text, '- [ ] \n- [x] Pay $_meta');
    });

    testWidgets('deleting text that ends inside it', (t) async {
      final (body, _) = await _editor(t, 'Intro\n\n- [x] Pay $_meta');
      await _caret(t, 'Intro', 0);
      // Five letters, on to the next line, and its first letter.
      for (var i = 0; i < 7; i++) {
        await _press(t, LogicalKeyboardKey.arrowRight, shift: true);
      }
      await _press(t, LogicalKeyboardKey.delete);
      expect(body.text, '- [x] ay $_meta');
    });

    testWidgets('pasting lines in front of it', (t) async {
      final (body, handle) = await _editor(t, '- [x] Pay $_meta');
      await _caret(t, 'Pay', 0);
      handle.paste('- one\n- two');
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(body.text, contains('- one\n- two'));
      expect(body.text, endsWith('- [x] Pay $_meta'));
    });

    testWidgets('pasting it as a single line', (t) async {
      final (body, handle) = await _editor(t, '&nbsp;');
      await _caret(t, '', 0);
      handle.paste('- [ ] Pay $_meta');
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(find.byType(TaskMetaChips), findsOneWidget);
      final task = noteTasks(_note('a', body.text)).single;
      expect((task.text, task.priority), ('Pay', TaskPriority.high));
      expect(task.due, DateTime(2031, 5, 4));
    });

    testWidgets('a pasted sentence still joins the text', (t) async {
      final (body, handle) = await _editor(t, 'Start');
      await _caret(t, 'Start', 5);
      handle.paste(' here');
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(body.text, 'Start here');
    });
  });

  group('tasks that share an id', () {
    const twice = '- [ ] One $_meta\n- [ ] Two $_meta';

    test('stay apart', () {
      final note = _note('a', twice);
      final tasks = noteTasks(note);
      expect(tasks.map((task) => task.key).toSet(), hasLength(2));
      expect(
        changeTask(
          note,
          tasks.last,
          id: 'fresh',
          priority: TaskPriority.low,
        ).split('\n'),
        [
          '- [ ] One $_meta',
          allOf(contains('Two'), contains('task:fresh'), contains('prio:low')),
        ],
      );
    });

    test('get new ones on their way in', () {
      var next = 0;
      String id() => 'n${next++}';
      expect(renewTaskIds('Plain text', twice, id), 'Plain text');
      expect(renewTaskIds('- [ ] One $_meta', 'Other', id), endsWith(_meta));
      final pasted = renewTaskIds(twice, '- [ ] Zero $_meta', id);
      expect(pasted, isNot(contains('task:t1')));
      expect(pasted, contains('task:n0'));
      expect(pasted, contains('task:n1'));
      expect('due:2031'.allMatches(pasted), hasLength(2));
    });

    testWidgets('change one by one in the preview', (t) async {
      final c = await _library(t, [_note('a', 'Text\n\n$twice')]);
      await _app(t, c);
      c.read(openNoteProvider.notifier).open('a');
      c.read(noteUiProvider('a').notifier).mode(ViewMode.preview);
      await t.pumpAndSettle();
      expect(find.byType(TaskMetaChips), findsNWidgets(2));
      await t.tap(_key('task-chip-priority').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Low').last);
      await t.pumpAndSettle();
      final lines = c.read(libraryProvider).notes['a']!.body.split('\n');
      expect(lines[2], '- [ ] One $_meta');
      expect(lines[3], allOf(contains('Two'), contains('prio:low')));
      expect(lines[3], isNot(contains('task:t1')));
      await _close(t);
    });
  });

  testWidgets('tasks of a protected note leave the pages when it locks', (
    t,
  ) async {
    for (final page in [AppPage.today, AppPage.tasks, AppPage.calendar]) {
      final c = await _library(t, [
        _note('a', '- [ ] Secret <!-- task:t1 due:${_due(0)} -->'),
      ]);
      await t.runAsync(() async {
        await c
            .read(libraryProvider.notifier)
            .lockNote('a', 'secret pw', iterations: 1000);
        await c.read(persistenceProvider).flush();
        await c.read(noteVaultProvider.notifier).unlock('a', 'secret pw');
      });
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.build(Palettes.light),
            home: Scaffold(
              body: AppPageHost(
                onNavigation: () {},
                child: switch (page) {
                  AppPage.today => const TodayPage(),
                  AppPage.tasks => const TaskDashboard(),
                  _ => const CalendarView(),
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final secret = find.textContaining('Secret', findRichText: true);
      expect(secret, findsWidgets, reason: '$page');
      c.read(noteVaultProvider.notifier).lock('a');
      await t.pumpAndSettle();
      expect(secret, findsNothing, reason: '$page');
      await _close(t);
    }
  });

  group('narrow windows', () {
    testWidgets('start with the last note when asked to', (t) async {
      final c = await _library(t, [
        _note('a', 'Text'),
      ], size: const Size(480, 800));
      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(startView: StartView.lastNote));
      c.read(openNoteProvider.notifier).open('a');
      showStartView(c);
      await _app(t, c);
      expect(find.byType(NoteEditor), findsOneWidget);
      await _close(t);
    });

    testWidgets('hand the open note over when they grow', (t) async {
      final c = await _library(t, [
        _note('a', 'Text'),
      ], size: const Size(480, 800));
      c.read(openNoteProvider.notifier).open('a');
      await _app(t, c);
      expect(find.byType(NoteEditor), findsOneWidget);
      final title = find.widgetWithText(TextField, 'Plan');
      await t.enterText(title, 'Changed');
      t.view.physicalSize = const Size(1280, 800);
      await t.pumpAndSettle();
      expect(
        find.byType(NoteEditor, skipOffstage: false),
        findsOneWidget,
        reason: 'one editor per note',
      );
      expect(Navigator.of(t.element(find.byType(NoteEditor))).canPop(), false);
      expect(c.read(libraryProvider).notes['a']!.title, 'Changed');
      expect(c.read(activeEditorNoteIdProvider), 'a');
      expect(t.takeException(), isNull);
      await _close(t);
    });
  });

  testWidgets('long labels and large text fit into task rows', (t) async {
    for (final width in [420.0, 760.0, 1100.0]) {
      final c = await _library(t, [
        _note(
          'a',
          '- [ ] A task with quite a long name that has to be shortened '
              '<!-- task:t1 due:${_due(-400)} prio:medium repeat:monthly -->',
        ),
      ], size: Size(width, 800));
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.build(Palettes.light),
            locale: const Locale('de'),
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: const [
              AppStrings.delegate,
              // ignore: deprecated_member_use
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 800),
                textScaler: const TextScaler.linear(1.8),
              ),
              child: Scaffold(
                body: AppPageHost(
                  onNavigation: () {},
                  child: const TaskDashboard(),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'at $width');
      final row = t.getRect(find.byType(TaskRow));
      final chips = t.getRect(find.byType(TaskMetaChips));
      expect(row.contains(chips.topLeft), isTrue, reason: 'at $width');
      expect(chips.bottom, lessThanOrEqualTo(row.bottom), reason: 'at $width');
      await _close(t);
    }
  });

  testWidgets('Today lists a limited number of due tasks', (t) async {
    final c = await _library(t, [
      _note(
        'a',
        [
          for (var i = 0; i < 53; i++)
            '- [ ] Item $i <!-- task:t$i due:${_due(-1)} -->',
          '- [ ]  <!-- task:empty due:${_due(-1)} -->',
        ].join('\n'),
      ),
    ]);
    c.read(appPageProvider.notifier).show(AppPage.today);
    await _app(t, c);
    expect(find.byType(TaskRow, skipOffstage: false), findsNWidgets(20));
    final more = find.text('and 33 more', skipOffstage: false);
    await t.ensureVisible(more);
    await t.pumpAndSettle();
    await t.tap(more);
    await t.pumpAndSettle();
    expect(c.read(appPageProvider), AppPage.tasks);
    await _close(t);
  });

  testWidgets('the date picker opens on dates outside the usual range', (
    t,
  ) async {
    for (final due in [DateTime(1999, 5, 4), DateTime(2150, 5, 4)]) {
      DateTime? picked;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await pickTaskDate(context, due),
              child: const Text('Pick'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Pick'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(picked?.year, due.year);
    }
  });

  testWidgets('link suggestions leave out notes without a title', (t) async {
    final c = await _library(t, [
      _note('a', 'Text'),
      _note('b', 'First line', title: ''),
      _note('c', 'Text', title: 'Ideas'),
    ]);
    await _app(t, c);
    c.read(openNoteProvider.notifier).open('a');
    c.read(noteUiProvider('a').notifier).mode(ViewMode.edit);
    await t.pumpAndSettle();
    final editor = t.widget<CodeTextEditor>(find.byType(CodeTextEditor));
    expect(editor.completionNoteTitles!(), ['Ideas']);
    await _close(t);
  });

  test('status colours stay readable as text in every theme', () {
    for (final p in Palettes.all) {
      final page = p.editorBg.withValues(alpha: 1);
      for (final (name, color, plain) in [
        ('danger', p.dangerText, p.danger),
        ('success', p.successText, p.success),
        ('warning', p.warningText, p.warning),
      ]) {
        for (final ground in [page, p.sidebarBg, p.surface]) {
          final back = Color.alphaBlend(ground, page);
          for (final wash in [0.0, .1]) {
            expect(
              _contrast(
                color,
                Color.alphaBlend(plain.withValues(alpha: wash), back),
              ),
              greaterThanOrEqualTo(4.5),
              reason: '${p.id}: $name',
            );
          }
        }
      }
    }
  });
}
