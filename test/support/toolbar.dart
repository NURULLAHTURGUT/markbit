// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/widgets/kit/cascade_menu.dart';

/// Taps a format toolbar action by its label: an icon on the toolbar, or a
/// row in its "Insert" or "More formatting" menu.
Future<void> tapToolbarAction(WidgetTester tester, String label) async {
  final direct = find.byTooltip(label);
  if (direct.evaluate().isNotEmpty) {
    await tester.tap(direct.first);
    return;
  }
  final row = find.descendant(
    of: find.byType(CascadeMenu),
    matching: find.text(label),
  );
  for (final menu in ['toolbar-insert', 'toolbar-more']) {
    await tester.tap(find.byKey(ValueKey(menu)).first);
    await tester.pumpAndSettle();
    if (row.evaluate().isNotEmpty) break;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  // Let the menu close so the action runs before the test continues.
  await tester.pumpAndSettle();
}
