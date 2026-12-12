// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/features/settings/connections/mcp_strings.dart';

void main() {
  final languages = {
    for (final locale in AppStrings.supportedLocales)
      if (locale.languageCode != 'en') locale.languageCode: AppStrings(locale),
  };
  // These languages keep connector-specific strings in mcp_strings.dart.
  const separateConnectors = {'tr', 'de', 'es'};
  final connectors = mcpStringKeys.toSet();
  final commonKeys = <String>{
    for (final entry in languages.entries)
      for (final key in entry.value.translationKeys)
        if (separateConnectors.contains(entry.key) || !connectors.contains(key))
          key,
  };
  final placeholder = RegExp(r'\{\{?[a-zA-Z]+\}?\}');
  Set<String> holes(String s) =>
      placeholder.allMatches(s).map((m) => m[0]!).toSet();

  test('every offered language is a supported locale', () {
    expect(
      AppStrings.supportedLocales.map((l) => l.languageCode).toSet(),
      AppStrings.languageNames.keys.toSet(),
    );
  });

  for (final MapEntry(key: code, value: strings) in languages.entries) {
    test('$code covers every string and keeps its placeholders', () {
      final keys = strings.translationKeys.toSet();
      expect(keys, containsAll(commonKeys));
      if (!separateConnectors.contains(code)) {
        expect(keys, containsAll(connectors));
      }
      expect(keys, contains('Ctrl + Scroll'));
      for (final en in keys) {
        final text = strings.tr(en);
        expect(text.trim(), isNotEmpty, reason: en);
        expect(holes(text), holes(en), reason: '$code: $en');
        expect(
          '\n'.allMatches(text).length,
          '\n'.allMatches(en).length,
          reason: '$code: $en',
        );
      }
    });
  }

  testWidgets('connector words keep their own meaning', (tester) async {
    final seen = <String>[];
    for (final code in ['ru', 'zh', 'ko', 'pt']) {
      await tester.pumpWidget(
        Localizations(
          locale: Locale(code),
          delegates: const [
            AppStrings.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          child: Builder(
            builder: (context) {
              seen.add(mcpText(context, 'Connectors'));
              seen.add(mcpText(context, 'Completed'));
              seen.add(context.tr('Completed'));
              return const SizedBox();
            },
          ),
        ),
      );
    }
    expect(seen, [
      'Коннекторы', 'Завершено', 'Завершена', //
      '连接器', '已完成', '已完成', //
      '커넥터', '완료됨', '완료됨', //
      'Conectores', 'Concluído', 'Concluída',
    ]);
  });

  test('lookups use the new tables', () {
    expect(AppStrings(const Locale('fr')).tr('Settings'), 'Paramètres');
    expect(AppStrings(const Locale('ja')).tr('Settings'), '設定');
    expect(AppStrings(const Locale('ko')).tr('{n} min ago', {'n': 5}), '5분 전');
  });
}
