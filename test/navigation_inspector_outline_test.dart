// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/domain/search_query.dart';
import 'package:markbit/features/command_palette/command_palette.dart';
import 'package:markbit/features/editor/note_editor.dart';
import 'package:markbit/features/editor/note_info.dart';

import 'support/feature_library.dart';

Note _note(String id, String title, String body) => Note(
  id: id,
  title: title,
  body: body,
  createdAt: DateTime(2026, 3, 1, 10, 30),
  updatedAt: DateTime(2026, 3, 2, 14, 45),
);

Future<void> _mountHost(
  WidgetTester tester,
  ProviderContainer container, {
  Size size = const Size(1100, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.build(
          Palettes.light,
        ).copyWith(platform: TargetPlatform.windows),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final id = ref.watch(openNoteIdProvider);
              if (id == null) return const SizedBox.shrink();
              return NoteEditor(key: ValueKey(id), noteId: id);
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  group('Item 23: Jump to matched passage', () {
    test(
      'firstMatchRange finds exact folded character offsets across lines',
      () {
        const body = 'First line\nSecond café line\nThird line';
        expect(firstMatchRange(body, {'cafe'}), (18, 22));
        expect(firstMatchRange(body, {'missing'}), isNull);
        expect(firstMatchRange('', {'cafe'}), isNull);
      },
    );

    test(
      'backlinkReferencesTo and unlinkedMentionsTo carry match offsets',
      () async {
        final target = _note('target', 'Alpha', '');
        final linked = _note(
          'linked',
          'Linked',
          'Intro text.\nSee [[Alpha]] here.',
        );
        final mentioned = _note(
          'mentioned',
          'Mentioned',
          'Line one.\nPlain Alpha mention.',
        );
        final container = await featureLibrary([target, linked, mentioned]);
        addTearDown(container.dispose);

        final lib = container.read(libraryProvider);
        final backlinks = lib.backlinkReferencesTo(target).toList();
        expect(backlinks, hasLength(1));
        expect(
          linked.body.substring(backlinks.single.start, backlinks.single.end),
          '[[Alpha]]',
        );

        final mentions = lib.unlinkedMentionsTo(target).toList();
        expect(mentions, hasLength(1));
        expect(
          mentioned.body.substring(mentions.single.start, mentions.single.end),
          'Alpha',
        );
      },
    );

    testWidgets(
      'Command palette search hit selects and scrolls to passage in Source mode',
      (tester) async {
        final filler = List.filled(55, 'Filler paragraph line.').join('\n');
        final needle = 'quasar-beacon';
        final targetBody = '$filler\nFound $needle right here.\n$filler';
        final container = await featureLibrary([
          _note('one', 'Start', 'Nothing here'),
          _note('two', 'Deep note', targetBody),
        ]);
        addTearDown(container.dispose);

        container.read(viewModeProvider.notifier).set(ViewMode.edit);
        container.read(openNoteProvider.notifier).open('one');
        await _mountHost(tester, container);

        final ctx = tester.element(find.byType(NoteEditor));
        showCommandPalette(ctx);
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).last, needle);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Deep note'));
        await tester.pumpAndSettle();

        expect(container.read(openNoteIdProvider), 'two');
        final expectedStart = targetBody.indexOf(needle);
        final editorField = tester.widget<TextField>(
          find.byWidgetPredicate(
            (w) => w is TextField && w.controller?.text == targetBody,
          ),
        );
        expect(
          editorField.controller!.selection,
          TextSelection(
            baseOffset: expectedStart,
            extentOffset: expectedStart + needle.length,
          ),
        );
        final scrollables = tester.widgetList<Scrollable>(
          find.descendant(
            of: find.byType(NoteEditor),
            matching: find.byType(Scrollable),
          ),
        );
        expect(
          scrollables.any(
            (s) =>
                (s.controller?.hasClients ?? false) && s.controller!.offset > 0,
          ),
          isTrue,
        );
        await _unmount(tester);
      },
    );

    testWidgets(
      'Backlink jump in Live mode reveals the matched passage in target note',
      (tester) async {
        final filler = List.filled(45, 'Filler paragraph.').join('\n\n');
        final sourceBody = '$filler\n\nSee [[Target]] in context.\n\n$filler';
        final container = await featureLibrary([
          _note('target', 'Target', 'Target body'),
          _note('source', 'Source', sourceBody),
        ]);
        addTearDown(container.dispose);

        container.read(viewModeProvider.notifier).set(ViewMode.live);
        container.read(openNoteProvider.notifier).open('target');
        await _mountHost(tester, container);

        await tester.tap(find.byKey(const ValueKey('status-backlinks-chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Source'));
        await tester.pumpAndSettle();

        expect(container.read(openNoteIdProvider), 'source');
        // BlockEditorHandle.jumpTo scrolls the matched block into view.
        final scrollables = tester.widgetList<Scrollable>(
          find.descendant(
            of: find.byType(NoteEditor),
            matching: find.byType(Scrollable),
          ),
        );
        final moved = scrollables.any(
          (s) =>
              (s.controller?.hasClients ?? false) && s.controller!.offset > 0,
        );
        expect(moved, isTrue);
        await _unmount(tester);
      },
    );

    testWidgets('Queued reveal scrolls to closest line in Preview mode', (
      tester,
    ) async {
      final filler = List.filled(45, 'Filler paragraph.').join('\n\n');
      const needle = 'preview-needle';
      final body = '$filler\n\n## Section\n\nHere is $needle.\n\n$filler';
      final container = await featureLibrary([_note('one', 'Long', body)]);
      addTearDown(container.dispose);

      container.read(viewModeProvider.notifier).set(ViewMode.preview);
      final start = body.indexOf(needle);
      container
          .read(libraryProvider.notifier)
          .queueReveal('one', start, start + needle.length);
      container.read(openNoteProvider.notifier).open('one');
      await _mountHost(tester, container);

      final scrollables = tester.widgetList<Scrollable>(
        find.descendant(
          of: find.byType(NoteEditor),
          matching: find.byType(Scrollable),
        ),
      );
      final moved = scrollables.any(
        (s) => (s.controller?.hasClients ?? false) && s.controller!.offset > 0,
      );
      expect(moved, isTrue);
      await _unmount(tester);
    });

    testWidgets('Jumping to a passage in the already-open note reveals it', (
      tester,
    ) async {
      final filler = List.filled(55, 'Filler line.').join('\n');
      const needle = 'same-note-hit';
      final body = '$filler\nTarget $needle here.\n$filler';
      final container = await featureLibrary([_note('one', 'Current', body)]);
      addTearDown(container.dispose);

      container.read(viewModeProvider.notifier).set(ViewMode.edit);
      container.read(openNoteProvider.notifier).open('one');
      await _mountHost(tester, container);

      final start = body.indexOf(needle);
      container
          .read(libraryProvider.notifier)
          .queueReveal('one', start, start + needle.length);
      await tester.pumpAndSettle();

      final editorField = tester.widget<TextField>(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == body,
        ),
      );
      expect(
        editorField.controller!.selection,
        TextSelection(baseOffset: start, extentOffset: start + needle.length),
      );
      final scrollables = tester.widgetList<Scrollable>(
        find.descendant(
          of: find.byType(NoteEditor),
          matching: find.byType(Scrollable),
        ),
      );
      expect(
        scrollables.any(
          (s) =>
              (s.controller?.hasClients ?? false) && s.controller!.offset > 0,
        ),
        isTrue,
      );
      await _unmount(tester);
    });
  });

  group('Item 28: Backlinks chip, Outgoing links, Unified Note Info', () {
    test('outgoingLinksFrom resolves wiki and markbit links cleanly', () async {
      final a = _note(
        'a',
        'A',
        'Links to [[B]], [[id:c|Custom]], [[B]] again, [[A]], '
            '[D](markbit://note/d), [[Missing]], [[Trashed]], [[Canvas]].',
      );
      final b = _note('b', 'B', '');
      final c = _note('c', 'C', '');
      final d = _note('d', 'D', '');
      final trashed = _note('t', 'Trashed', '').copyWith(trashed: true);
      final canvas = _note('v', 'Canvas', '').copyWith(kind: NoteKind.canvas);
      final container = await featureLibrary([a, b, c, d, trashed, canvas]);
      addTearDown(container.dispose);

      final outgoing = container.read(libraryProvider).outgoingLinksFrom(a);
      expect(outgoing.map((n) => n.id).toList(), ['b', 'c', 'd']);
    });

    testWidgets(
      'Status bar shows backlink count chip only when > 0 and opens NoteInfo',
      (tester) async {
        final container = await featureLibrary([
          _note('one', 'Target', 'Links to [[Two]]'),
          _note('two', 'Two', 'No backlink yet'),
          _note('three', 'Three', 'Plain'),
        ]);
        addTearDown(container.dispose);

        container.read(openNoteProvider.notifier).open('one');
        await _mountHost(tester, container);

        expect(
          find.byKey(const ValueKey('status-backlinks-chip')),
          findsNothing,
        );

        container
            .read(libraryProvider.notifier)
            .updateContent('two', body: 'Back to [[Target]]');
        await tester.pumpAndSettle();
        expect(find.text('1 backlink'), findsOneWidget);

        container
            .read(libraryProvider.notifier)
            .updateContent('three', body: 'Also [[Target]]');
        await tester.pumpAndSettle();
        expect(find.text('2 backlinks'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('status-backlinks-chip')));
        await tester.pumpAndSettle();
        expect(find.byType(NoteInfo), findsOneWidget);
        expect(find.text('Backlinks'), findsOneWidget);
        await tester.drag(find.byType(NoteInfo), const Offset(0, -250));
        await tester.pumpAndSettle();
        expect(find.text('Outgoing links'), findsOneWidget);
        expect(find.text('Two'), findsWidgets);
        await _unmount(tester);
      },
    );

    testWidgets(
      'NoteInfo lists Outgoing links, Lines, and ID and opens target on tap',
      (tester) async {
        final a = _note('note-a', 'Alpha', 'Line 1\nSee [[Beta]]\nLine 3');
        final b = _note('note-b', 'Beta', 'Body');
        final container = await featureLibrary([a, b]);
        addTearDown(container.dispose);

        final opened = <String>[];
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.build(Palettes.light),
              home: Scaffold(
                body: NoteInfo(note: a, body: a.body, onOpenNote: opened.add),
              ),
            ),
          ),
        );

        expect(find.text('Outgoing links'), findsOneWidget);
        expect(find.text('Beta'), findsOneWidget);
        expect(find.text('Lines'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(find.text('ID'), findsOneWidget);
        expect(find.text('note-a'), findsOneWidget);

        await tester.tap(find.text('Beta'));
        expect(opened, ['note-b']);
      },
    );

    testWidgets('Header More menu Note info opens unified inspector dialog', (
      tester,
    ) async {
      final container = await featureLibrary([
        _note('one', 'One', 'Go to [[Two]]'),
        _note('two', 'Two', 'From [[One]]'),
      ]);
      addTearDown(container.dispose);

      container.read(openNoteProvider.notifier).open('one');
      await _mountHost(tester, container);

      await tester.tap(find.byIcon(LucideIcons.ellipsisVertical));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Note info'));
      await tester.pumpAndSettle();

      expect(find.byType(AppDialog), findsOneWidget);
      expect(find.byType(NoteInfo), findsOneWidget);
      expect(find.text('Backlinks'), findsOneWidget);
      expect(find.text('ID'), findsOneWidget);
      expect(find.text('one'), findsOneWidget);
      await tester.drag(find.byType(NoteInfo), const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(find.text('Outgoing links'), findsOneWidget);
      expect(find.text('Unlinked mentions'), findsOneWidget);

      // Clicking an outgoing link inside the dialog navigates and closes it.
      await tester.tap(find.text('Two').last);
      await tester.pumpAndSettle();
      expect(find.byType(AppDialog), findsNothing);
      expect(container.read(openNoteIdProvider), 'two');
      await _unmount(tester);
    });
  });

  group('Item 31: Outline pin toggle and overlap dismissal', () {
    testWidgets(
      'Header outline toggle appears for 2+ headings and pins/unpins the card',
      (tester) async {
        final container = await featureLibrary([
          _note('one', 'Single', '# Only one heading'),
          _note('two', 'Multi', '# First\n\nBody\n\n## Second\n\nMore'),
        ]);
        addTearDown(container.dispose);

        container.read(openNoteProvider.notifier).open('one');
        await _mountHost(tester, container);
        expect(find.byKey(const ValueKey('outline-toggle')), findsNothing);

        container.read(openNoteProvider.notifier).open('two');
        await tester.pumpAndSettle();
        final toggle = find.byKey(const ValueKey('outline-toggle'));
        final card = find.byKey(const ValueKey('headings-minimap-card'));
        expect(toggle, findsOneWidget);
        expect(card, findsNothing);

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsNothing);
        await _unmount(tester);
      },
    );

    testWidgets(
      'Narrow pane (<1360px) dismisses pinned outline on Esc and outside click',
      (tester) async {
        final container = await featureLibrary([
          _note('one', 'Outline', '# Alpha\n\nText\n\n## Beta\n\nMore'),
        ]);
        addTearDown(container.dispose);

        container.read(openNoteProvider.notifier).open('one');
        await _mountHost(tester, container, size: const Size(1100, 800));

        final toggle = find.byKey(const ValueKey('outline-toggle'));
        final card = find.byKey(const ValueKey('headings-minimap-card'));

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);

        // Escape dismisses overlapping outline card.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsNothing);

        // Pin again, then tap outside (right side of pane) to dismiss.
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);

        await tester.tapAt(const Offset(900, 400));
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsNothing);
        await _unmount(tester);
      },
    );

    testWidgets(
      'Wide pane (>=1360px) keeps pinned outline open on Esc and outside click',
      (tester) async {
        final container = await featureLibrary([
          _note('one', 'Outline', '# Alpha\n\nText\n\n## Beta\n\nMore'),
        ]);
        addTearDown(container.dispose);

        container.read(openNoteProvider.notifier).open('one');
        await _mountHost(tester, container, size: const Size(1440, 800));

        final toggle = find.byKey(const ValueKey('outline-toggle'));
        final card = find.byKey(const ValueKey('headings-minimap-card'));

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);

        await tester.tapAt(const Offset(1100, 400));
        await tester.pumpAndSettle();
        expect(card.hitTestable(), findsOneWidget);
        await _unmount(tester);
      },
    );
  });
}
