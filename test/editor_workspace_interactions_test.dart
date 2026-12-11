import 'dart:io';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/core/widgets/resize_handle.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/features/editor/code_text_editor.dart';
import 'package:markbit/features/editor/note_editor.dart';
import 'package:markbit/features/editor/preview/markdown_preview.dart';
import 'package:markbit/features/notelist/bulk_note_actions.dart';
import 'package:markbit/features/notelist/note_list_pane.dart';
import 'package:markbit/features/notelist/notes_overview.dart';
import 'package:markbit/features/shell/workspace_page.dart';
import 'package:markbit/features/templates/templates_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/feature_library.dart';

const _original = 'Before after';
const _inserted = 'Before Alpha in Work after';

Note _note(String id, String title, String body) => Note(
  id: id,
  title: title,
  body: body,
  notebookId: 'work',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

Finder _filter(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
);

Future<void> _mod(WidgetTester tester, LogicalKeyboardKey key) async {
  final modifier = Platform.isMacOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  final longBody = List.generate(
    80,
    (index) => 'Paragraph ${index + 1} with enough text to render.',
  ).join('\n\n');

  setUp(() async {
    AppStrings.current = AppStrings(const Locale('en'));
    container = await featureLibrary(
      [
        _note('a', 'Alpha', _original),
        _note('b', 'Beta', longBody),
        _note('c', 'Gamma', _original),
      ],
      notebooks: const [
        Notebook(id: 'general', name: 'General', isInbox: true),
        Notebook(id: 'work', name: 'Work'),
      ],
      templates: const [
        NoteTemplate(
          id: 'summary',
          name: 'Summary',
          title: 'New summary',
          body: '{{title}}{{cursor}} in {{notebook}} ',
        ),
        NoteTemplate(id: 'journal', name: 'Journal', body: 'Daily log'),
      ],
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('workspace_layout_v1', 'listNote');
    container
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(sortField: SortField.title, sortAscending: true),
        );
  });

  tearDown(() => container.dispose());

  void testWorkspace(String name, WidgetTesterCallback exercise) {
    testWidgets(
      name,
      (tester) async {
        try {
          await exercise(tester);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await container.read(persistenceProvider).flush();
        }
      },
      variant: TargetPlatformVariant.only(
        Platform.isMacOS ? TargetPlatform.macOS : TargetPlatform.windows,
      ),
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    Widget? home,
    ViewMode mode = ViewMode.live,
    String noteId = 'a',
  }) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container.read(openNoteProvider.notifier).open(noteId);
    container.read(viewModeProvider.notifier).set(mode);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(Palettes.dark),
          home: home ?? const WorkspacePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> palette(WidgetTester tester, String command) async {
    await _mod(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.byType(TextField).last, '>$command');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  testWorkspace('split panes sync both ways and persist independent ratios', (
    tester,
  ) async {
    await pump(tester, noteId: 'b', mode: ViewMode.split);
    final editor = find.byType(CodeTextEditor);
    final preview = find.byType(MarkdownPreview);
    final source = tester.widget<CodeTextEditor>(editor).scrollController;
    final rendered = tester.widget<MarkdownPreview>(preview).scrollController!;
    double fraction(ScrollController controller) =>
        controller.offset / controller.position.maxScrollExtent;

    source.jumpTo(source.position.maxScrollExtent * .35);
    await tester.pumpAndSettle();
    expect(fraction(rendered), closeTo(.35, .01));
    rendered.jumpTo(rendered.position.maxScrollExtent * .72);
    await tester.pumpAndSettle();
    expect(fraction(source), closeTo(.72, .01));

    final editorHandle = find.descendant(
      of: find.byType(NoteEditor),
      matching: find.byType(ResizeHandle),
    );
    final before = tester.getSize(editor).width;
    await tester.drag(editorHandle, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(editor).width, greaterThan(before + 50));
    final sourceRatio = container.read(settingsProvider).sourceSplitRatio;
    expect(sourceRatio, greaterThan(.5));

    container.read(viewModeProvider.notifier).set(ViewMode.edit);
    container.read(openNoteProvider.notifier).openSideBySide('a');
    await tester.pumpAndSettle();
    final noteHandle = find.byType(ResizeHandle).last;
    final primary = find.byWidgetPredicate(
      (widget) => widget is NoteEditor && widget.noteId == 'b',
    );
    final primaryWidth = tester.getSize(primary).width;
    await tester.drag(noteHandle, const Offset(-1000, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(primary).width, closeTo(360, 1));
    expect(tester.getSize(primary).width, lessThan(primaryWidth));
    final noteRatio = container.read(settingsProvider).noteSplitRatio;
    expect(noteRatio, lessThan(.5));

    await container.read(persistenceProvider).flush();
    final saved = container.read(settingsStoreProvider).load();
    expect(saved.sourceSplitRatio, sourceRatio);
    expect(saved.noteSplitRatio, noteRatio);
    expect(AppSettings.fromJson({}).sourceSplitRatio, .5);
    expect(AppSettings.fromJson({}).noteSplitRatio, .5);
  });

  testWorkspace('Source shortcut and note filter navigation work by keyboard', (
    tester,
  ) async {
    await pump(tester);
    await _mod(tester, LogicalKeyboardKey.digit4);
    expect(container.read(noteUiProvider('a')).mode, ViewMode.edit);

    final filter = _filter('Filter');
    await tester.enterText(filter, 'a');
    Future<void> move(LogicalKeyboardKey key, String id) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      final tile = tester.widget<NoteTile>(
        find.byWidgetPredicate(
          (widget) => widget is NoteTile && widget.note.id == id,
        ),
      );
      expect(tile.selected, isTrue);
      expect(container.read(filterFocusProvider).hasPrimaryFocus, isTrue);
    }

    await move(LogicalKeyboardKey.arrowDown, 'a');
    await move(LogicalKeyboardKey.arrowDown, 'b');
    await move(LogicalKeyboardKey.arrowDown, 'c');
    await move(LogicalKeyboardKey.arrowUp, 'b');
    expect(container.read(openNoteIdProvider), 'a');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(container.read(openNoteIdProvider), 'b');
  });

  testWorkspace('note list, overview and palette can open a second note', (
    tester,
  ) async {
    await pump(tester);
    final open = container.read(openNoteProvider.notifier);
    final beta = find.byKey(const ValueKey('b'));
    await tester.tap(
      beta,
      pointer: 70,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open side by side'));
    await tester.pumpAndSettle();
    expect(container.read(openNoteProvider).secondaryId, 'b');

    open.split(null);
    container.read(notesOverviewProvider.notifier).set(true);
    await tester.pumpAndSettle();
    final more = find.descendant(
      of: find.descendant(
        of: find.byType(NotesOverview),
        matching: find.byKey(const ValueKey('c')),
      ),
      matching: find.byTooltip('More'),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open side by side'));
    await tester.pumpAndSettle();
    expect(container.read(openNoteProvider).secondaryId, 'c');
    expect(container.read(notesOverviewProvider), isFalse);

    open.split(null);
    await tester.pumpAndSettle();
    await palette(tester, 'open side by side');
    await tester.enterText(_filter('Search'), 'Beta');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beta').last);
    await tester.pumpAndSettle();
    expect(container.read(openNoteProvider).secondaryId, 'b');
    expect(container.read(openNoteIdProvider), 'a');

    open.split(null);
    container.read(noteSelectionProvider.notifier).toggle('c');
    await tester.pumpAndSettle();
    await palette(tester, 'open side by side');
    expect(_filter('Search'), findsNothing);
    expect(container.read(openNoteProvider).secondaryId, 'c');
  });

  for (final mode in [ViewMode.edit, ViewMode.live]) {
    testWorkspace('template at the ${mode.name} caret undoes in one step', (
      tester,
    ) async {
      await pump(tester, mode: mode);
      final body = find.widgetWithText(TextField, _original);
      await tester.tap(body);
      await tester.pump(const Duration(milliseconds: 550));
      final controller = tester.widget<TextField>(body).controller!;
      controller.selection = const TextSelection.collapsed(offset: 7);
      await palette(tester, 'insert template');
      await tester.enterText(_filter('Search'), 'SUM');
      await tester.pumpAndSettle();
      expect(find.text('Journal'), findsNothing);
      await tester.tap(find.text('Summary'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 550));

      final updated = find.widgetWithText(TextField, _inserted);
      expect(updated, findsOneWidget);
      expect(
        tester.widget<TextField>(updated).controller!.selection.extentOffset,
        'Before Alpha'.length,
      );
      expect(container.read(openNoteIdProvider), 'a');
      await _mod(tester, LogicalKeyboardKey.keyZ);
      expect(find.widgetWithText(TextField, _original), findsOneWidget);
    });
  }

  testWorkspace('templates dialog requires a name and still creates notes', (
    tester,
  ) async {
    await pump(
      tester,
      mode: ViewMode.edit,
      home: Builder(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () => showTemplatesDialog(context),
                child: const Text('Templates'),
              ),
              const Expanded(child: EditorPane()),
            ],
          ),
        ),
      ),
    );
    final source = tester.widget<CodeTextEditor>(find.byType(CodeTextEditor));
    source.controller.selection = const TextSelection.collapsed(offset: 7);
    await tester.tap(find.text('Templates'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Insert template…'), findsNWidgets(2));
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(DialogListItem, 'Journal'),
        matching: find.byTooltip('Insert template…'),
      ),
    );
    await tester.pumpAndSettle();
    expect(source.controller.text, 'Before Daily logafter');
    expect(container.read(openNoteIdProvider), 'a');

    await tester.tap(find.text('Templates'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New template'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Save');
    final name = find.widgetWithText(TextField, 'Template name');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(name, '   ');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(name, 'Named');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    final created = container.read(openNoteIdProvider);
    expect(created, isNot('a'));
    expect(container.read(noteProvider(created!))?.title, 'New summary');
  });
}
