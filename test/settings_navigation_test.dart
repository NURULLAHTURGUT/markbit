// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/features/settings/settings_section.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/features/settings/settings_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _search = find.byKey(const ValueKey('settings-search'));

Finder _title(String text) => find.descendant(
  of: find.byType(SettingsPageHeader),
  matching: find.text(text),
);

Future<void> _pumpSettings(
  WidgetTester tester, {
  required double width,
  Locale locale = const Locale('en'),
  AppPalette palette = Palettes.dark,
  int initialTab = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 700);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: locale,
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const [
          AppStrings.delegate,
          // ignore: deprecated_member_use
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: AppTheme.build(palette),
        home: Scaffold(body: SettingsView(initialTab: initialTab)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final palette in [Palettes.light, Palettes.dark]) {
    testWidgets('settings uses neutral sidebar selection in ${palette.id}', (
      tester,
    ) async {
      await _pumpSettings(tester, width: 1000, palette: palette);
      final editor = find.text('Editor');
      final row = find
          .ancestor(of: editor, matching: find.byType(AnimatedContainer))
          .first;
      final icon = find.descendant(of: row, matching: find.byType(Icon));
      Color? background() =>
          (tester.widget<AnimatedContainer>(row).decoration as BoxDecoration)
              .color;
      expect(background(), Colors.transparent);
      expect(tester.widget<Icon>(icon).color, palette.iconSecondary);
      await tester.tap(editor);
      await tester.pumpAndSettle();
      expect(background(), palette.elevated);
      expect(tester.widget<Icon>(icon).color, palette.iconPrimary);
    });
  }

  testWidgets('slash focuses search and Enter selects a translated setting', (
    tester,
  ) async {
    await _pumpSettings(tester, width: 1000, locale: const Locale('tr'));

    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_search).focusNode!.hasFocus, isTrue);

    await tester.enterText(_search, 'YAZI BOYUTU');
    await tester.pumpAndSettle();
    expect(find.text('Görünüm'), findsOneWidget, reason: 'the page title');
    expect(_title('Görünüm'), findsOneWidget);
    expect(find.text('Editör'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_title('Editör'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets(
    'narrow settings can search from the navigation list and go back',
    (tester) async {
      await _pumpSettings(tester, width: 480, initialTab: 1);
      expect(_search, findsNothing);
      expect(find.byType(Slider), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_search, findsOneWidget);

      await tester.enterText(_search, 'More themes');
      await tester.pumpAndSettle();
      expect(find.text('Editor'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(_search, findsNothing);
      expect(find.text('Color scheme'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_search).focusNode!.hasFocus, isTrue);
    },
  );
}
