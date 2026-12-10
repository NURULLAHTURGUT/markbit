import 'dart:io';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';
import 'package:markbit/application/ai_notifier.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/chat_store.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Note sample(String id) => Note(
  id: id,
  title: 'Title $id',
  body: 'Text',
  notebookId: 'general',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late SharedPreferences prefs;
  late FileLibraryRepository repo;
  late ProviderContainer c;

  ProviderContainer container() => ProviderContainer(
    overrides: [
      aiModelsProvider.overrideWith((ref) async => []),
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryRepositoryProvider.overrideWithValue(repo),
      initialLibraryProvider.overrideWithValue(
        LibrarySnapshot(
          notes: [sample('one'), sample('two')],
          notebooks: [
            const Notebook(id: 'general', name: 'General', isInbox: true),
          ],
          tags: [],
          templates: [],
          isFresh: false,
        ),
      ),
      chatStoreProvider.overrideWithValue(PreferenceChatStore(prefs)),
    ],
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('markbit_layout_');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repo = await FileLibraryRepository.open(root: root);
    c = container();
    AppStrings.current = AppStrings(const Locale('en'));
  });

  tearDown(() async {
    await c.read(persistenceProvider).flush();
    c.dispose();
    await root.delete(recursive: true);
  });

  test('sidebar + note is the default and the shortcut cycles layouts', () {
    expect(c.read(sidebarVisibleProvider), isTrue);
    expect(c.read(noteListVisibleProvider), isFalse);
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.sidebarNote);

    final actions = c.read(layoutActionsProvider);
    actions.cycle();
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.listNote);
    expect(c.read(sidebarVisibleProvider), isFalse);
    expect(c.read(noteListVisibleProvider), isTrue);
    actions.cycle();
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.noteOnly);
    expect(c.read(focusModeProvider), isTrue);
    actions.cycle();
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.sidebarNote);
    expect(c.read(focusModeProvider), isFalse);

    // A mix of both panels is no preset; the next step is the main layout.
    c.read(noteListVisibleProvider.notifier).set(true);
    expect(c.read(workspaceLayoutProvider), isNull);
    actions.cycle();
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.sidebarNote);
  });

  test('the chosen layout is remembered, but never note only', () async {
    c.read(layoutActionsProvider).apply(WorkspaceLayout.listNote);
    await c.read(persistenceProvider).flush();
    final next = container();
    addTearDown(next.dispose);
    expect(next.read(workspaceLayoutProvider), WorkspaceLayout.listNote);

    next.read(layoutActionsProvider).apply(WorkspaceLayout.noteOnly);
    await next.read(persistenceProvider).flush();
    final third = container();
    addTearDown(third.dispose);
    expect(third.read(workspaceLayoutProvider), WorkspaceLayout.listNote);
  });

  testWidgets('the toolbar picker switches layouts; Esc leaves note only', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    c.read(notesOverviewProvider.notifier).set(false);
    c.read(openNoteProvider.notifier).open('one');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: c, child: const MarkbitApp()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('layout-picker')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('layout-popover')), findsOneWidget);
    expect(find.text('Sidebar + note'), findsOneWidget);
    expect(find.text('Note list + note'), findsOneWidget);
    expect(find.text('Note only'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('layout-listNote')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('layout-popover')), findsNothing);
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.listNote);

    // App shortcuts use Cmd on macOS and Ctrl elsewhere.
    final mod = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(mod);
    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.sendKeyUpEvent(mod);
    await tester.pumpAndSettle();
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.noteOnly);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(c.read(workspaceLayoutProvider), WorkspaceLayout.listNote);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a hidden sidebar peeks in from the left edge and can be pinned',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      c.read(notesOverviewProvider.notifier).set(false);
      c.read(openNoteProvider.notifier).open('one');
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const MarkbitApp()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sidebar-hide')));
      await tester.pumpAndSettle();
      expect(c.read(sidebarVisibleProvider), isFalse);
      expect(find.byKey(const ValueKey('sidebar-peek')), findsNothing);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: const Offset(700, 450));
      await mouse.moveTo(const Offset(2, 450));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sidebar-peek')), findsOneWidget);

      // Leaving the panel hides it again after a short delay.
      await mouse.moveTo(const Offset(900, 450));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sidebar-peek')), findsNothing);

      await mouse.moveTo(const Offset(2, 450));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sidebar-pin')));
      await tester.pumpAndSettle();
      expect(c.read(sidebarVisibleProvider), isTrue);
      expect(c.read(workspaceLayoutProvider), WorkspaceLayout.sidebarNote);
      expect(find.byKey(const ValueKey('sidebar-peek')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
