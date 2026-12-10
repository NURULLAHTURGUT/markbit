// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/shortcuts.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/features/settings/shortcuts_tab.dart';

import 'support/feature_library.dart';

Future<void> _chord(WidgetTester tester, KeyCombo combo) async {
  final modifiers = [
    if (combo.control) LogicalKeyboardKey.controlLeft,
    if (combo.meta) LogicalKeyboardKey.metaLeft,
    if (combo.alt) LogicalKeyboardKey.altLeft,
    if (combo.shift) LogicalKeyboardKey.shiftLeft,
  ];
  for (final key in modifiers) {
    await tester.sendKeyDownEvent(key);
  }
  await tester.sendKeyEvent(combo.key);
  for (final key in modifiers.reversed) {
    await tester.sendKeyUpEvent(key);
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'reserved keys keep recording and Replace unassigns the other action',
    (tester) async {
      final container = await featureLibrary([]);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.build(Palettes.light),
            home: const Scaffold(
              body: SingleChildScrollView(child: ShortcutsTab()),
            ),
          ),
        ),
      );
      await tester.tap(find.text('New note'));
      await tester.pumpAndSettle();
      await _chord(
        tester,
        const KeyCombo(LogicalKeyboardKey.digit1, alt: true),
      );
      expect(find.textContaining('Reserved for “Go to tab'), findsOneWidget);
      expect(find.text('Replace'), findsNothing);
      expect(find.text('Save'), findsNothing);
      await tester.tap(find.text('Choose another'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for keys…'), findsOneWidget);

      final shortcut = AppShortcut.reopenTab.defaultCombo;
      await _chord(tester, shortcut);
      expect(find.text('Already used by “Reopen closed tab”.'), findsOneWidget);
      await tester.tap(find.text('Choose another'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).shortcuts, isEmpty);
      await _chord(tester, shortcut);
      await tester.tap(find.text('Replace'));
      await tester.pumpAndSettle();

      final keys = container.read(shortcutsProvider);
      expect(keys[AppShortcut.newNote], shortcut);
      expect(keys[AppShortcut.reopenTab]!.isBound, isFalse);
      expect(
        AppShortcut.reopenTab.binding(
          container.read(settingsProvider).shortcuts,
        ),
        KeyCombo.unbound,
      );
      expect(find.text('Unassigned'), findsOneWidget);
    },
  );

  test('reserves the workspace zoom keys, including character aliases', () {
    expect(
      FixedShortcut.conflict(
        const KeyCombo(LogicalKeyboardKey.numpadAdd, control: true),
      ),
      FixedShortcut.zoomIn,
    );
    expect(
      FixedShortcut.conflict(
        const KeyCombo(LogicalKeyboardKey.equal, control: true, shift: true),
      ),
      FixedShortcut.zoomIn,
    );
    expect(
      FixedShortcut.conflict(
        const KeyCombo(LogicalKeyboardKey.digit0, control: true),
      ),
      FixedShortcut.resetZoom,
    );
  });
}
