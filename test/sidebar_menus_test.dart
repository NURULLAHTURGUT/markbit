import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markbit/core/widgets/sidebar_row.dart';
import 'package:markbit/core/widgets/tag_glyph.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/features/sidebar/sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryRepository implements LibraryRepository {
  @override
  String get location => 'memory';
  @override
  Future<void> saveNote(Note note) async {}
  @override
  Future<void> deleteNote(String id) async {}
  @override
  Future<void> saveMeta({
    required List<Notebook> notebooks,
    required List<Tag> tags,
    required List<NoteTemplate> templates,
  }) async {}
  @override
  Future<LibrarySnapshot> load() async => const LibrarySnapshot(
    notes: [],
    notebooks: [],
    tags: [],
    templates: [],
    isFresh: false,
  );
}

Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryRepositoryProvider.overrideWithValue(_MemoryRepository()),
      initialLibraryProvider.overrideWithValue(
        LibrarySnapshot(
          notes: [
            Note(
              id: 'a',
              title: 'A note',
              body: '',
              createdAt: DateTime(2026, 9, 15),
              updatedAt: DateTime(2026, 9, 15),
              notebookId: 'work',
              tagIds: const ['t1'],
            ),
          ],
          notebooks: const [
            Notebook(id: 'inbox', name: 'General', isInbox: true),
            Notebook(id: 'work', name: 'Work'),
          ],
          tags: [Tag(id: 't1', name: 'urgent', colorValue: 0xFF4C8DF6)],
          templates: const [],
          isFresh: false,
        ),
      ),
    ],
  );
}

Future<ProviderContainer> _pumpSidebar(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = await _container();
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.build(
          Palettes.dark,
        ).copyWith(platform: TargetPlatform.windows),
        home: const Scaffold(
          body: Row(
            children: [
              SizedBox(width: 260, child: Sidebar()),
              Expanded(child: SizedBox.expand(key: ValueKey('elsewhere'))),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

Finder _filterButton(String section) => find.byWidgetPredicate(
  (w) =>
      w is Tooltip &&
      (w.message ?? '').toLowerCase() == 'filter ${section.toLowerCase()}',
);

Finder _field(String hint) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.hintText == hint,
);

Future<void> _settle(WidgetTester tester, ProviderContainer c) async {
  await tester.pump(const Duration(seconds: 5));
  await c.read(persistenceProvider).flush();
}

void main() {
  testWidgets('tag rows show their colour dot and chosen icon', (tester) async {
    final c = await _pumpSidebar(tester);
    final glyph = find.descendant(
      of: find.ancestor(
        of: find.text('urgent'),
        matching: find.byType(SidebarRow),
      ),
      matching: find.byType(TagGlyph),
    );
    expect(glyph, findsOneWidget);
    c
        .read(libraryProvider.notifier)
        .updateTag('t1', icon: TagIconSpec.icon('rocket'), setIcon: true);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: glyph, matching: find.byIcon(LucideIcons.rocket)),
      findsOneWidget,
    );
    await _settle(tester, c);
  });

  testWidgets('an empty notebook filter closes on a click elsewhere', (
    tester,
  ) async {
    final c = await _pumpSidebar(tester);
    await tester.tap(_filterButton('Notebooks').first);
    await tester.pumpAndSettle();
    expect(_field('Filter notebooks'), findsOneWidget);

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('elsewhere'))),
    );
    await tester.pumpAndSettle();
    expect(_field('Filter notebooks'), findsNothing);
    await _settle(tester, c);
  });

  testWidgets('a filter with text stays open; Esc closes it', (tester) async {
    final c = await _pumpSidebar(tester);
    await tester.tap(_filterButton('Tags').first);
    await tester.pumpAndSettle();
    await tester.enterText(_field('Filter tags'), 'urg');
    await tester.pumpAndSettle();

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('elsewhere'))),
    );
    await tester.pumpAndSettle();
    expect(_field('Filter tags'), findsOneWidget);

    await tester.tap(_field('Filter tags'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_field('Filter tags'), findsNothing);
    await _settle(tester, c);
  });

  testWidgets('clicking the search icon of an open empty filter closes it', (
    tester,
  ) async {
    final c = await _pumpSidebar(tester);
    await tester.tap(_filterButton('Notebooks').first);
    await tester.pumpAndSettle();
    expect(_field('Filter notebooks'), findsOneWidget);

    await tester.tap(_filterButton('Notebooks').first);
    await tester.pumpAndSettle();
    expect(_field('Filter notebooks'), findsNothing);
    await _settle(tester, c);
  });

  testWidgets('hovering a notebook shows a ⋯ button that opens its menu', (
    tester,
  ) async {
    final c = await _pumpSidebar(tester);
    final more = find.byKey(const ValueKey('sidebar-row-more'));
    expect(more, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('Work')));
    await tester.pumpAndSettle();
    expect(more, findsOneWidget);

    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Delete notebook'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('elsewhere'))),
    );
    await tester.pumpAndSettle();
    expect(more, findsNothing);
    await _settle(tester, c);
  });

  testWidgets('the ⋯ button opens the menu without selecting the row', (
    tester,
  ) async {
    var tapped = 0;
    Offset? menuAt;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Palettes.dark),
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: SidebarRow(
              icon: Icons.folder,
              label: 'Row',
              onTap: () => tapped++,
              onMenu: (at) => menuAt = at,
            ),
          ),
        ),
      ),
    );
    await mouse.moveTo(tester.getCenter(find.text('Row')));
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('sidebar-row-more'));
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(tapped, 0);
    expect(menuAt, tester.getBottomLeft(more));
  });
}
