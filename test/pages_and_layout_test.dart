// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/core/widgets/overflow_row.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/domain/note_tasks.dart';
import 'package:markbit/features/dialogs/calendar_view.dart';
import 'package:markbit/features/dialogs/task_dashboard.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/format_toolbar.dart';
import 'package:markbit/features/editor/note_column.dart';
import 'package:markbit/features/editor/note_editor.dart';
import 'package:markbit/features/editor/note_meta_bar.dart';
import 'package:markbit/features/graph/graph_view.dart';
import 'package:markbit/features/settings/settings_dialog.dart';
import 'package:markbit/features/templates/templates_page.dart';
import 'package:markbit/features/today/today_page.dart';

import 'support/feature_library.dart';

Note _note(String id, String body, {String title = 'Plan'}) => Note(
  id: id,
  title: title,
  body: body,
  notebookId: 'inbox',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Finder _key(String value) => find.byKey(ValueKey(value));

/// A due date in the note format, [days] from today.
String _due(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days).toIso8601String();
}

Future<ProviderContainer> _mount(
  WidgetTester t,
  List<Note> notes, {
  Widget? page,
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
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: page == null
          ? const MarkbitApp()
          : MaterialApp(
              theme: AppTheme.build(
                Palettes.light,
              ).copyWith(platform: TargetPlatform.windows),
              home: Scaffold(body: page),
            ),
    ),
  );
  await t.pumpAndSettle();
  return c;
}

