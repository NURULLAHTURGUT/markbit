import 'dart:ui' show Tristate;

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/core/widgets/app_search_field.dart';
import 'package:markbit/core/widgets/kit/cascade_menu.dart';
import 'package:markbit/core/widgets/window_frame.dart';
import 'package:markbit/features/sidebar/sidebar.dart';

import 'support/app_driver.dart';

void main() {
  for (final width in [480.0, 720.0, 1024.0]) {
    testWidgets('every page fits next to the window buttons at $width', (
      t,
    ) async {
      WindowFrame.custom.value = true;
      addTearDown(() => WindowFrame.custom.value = false);
      final c = await pumpApp(
        t,
        notes: [textNote('a', 'Alpha')],
        size: Size(width, 760),
      );
      final right = width - WindowFrame.buttonsWidth;
      for (final page in [null, ...AppPage.values]) {
        if (page != null) c.read(appPageProvider.notifier).show(page);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$page');
        for (final button in [
          ...find.byType(FilledButton).evaluate(),
          ...find.byType(OutlinedButton).evaluate(),
        ]) {
          final box = button.renderObject! as RenderBox;
          final rect = box.localToGlobal(Offset.zero) & box.size;
          if (rect.top < 44) {
            expect(rect.right, lessThanOrEqualTo(right), reason: '$page');
          }
        }
      }
      await closeApp(t);
    });
  }

  for (final zoom in [.8, 1.5]) {
    testWidgets('headers end where the window buttons start at zoom $zoom', (
      t,
    ) async {
      WindowFrame.custom.value = true;
      addTearDown(() => WindowFrame.custom.value = false);
      const width = 720.0;
      final c = await pumpApp(
        t,
        notes: [textNote('a', 'Alpha')],
        size: const Size(width, 760),
        zoom: zoom,
      );
      final buttons = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Minimize',
      );
      final caption = t.getRect(buttons);
      expect(
        width - caption.left,
        moreOrLessEquals(WindowFrame.buttonsWidth * zoom, epsilon: .5),
      );
      expect(
        caption.height,
        moreOrLessEquals(WindowFrame.buttonsHeight * zoom, epsilon: .5),
      );
      for (final page in [null, ...AppPage.values]) {
        if (page != null) c.read(appPageProvider.notifier).show(page);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$page');
        for (final button in [
          ...find.byType(FilledButton).evaluate(),
          ...find.byType(OutlinedButton).evaluate(),
        ]) {
          final rect = t.getRect(find.byElementPredicate((e) => e == button));
          if (rect.top < caption.bottom) {
            expect(
              rect.right,
              lessThanOrEqualTo(caption.left + .5),
              reason: '$page',
            );
          }
        }
      }
      await closeApp(t);
    });
  }

  group('template menu', () {
    // The page is an AppDialog itself.
    final dialogs = find.byType(AppDialog);
    for (final entry in ['Preview', 'Edit template', 'Delete template']) {
      testWidgets('$entry works with a mouse', (t) async {
        await pumpApp(t, page: AppPage.templates);
        final mouse = await addMouse(t);
        await click(t, mouse, find.byKey(const ValueKey('template-menu-x')));
        expect(dialogs, findsOneWidget);
        await click(t, mouse, find.text(entry));
        expect(dialogs, findsNWidgets(2));
        await closeApp(t);
      });
    }
  });

  testWidgets('hovering never takes an open menu away from its button', (
    t,
  ) async {
    final c = await pumpApp(
      t,
      notes: [
        textNote(
          'a',
          'Alpha',
          body: '- [ ] Call back <!-- task:t1 due:2026-01-02T00:00:00.000 -->',
        ),
        textNote('b', 'Beta'),
      ],
    );
    final mouse = await addMouse(t);
    var opened = 0;
    for (final page in [null, ...AppPage.values]) {
      if (page == null) {
        c.read(navFilterProvider.notifier).select(const NavFilter.all());
      } else {
        c.read(appPageProvider.notifier).show(page);
      }
      await t.pumpAndSettle();
      final buttons = find.byWidgetPredicate((w) => w is PopupMenuButton);
      for (final element in buttons.evaluate().toList()) {
        final button = find.byElementPredicate((e) => e == element);
        if (button.hitTestable().evaluate().isEmpty) continue;
        final state = (element as StatefulElement).state;
        final entries = find.byWidgetPredicate(
          (w) => w is PopupMenuItem || w is PopupMenuDivider,
        );
        expect(entries, findsNothing);
        await click(t, mouse, button);
        expect(entries, findsWidgets, reason: '$page ${element.widget}');
        // The pointer now rests on the menu instead of the row.
        await mouse.moveTo(const Offset(640, 799));
        await t.pumpAndSettle();
        expect(entries, findsWidgets, reason: '$page ${element.widget}');
        expect(state.mounted, isTrue, reason: '$page ${element.widget}');
        opened++;
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
      }
    }
    expect(opened, greaterThan(3));
    await closeApp(t);
  });

  group('page header', () {
    testWidgets('keeps a long description behind an "i"', (t) async {
      await pumpApp(t, page: AppPage.tasks);
      const text = 'Tasks from all notes.';
      expect(find.textContaining(text), findsNothing);
      final mouse = await addMouse(t);
      await hover(
        t,
        mouse,
        find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message ?? '').startsWith(text),
        ),
      );
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining(text), findsOneWidget);
      expect(t.getSize(find.textContaining(text)).width, lessThan(340));
      await closeApp(t);
    });

    testWidgets('moves the window on every page', (t) async {
      final calls = <String>[];
      const channel = MethodChannel('markbit/window_frame');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call.method);
        return null;
      });
      WindowFrame.custom.value = true;
      addTearDown(() {
        WindowFrame.custom.value = false;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
      });
      final c = await pumpApp(t, size: const Size(1600, 800));
      for (final page in AppPage.values) {
        c.read(appPageProvider.notifier).show(page);
        await t.pumpAndSettle();
        final header = t.getRect(find.byType(WindowDragArea).last);
        // From the title up to where the first button may be.
        for (final dx in [
          70.0,
          if (page != AppPage.calendar) ...[110.0, 170.0, 240.0],
        ]) {
          calls.clear();
          final from = header.centerLeft + Offset(dx, 0);
          final icon = find.byWidgetPredicate(
            (w) => w is Tooltip,
            description: 'tooltip',
          );
          if (icon.evaluate().any(
            (e) => t
                .getRect(find.byElementPredicate((x) => x == e))
                .contains(from),
          )) {
            continue;
          }
          await t.dragFrom(from, const Offset(60, 8));
          await t.pumpAndSettle();
          expect(calls, contains('startDrag'), reason: '$page at $dx');
        }
      }
      await closeApp(t);
    });
  });

  testWidgets('recent notes are on the Today page, not in the sidebar', (
    t,
  ) async {
    await pumpApp(t, notes: [textNote('a', 'Alpha')], page: AppPage.today);
    expect(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.text('Recently opened'),
      ),
      findsNothing,
    );
    expect(find.text('Recently opened'), findsOneWidget);
    await closeApp(t);
  });

  testWidgets('quick add looks like the other fields', (t) async {
    await pumpApp(t, page: AppPage.today);
    final field = find.byKey(const ValueKey('today-quick-add'));
    expect(
      find.ancestor(of: field, matching: find.byType(AppSearchField)),
      findsOneWidget,
    );
    expect(find.byTooltip('Add'), findsNothing);
    await t.enterText(field, 'Buy milk');
    await t.pump();
    await t.tap(find.byTooltip('Add'));
    await t.pumpAndSettle();
    expect(find.text('Buy milk'), findsOneWidget);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    await closeApp(t);
  });

  for (final width in [1280.0, 480.0]) {
    testWidgets('All Notes shows its import button at $width', (t) async {
      final c = await pumpApp(
        t,
        notes: [textNote('a', 'Alpha')],
        size: Size(width, 800),
      );
      c.read(navFilterProvider.notifier).select(const NavFilter.all());
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('overview-import')));
      await t.pumpAndSettle();
      expect(find.text('Drop files or a folder here'), findsOneWidget);
      expect(find.text('Obsidian vault'), findsOneWidget);
      await closeApp(t);
    });
  }

  group('Insert menu', () {
    Future<TestGesture> open(WidgetTester t) async {
      final c = await pumpApp(t, notes: [textNote('a', 'Alpha')]);
      c.read(openNoteProvider.notifier).open('a');
      await t.pumpAndSettle();
      final mouse = await addMouse(t);
      await click(t, mouse, find.byKey(const ValueKey('toolbar-insert')));
      expect(find.byKey(const ValueKey('toolbar-insert-menu')), findsOneWidget);
      return mouse;
    }

    const menu = ValueKey('toolbar-insert-menu');
    const submenu = ValueKey('toolbar-insert-submenu');
    Finder row(String label) => find.descendant(
      of: find.byType(CascadeMenu),
      matching: find.text(label),
    );

    testWidgets('opens submenus on hover beside the menu', (t) async {
      final mouse = await open(t);
      expect(find.byKey(submenu), findsNothing);
      await hover(t, mouse, row('Callout'));
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(find.byKey(submenu), findsOneWidget);
      expect(row('Tip'), findsOneWidget);
      expect(find.byKey(menu), findsOneWidget);
      // On either side, touching but not covering it.
      expect(
        t
            .getRect(find.byKey(submenu))
            .intersect(t.getRect(find.byKey(menu)))
            .width,
        inInclusiveRange(0, 4),
      );

      // Another entry replaces it, a plain one closes it.
      await hover(t, mouse, row('Math'));
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(row('Tip'), findsNothing);
      expect(row('Math block'), findsOneWidget);
      await hover(t, mouse, row('Quote'));
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(find.byKey(submenu), findsNothing);
      expect(find.byKey(menu), findsOneWidget);
      await closeApp(t);
    });

    testWidgets('a click on a submenu entry keeps the menu, its rows insert', (
      t,
    ) async {
      final mouse = await open(t);
      await click(t, mouse, row('Callout'));
      expect(find.byKey(menu), findsOneWidget);
      expect(find.byKey(submenu), findsOneWidget);
      await click(t, mouse, row('Tip'));
      expect(find.byType(CascadeMenu), findsNothing);
      await t.pumpAndSettle();
      final c = ProviderScope.containerOf(t.element(find.byType(Sidebar)));
      await t.pump(const Duration(seconds: 2));
      expect(c.read(noteProvider('a'))!.body, contains('[!tip]'));
      await closeApp(t);
    });

    testWidgets('works with the keyboard', (t) async {
      final mouse = await open(t);
      Future<void> press(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }

      await hover(t, mouse, row('Callout'));
      await t.pumpAndSettle();
      await press(LogicalKeyboardKey.arrowRight);
      expect(find.byKey(submenu), findsOneWidget);
      await press(LogicalKeyboardKey.escape);
      expect(find.byKey(submenu), findsNothing);
      expect(find.byKey(menu), findsOneWidget);
      await press(LogicalKeyboardKey.enter);
      expect(find.byKey(submenu), findsOneWidget);
      await press(LogicalKeyboardKey.arrowLeft);
      await press(LogicalKeyboardKey.escape);
      expect(find.byType(CascadeMenu), findsNothing);
      await closeApp(t);
    });

    testWidgets('keys win over a submenu that is about to open', (t) async {
      final mouse = await open(t);
      await click(t, mouse, row('Callout'));
      expect(row('Tip'), findsOneWidget);
      // Passing another entry with a submenu, then a key before it opens.
      await mouse.moveTo(t.getCenter(row('Math')));
      await t.pump(const Duration(milliseconds: 20));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.byKey(submenu), findsNothing);
      expect(find.byKey(menu), findsOneWidget);
      await closeApp(t);
    });

    testWidgets('tells a screen reader the row the keys are on', (t) async {
      final semantics = t.ensureSemantics();
      final mouse = await open(t);
      await mouse.moveTo(const Offset(1200, 700));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      List<String> focused() => [
        for (final row
            in find
                .descendant(of: find.byKey(menu), matching: find.byType(Text))
                .evaluate())
          if (t.getSemantics(find.byElementPredicate((e) => e == row))
              case final node
              when node.getSemanticsData().flagsCollection.isFocused ==
                  Tristate.isTrue)
            node.getSemanticsData().label,
      ];
      final first = focused().toSet();
      expect(first, hasLength(1));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(focused().toSet(), hasLength(1));
      expect(focused().toSet(), isNot(first));
      await closeApp(t);
      semantics.dispose();
    });

    testWidgets('a click beside it only closes it', (t) async {
      final mouse = await open(t);
      await mouse.moveTo(const Offset(1200, 700));
      await mouse.down(const Offset(1200, 700));
      await mouse.up();
      await t.pumpAndSettle();
      expect(find.byType(CascadeMenu), findsNothing);
      await closeApp(t);
    });
  });

  for (final zoom in [1.0, 1.5]) {
    testWidgets('menus open at the pointer at zoom $zoom', (t) async {
      final c = await pumpApp(t, notes: [textNote('a', 'Alpha')], zoom: zoom);
      c.read(openNoteProvider.notifier).open('a');
      await t.pumpAndSettle();
      Future<Offset> click(Finder text) async {
        final at = t.getTopLeft(text) + const Offset(20, 8);
        await t.tapAt(
          at,
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
        return at;
      }

      // The text of the note has a menu of its own …
      final body = editorField('Some text');
      var at = await click(body);
      final menu = t.getRect(find.byKey(const ValueKey('block-context-menu')));
      // Text menus open at the right-clicked point, a tall one moves up.
      expect((menu.left - at.dx).abs(), lessThan(4));
      expect(menu.top, greaterThan(0));
      expect(menu.top, lessThanOrEqualTo(at.dy + 4));
      expect(menu.bottom, greaterThanOrEqualTo(at.dy));
      // Its rows work, a click elsewhere closes it.
      await t.tap(find.text('Insert').last);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('block-context-submenu')), findsOne);
      await t.tapAt(const Offset(5, 795));
      await t.pumpAndSettle();
      expect(find.byType(CascadeMenu), findsNothing);

      // … and every other field the one of the system.
      final title = editorField('Alpha');
      at = await click(title);
      final system = t.getRect(
        find.byType(DesktopTextSelectionToolbarButton).first,
      );
      expect((system.left - at.dx).abs(), lessThan(16));
      expect((system.top - at.dy).abs(), lessThan(16));
      await t.tap(find.text('Select all'));
      await t.pumpAndSettle();
      expect(
        t.widget<EditableText>(editorField('Alpha')).controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 5),
      );
      await closeApp(t);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}
