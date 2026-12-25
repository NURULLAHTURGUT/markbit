import 'dart:convert';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/domain/note_crypto.dart';
import 'package:markbit/features/ai/ai_panel.dart';
import 'package:markbit/features/command_palette/command_palette.dart';
import 'package:markbit/features/dialogs/note_picker.dart';
import 'package:markbit/features/dialogs/calendar_view.dart';
import 'package:markbit/features/dialogs/task_dashboard.dart';
import 'package:markbit/features/templates/templates_page.dart';
import 'support/feature_library.dart';

Finder key(String id) => find.byKey(ValueKey(id));

Widget _page(Widget page) => AppPageHost(onNavigation: () {}, child: page);

Note _note(String id, String title) => Note(
  id: id,
  notebookId: 'inbox',
  title: title,
  body: 'Example',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Future<ProviderContainer> _mount(
  WidgetTester t,
  Widget page, {
  Size size = const Size(1360, 900),
  bool chat = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final c = await featureLibrary(
    [
      _note('a', 'Plan'),
      _note('b', 'Görüşme'),
      _note('c', 'Hidden').copyWith(
        lock: const NoteLock(
          salt: [],
          iterations: 1,
          nonce: [],
          cipherText: [],
          mac: [],
        ),
      ),
    ],
    templates: const [
      NoteTemplate(
        id: 'one',
        name: 'Sprint',
        title: 'Plan {{year}}',
        body: '## Görüşme\n{{title}} notes',
      ),
    ],
  );
  addTearDown(c.dispose);
  if (chat) {
    await c
        .read(sharedPrefsProvider)
        .setString(
          'ai_chats_v1_a',
          jsonEncode({
            'activeId': 'one',
            'conversations': [
              {
                'id': 'one',
                'title': 'First chat',
                'items': [
                  {'role': 'user', 'text': 'İş akışı'},
                  {'role': 'assistant', 'text': 'Answer\n\n' * 25},
                  {'role': 'user', 'text': 'The next iş akışı'},
                  {'role': 'assistant', 'text': 'Next steps'},
                ],
              },
              {
                'id': 'two',
                'title': 'Second chat',
                'items': [
                  {'role': 'user', 'text': 'Önerilerim'},
                ],
              },
            ],
          }),
        );
  }
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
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

Widget _panel({bool canvas = false, bool code = false}) => AiPanel(
  noteId: 'a',
  noteContext: () => '',
  noteTitle: 'Plan',
  onInsert: (_) {},
  onClose: () {},
  isCode: code,
  onCanvasDiagram: canvas ? (_) => true : null,
);

Future<void> tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'task actions have separate equal targets with no hover underline',
    (t) async {
      await _mount(t, _page(const TaskDashboard()));
      final add = t.getRect(key('task-new'));
      final calendar = t.getRect(key('task-calendar'));
      expect(key('dialog-expand'), findsNothing, reason: 'it is a page');
      expect(calendar.height, add.height);
      expect(add.left - calendar.right, greaterThanOrEqualTo(6));
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: calendar.center);
      await t.pumpAndSettle();
      final label = find
          .descendant(of: key('task-calendar'), matching: find.byType(Text))
          .first;
      expect(
        DefaultTextStyle.of(t.element(label)).style.decoration,
        isNot(TextDecoration.underline),
      );
      await mouse.removePointer();
    },
  );

  testWidgets(
    'compact calendar shows both ends of the month without scrolling',
    (t) async {
      await _mount(t, _page(const CalendarView()), size: const Size(440, 576));
      final now = DateTime.now();
      final last = DateTime(now.year, now.month + 1, 0);
      for (final day in [1, last.day]) {
        expect(
          key('month-day-${now.year}-${now.month}-$day').hitTestable(),
          findsOneWidget,
        );
      }
    },
  );
  testWidgets('compact dashboard keeps date and status filters in reach', (
    t,
  ) async {
    await _mount(t, _page(const TaskDashboard()), size: const Size(400, 520));
    expect(find.text('Today').hitTestable(), findsOneWidget);
    await tap(t, find.text('All').hitTestable());
    expect(find.text('Completed').hitTestable(), findsOneWidget);
  });
  testWidgets('canvas suggestion appends a draft and does not send it', (
    t,
  ) async {
    await _mount(t, _panel(canvas: true), size: const Size(380, 800));
    expect(key('ai-add'), findsNothing);
    expect(key('ai-sources'), findsOneWidget);
    expect(key('ai-attach'), findsOneWidget);
    await t.enterText(key('ai-input'), 'My idea');
    await tap(t, key('ai-starter-0'));
    final value = t.widget<TextField>(key('ai-input')).controller!.text;
    expect(value, startsWith('My idea\n'));
    expect(value, contains('Flowchart'));
    expect(key('ai-message-scroll'), findsNothing);
    await t.pump(const Duration(seconds: 1));
  });
  testWidgets(
    'code actions and long drafts fit a short panel with suggestions',
    (t) async {
      await _mount(t, _panel(code: true), size: const Size(326, 390));
      expect(find.text('Write tests'), findsOneWidget);
      await t.enterText(key('ai-input'), '/');
      await t.pumpAndSettle();
      expect(find.text('Commands'), findsOneWidget);
      await t.enterText(key('ai-input'), '${'line\n' * 9}@gorus');
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Görüşme'), findsOneWidget);
      expect(t.getBottomRight(key('ai-composer')).dy, lessThanOrEqualTo(390));
      await t.pump(const Duration(seconds: 1));
    },
  );
  testWidgets(
    'find jumps between matching turns, closes and preserves the draft',
    (t) async {
      await _mount(t, _panel(), chat: true, size: const Size(380, 760));
      await t.enterText(key('ai-input'), 'draft');
      await tap(t, key('ai-find'));
      await t.enterText(key('ai-message-search'), 'is akisi');
      await t.pumpAndSettle();
      final scroll = t
          .widget<SingleChildScrollView>(key('ai-message-scroll'))
          .controller!;
      final offset = scroll.offset;
      expect(find.text('1 / 2'), findsOneWidget);
      await tap(t, find.byTooltip('Next'));
      expect(scroll.offset, greaterThan(offset));
      expect(find.text('2 / 2'), findsOneWidget);
      await tap(t, find.byTooltip('Previous'));
      expect(scroll.offset, closeTo(offset, 1));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(key('ai-message-search'), findsNothing);
      expect(t.widget<TextField>(key('ai-input')).controller!.text, 'draft');
      await t.pump(const Duration(seconds: 1));
    },
  );
  testWidgets('history can find an inactive chat by a word in its messages', (
    t,
  ) async {
    await _mount(t, _panel(), chat: true);
    await tap(t, key('ai-chat-title'));
    await tap(t, find.byTooltip('Search chats'));
    await t.enterText(key('ai-chat-search'), 'onerilerim');
    await t.pumpAndSettle();
    expect(key('ai-chat-row-one'), findsNothing);
    await tap(t, key('ai-chat-row-two'));
    expect(find.text('Second chat'), findsOneWidget);
  });
  testWidgets(
    'expanded source picker keeps search, excludes locked notes and supports chip removal',
    (t) async {
      await _mount(t, const SizedBox.shrink());
      final result = pickNotes(
        t.element(find.byType(Scaffold)),
        skipLocked: true,
        exclude: 'a',
      );
      await t.pumpAndSettle();
      expect(key('source-row-c'), findsNothing);
      expect(key('source-row-a'), findsNothing);
      await t.enterText(find.byType(TextField), 'gorusme');
      await t.pumpAndSettle();
      await tap(t, key('source-row-b'));
      final width = t.getSize(find.byType(TextField)).width;
      await tap(t, key('dialog-expand'));
      expect(t.getSize(find.byType(TextField)).width, greaterThan(width));
      expect(find.text('gorusme'), findsOneWidget);
      await tap(t, key('dialog-expand'));
      expect(t.getSize(find.byType(TextField)).width, width);
      await tap(
        t,
        find.descendant(
          of: key('source-chip-b'),
          matching: find.byTooltip('Remove'),
        ),
      );
      expect(key('source-chip-b'), findsNothing);
      await tap(t, find.text('Apply'));
      expect(await result, isEmpty);
    },
  );
  testWidgets('palette switches scope without clearing the query', (t) async {
    await _mount(t, const SizedBox.shrink());
    showCommandPalette(t.element(find.byType(Scaffold)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'gorusme');
    await tap(t, key('scope-commands'));
    expect(find.text('No results'), findsOneWidget);
    await tap(t, key('scope-notes'));
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'gorusme',
    );
    expect(key('palette-group-Notes'), findsOneWidget);
  });
  testWidgets(
    'previewing a matching template expands variables without writing a note',
    (t) async {
      final c = await _mount(t, _page(const TemplatesPage()));
      await t.enterText(find.byType(TextField), 'no such template');
      await t.pumpAndSettle();
      expect(key('template-one'), findsNothing);
      await t.enterText(find.byType(TextField), 'gorusme');
      await t.pumpAndSettle();
      await tap(t, key('template-menu-one'));
      await tap(t, find.text('Preview'));
      expect(
        find.descendant(
          of: find.byType(SelectionArea),
          matching: find.text('Plan ${DateTime.now().year}'),
        ),
        findsOneWidget,
      );
      await tap(t, find.byType(DialogCancelButton));
      expect(c.read(libraryProvider).notes.length, 3);
      await tap(t, key('template-one'));
      expect(c.read(libraryProvider).notes.length, 4);
      expect(
        c.read(noteProvider(c.read(openNoteIdProvider)!))?.title,
        'Plan ${DateTime.now().year}',
      );
    },
  );
}