/// Lets delayed saves and notices finish before the test ends.
Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 40));
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  testWidgets('the sidebar opens each page and a note leaves it', (t) async {
    final c = await _mount(t, [_note('a', 'Text')]);
    for (final (label, page, type) in [
      ('Today', AppPage.today, TodayPage),
      ('Tasks', AppPage.tasks, TaskDashboard),
      ('Calendar', AppPage.calendar, CalendarView),
      ('Link graph', AppPage.graph, GraphView),
      ('Note Templates', AppPage.templates, TemplatesPage),
    ]) {
      await _tap(t, find.text(label).first);
      expect(c.read(appPageProvider), page);
      expect(find.byType(type), findsOneWidget);
      // A page fills the main area; it is not a dialog on top of it.
      expect(find.byType(Dialog), findsNothing);
      expect(c.read(navFilterProvider).kind, NavKind.all);
    }
    c.read(openNoteProvider.notifier).open('a');
    await t.pumpAndSettle();
    expect(c.read(appPageProvider), isNull);
    expect(find.byType(NoteEditor), findsOneWidget);
    await _close(t);
  });

  testWidgets('the start view follows the setting', (t) async {
    final c = await featureLibrary([_note('a', 'Text')]);
    addTearDown(c.dispose);
    expect(c.read(settingsProvider).startView, StartView.today);
    showStartView(c);
    expect(c.read(appPageProvider), AppPage.today);

    for (final view in [StartView.allNotes, StartView.lastNote]) {
      final other = await featureLibrary([_note('a', 'Text')]);
      addTearDown(other.dispose);
      other
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(startView: view));
      other.read(openNoteProvider.notifier).open('a');
      other.read(notesOverviewProvider.notifier).set(true);
      showStartView(other);
      expect(other.read(appPageProvider), isNull);
      expect(other.read(notesOverviewProvider), view == StartView.allNotes);
    }
    // Survives a restart; unknown values fall back to the default.
    final saved = const AppSettings(startView: StartView.lastNote).toJson();
    expect(AppSettings.fromJson(saved).startView, StartView.lastNote);
    expect(
      AppSettings.fromJson({...saved, 'startView': '?'}).startView,
      StartView.today,
    );
  });

  testWidgets('General settings change the start view', (t) async {
    final c = await _mount(t, [], page: const SettingsView());
    expect(find.text('Show at start'), findsOneWidget);
    await _tap(t, _key('settings-start-view'));
    await _tap(t, find.text(StartView.allNotes.label).last);
    expect(c.read(settingsProvider).startView, StartView.allNotes);
    await _close(t);
  });

  testWidgets('Today shows what is due and adds notes and tasks', (t) async {
    final c = await _mount(t, [
      _note('a', '''
- [ ] Late <!-- task:t1 due:${_due(-3)} -->
- [ ] Now <!-- task:t2 due:${_due(0)} prio:high -->
- [ ] Later <!-- task:t3 due:${_due(4)} -->
- [ ] Undated'''),
    ], page: AppPageHost(onNavigation: () {}, child: const TodayPage()));
    expect(find.text('Late'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    expect(find.text('Undated'), findsNothing);
    expect(find.text('1 overdue'), findsOneWidget);

    String daily() => c
        .read(libraryProvider)
        .notes
        .values
        .singleWhere((n) => n.dailyDate != null)
        .body;
    await t.enterText(_key('today-quick-add'), 'A thought');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(daily(), contains('A thought'));
    expect(
      t.widget<TextField>(_key('today-quick-add')).controller!.text,
      isEmpty,
    );

    await _tap(t, find.text('Task'));
    await t.enterText(_key('today-quick-add'), 'Call back');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(daily(), matches(RegExp(r'- \[ \] Call back <!-- task:\S+ due:')));
    expect(find.text('Call back'), findsOneWidget);
    await _close(t);
  });

  group('task chips', () {
    const body =
        '- [ ] Write <!-- task:t1 due:2031-05-04T00:00:00.000 prio:high -->';

    testWidgets('replace the comment while writing and keep it', (t) async {
      final c = await _mount(t, [_note('a', body)]);
      c.read(openNoteProvider.notifier).open('a');
      await t.pumpAndSettle();
      expect(find.byType(BlockEditor), findsOneWidget);
      expect(find.textContaining('<!--', findRichText: true), findsNothing);
      expect(_key('task-chip-date'), findsOneWidget);
      String saved() {
        c.read(persistenceProvider).flushEditors();
        return c.read(libraryProvider).notes['a']!.body;
      }

      expect(saved(), body);
      await _tap(t, _key('task-chip-priority'));
      await _tap(t, find.text('Low').last);
      expect(saved(), body.replaceFirst('prio:high', 'prio:low'));

      await _tap(t, _key('task-chip-date'));
      await _tap(t, find.text('Remove date'));
      expect(saved(), '- [ ] Write <!-- task:t1 prio:low -->');
      await _close(t);
    });

    testWidgets('show in the preview', (t) async {
      final c = await _mount(t, [_note('a', body)]);
      c.read(openNoteProvider.notifier).open('a');
      c.read(noteUiProvider('a').notifier).mode(ViewMode.preview);
      await t.pumpAndSettle();
      expect(find.byType(TaskMetaChips), findsOneWidget);
      expect(find.textContaining('<!--', findRichText: true), findsNothing);
      await _tap(t, _key('task-chip-priority'));
      await _tap(t, find.text('Medium').last);
      expect(
        c.read(libraryProvider).notes['a']!.body,
        body.replaceFirst('prio:high', 'prio:medium'),
      );
      await _close(t);
    });

    test('hold everything the comment stores', () {
      final meta = TaskMeta.parse(body)!;
      expect(meta.comment, body.substring(body.indexOf('<!--')));
      expect(meta.withDue(null).withPriority(TaskPriority.none).comment, '');
      expect(
        TaskMeta.parse(meta.withRepeat(TaskRepeat.weekly).comment)!.repeat,
        TaskRepeat.weekly,
      );
      expect(splitTaskComment(body), ('- [ ] Write', meta.comment));
    });
  });

  testWidgets('several due tasks make one notice', (t) async {
    final c = await _mount(t, [
      _note('a', '''
- [ ] One <!-- task:t1 due:${_due(-1)} -->
- [ ] Two <!-- task:t2 due:${_due(-1)} -->
- [ ] Three <!-- task:t3 due:${_due(-1)} -->
- [ ] Four <!-- task:t4 due:${_due(-1)} -->'''),
    ]);
    expect(find.textContaining('4 tasks are due:'), findsOneWidget);
    expect(find.textContaining('Task reminder'), findsNothing);
    await _tap(t, find.text('Open'));
    expect(c.read(appPageProvider), AppPage.tasks);
    await _close(t);
  });

  testWidgets('task columns line up with their titles', (t) async {
    await _mount(t, [
      _note('a', '- [ ] One <!-- task:t1 due:${_due(0)} prio:high -->'),
    ], page: AppPageHost(onNavigation: () {}, child: const TaskDashboard()));
    double left(Finder f) => t.getTopLeft(f).dx;
    expect(left(find.text('One')), left(find.text('Task')));
    expect(left(find.text('Plan')), left(find.text('Note')));
    expect(left(_key('task-chip-date')), left(find.text('Date')));
    expect(left(_key('task-chip-priority')), left(find.text('Priority')));
    await _close(t);
  });

  testWidgets('the calendar names days in the app language', (t) async {
    final c = await _mount(t, [], language: 'tr');
    c.read(appPageProvider.notifier).show(AppPage.calendar);
    await t.pumpAndSettle();
    final header = [
      for (final day in ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'])
        t.getTopLeft(find.text(day)).dx,
    ];
    expect(header, [...header]..sort());
    await _close(t);
  });

  testWidgets('title, details, toolbar and text share one left edge', (
    t,
  ) async {
    final c = await _mount(t, [_note('a', '# First\n\nBody text\n\n## Next')]);
    c.read(openNoteProvider.notifier).open('a');
    for (final width in [1000.0, 1280.0, 1920.0]) {
      t.view.physicalSize = Size(width, 800);
      final edges = <double>{};
      for (final mode in [ViewMode.live, ViewMode.edit, ViewMode.preview]) {
        c.read(noteUiProvider('a').notifier).mode(mode);
        await t.pumpAndSettle();
        final pane = t.getRect(find.byType(NoteEditor));
        final column = NoteColumn.of(pane.width, mode: mode);
        final left = pane.left + column.left;
        edges.add(left);
        expect(
          t.getTopLeft(find.widgetWithText(TextField, 'Plan')).dx,
          moreOrLessEquals(left, epsilon: 1),
          reason: 'title, $mode at $width',
        );
        expect(
          t
              .getTopLeft(
                find
                    .descendant(
                      of: find.byType(NoteMetaBar),
                      matching: find.byType(Icon),
                    )
                    .first,
              )
              .dx,
          moreOrLessEquals(left, epsilon: 1),
          reason: 'details, $mode at $width',
        );
        if (mode == ViewMode.preview) {
          expect(
            t.getTopLeft(find.text('Body text', findRichText: true).last).dx,
            moreOrLessEquals(left, epsilon: 1),
            reason: 'text at $width',
          );
        } else {
          expect(find.byType(FormatToolbar), findsOneWidget);
        }
      }
      // Changing the view must not move the note sideways.
      expect(edges, hasLength(1), reason: 'at $width');
    }
    await _close(t);
  });

  test('the note column keeps room for buttons and marks', () {
    for (var width = 280.0; width < 2400; width += 40) {
      for (final mode in ViewMode.values) {
        final column = NoteColumn.of(width, mode: mode);
        expect(column.left, greaterThanOrEqualTo(24));
        expect(
          width - column.left - column.right,
          inInclusiveRange(200, width),
          reason: '$mode at $width',
        );
        if (mode != ViewMode.split) {
          expect(
            width - column.left - column.right,
            lessThanOrEqualTo(NoteColumn.textWidth),
          );
        }
      }
    }
    expect(NoteColumn.of(900, mode: ViewMode.split).fitsRail, isFalse);
    expect(NoteColumn.of(900).fitsRail, isTrue);
  });

  testWidgets('a row shows whole items and counts the rest', (t) async {
    Future<void> pump(double width) => t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: OverflowRow(
              style: const TextStyle(fontSize: 10),
              children: [
                for (var i = 0; i < 4; i++)
                  SizedBox(key: ValueKey('item-$i'), width: 60, height: 20),
              ],
            ),
          ),
        ),
      ),
    );
    await pump(400);
    expect(t.getTopRight(_key('item-3')).dx, 4 * 60 + 3 * 4);
    await pump(170);
    // The third would fit alone, but not together with "+1".
    expect(find.byType(OverflowRow), paints..paragraph());
    expect(t.getSize(_key('item-0')).width, 60);
    await pump(40);
    expect(t.getSize(_key('item-0')).width, lessThanOrEqualTo(40));
    expect(t.takeException(), isNull);
  });

  test('text stays readable in every theme', () {
    for (final p in Palettes.all) {
      for (final (name, ground) in [
        ('page', p.editorBg),
        ('sidebar', p.sidebarBg),
        ('surface', p.surface),
      ]) {
        final back = Color.alphaBlend(ground, p.editorBg.withValues(alpha: 1));
        for (final (role, color) in [
          ('text', p.text),
          ('muted', p.textMuted),
          ('faint', p.textFaint),
        ]) {
          expect(
            _contrast(Color.alphaBlend(color, back), back),
            greaterThanOrEqualTo(4.5),
            reason: '${p.id}: $role on $name',
          );
        }
      }
    }
  });
}
