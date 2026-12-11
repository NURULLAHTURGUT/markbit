// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/core/l10n/fr_strings.dart';
import 'package:markbit/core/l10n/it_strings.dart';
import 'package:markbit/core/l10n/ja_strings.dart';
import 'package:markbit/core/l10n/ko_strings.dart';
import 'package:markbit/core/l10n/pt_strings.dart';
import 'package:markbit/core/l10n/ru_strings.dart';
import 'package:markbit/core/l10n/tr_ai.dart';
import 'package:markbit/core/l10n/tr_canvas.dart';
import 'package:markbit/core/l10n/tr_editor.dart';
import 'package:markbit/core/l10n/tr_features.dart';
import 'package:markbit/core/l10n/tr_integrations.dart';
import 'package:markbit/core/l10n/tr_misc.dart';
import 'package:markbit/core/l10n/tr_settings.dart';
import 'package:markbit/core/l10n/zh_strings.dart';
import 'package:markbit/features/settings/connections/mcp_strings.dart';

void main() {
  const added = {
    'fr': frStrings,
    'pt': ptStrings,
    'it': itStrings,
    'ru': ruStrings,
    'zh': zhStrings,
    'ja': jaStrings,
    'ko': koStrings,
  };
  final turkish = {
    ...trEditor,
    ...trSettings,
    ...trMisc,
    ...trIntegrations,
    ...trAi,
    ...trCanvas,
    ...trFeatures,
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

  for (final MapEntry(key: code, value: table) in added.entries) {
    test('$code covers every string and keeps its placeholders', () {
      expect(table.keys.toSet(), containsAll(turkish.keys));
      expect(table.keys.toSet(), containsAll(mcpStringKeys));
      for (final MapEntry(key: en, value: text) in table.entries) {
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
