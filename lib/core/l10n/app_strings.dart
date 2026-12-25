import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'de_ai.dart';
import 'de_canvas.dart';
import 'de_features.dart';
import 'de_integrations.dart';
import 'de_strings.dart';
import 'es_ai.dart';
import 'es_canvas.dart';
import 'es_features.dart';
import 'es_integrations.dart';
import 'es_strings.dart';
import 'fr_strings.dart';
import 'it_strings.dart';
import 'ja_strings.dart';
import 'ko_strings.dart';
import 'pages_strings.dart';
import 'pt_strings.dart';
import 'ru_strings.dart';
import 'tr_ai.dart';
import 'tr_canvas.dart';
import 'tr_editor.dart';
import 'tr_features.dart';
import 'tr_integrations.dart';
import 'tr_misc.dart';
import 'tr_settings.dart';
import 'zh_strings.dart';

/// Lightweight localisation: English source strings are the keys, other
/// languages provide a translation table. A missing key falls back to the
/// English text, so a forgotten translation is never a crash.
///
/// In widgets use `context.tr('Cancel')`; interpolate with named
/// placeholders: `context.tr('Exported {n} notes', {'n': count})`.
/// Outside widgets use [trs].
class AppStrings {
  AppStrings(this.locale);

  final Locale locale;

  /// Set by the delegate whenever the locale changes; used by code that has
  /// no `BuildContext` (notifiers, services).
  static AppStrings current = AppStrings(const Locale('en'));

  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('tr'),
    Locale('de'),
    Locale('es'),
    Locale('fr'),
    Locale('pt'),
    Locale('it'),
    Locale('ru'),
    Locale('zh'),
    Locale('ja'),
    Locale('ko'),
  ];

  /// Languages offered in Settings, by code, with their own names.
  static const Map<String, String> languageNames = {
    'en': 'English',
    'tr': 'Türkçe',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
    'pt': 'Português (Brasil)',
    'it': 'Italiano',
    'ru': 'Русский',
    'zh': '简体中文',
    'ja': '日本語',
    'ko': '한국어',
  };

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  static final Map<String, String> _turkish = {
    ...trEditor,
    ...trSettings,
    ...trMisc,
    ...trIntegrations,
    ...trAi,
    ...trCanvas,
    ...trFeatures,
    ...?pagesStrings['tr'],
  };

  static final Map<String, Map<String, String>> _tables = {
    'tr': _turkish,
    'de': {
      ...deStrings,
      ...deIntegrations,
      ...deAi,
      ...deCanvas,
      ...deFeatures,
      ...?pagesStrings['de'],
    },
    'es': {
      ...esStrings,
      ...esIntegrations,
      ...esAi,
      ...esCanvas,
      ...esFeatures,
      ...?pagesStrings['es'],
    },
    'fr': {...frStrings, ...?pagesStrings['fr']},
    'pt': {...ptStrings, ...?pagesStrings['pt']},
    'it': {...itStrings, ...?pagesStrings['it']},
    'ru': {...ruStrings, ...?pagesStrings['ru']},
    'zh': {...zhStrings, ...?pagesStrings['zh']},
    'ja': {...jaStrings, ...?pagesStrings['ja']},
    'ko': {...koStrings, ...?pagesStrings['ko']},
  };

  bool get isTurkish => locale.languageCode == 'tr';

  /// Check coverage without counting the English fallback as a translation.
  @visibleForTesting
  Iterable<String> get translationKeys =>
      _tables[locale.languageCode]?.keys ?? const [];

  String tr(String en, [Map<String, Object>? args]) {
    var s = _tables[locale.languageCode]?[en] ?? en;
    if (args != null) {
      args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    }
    return s;
  }
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => AppStrings.supportedLocales.any(
    (l) => l.languageCode == locale.languageCode,
  );

  @override
  Future<AppStrings> load(Locale locale) {
    final strings = AppStrings(locale);
    AppStrings.current = strings;
    return SynchronousFuture(strings);
  }

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

extension TrContext on BuildContext {
  /// Translates [en] for the current locale. Depends on the locale, so the
  /// widget rebuilds when the language changes.
  String tr(String en, [Map<String, Object>? args]) =>
      (Localizations.of<AppStrings>(this, AppStrings) ?? AppStrings.current).tr(
        en,
        args,
      );
}

/// Translation without a `BuildContext` (services, notifiers).
String trs(String en, [Map<String, Object>? args]) =>
    AppStrings.current.tr(en, args);
