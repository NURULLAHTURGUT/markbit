import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/l10n/app_strings.dart';
import 'repository/settings_store.dart';

/// Name of the file the Windows installer writes next to the executable,
/// holding the language chosen in setup (`en`, `tr`, `de`, `es`, `fr`, `pt`,
/// `it`, `ru`, `ja` or `ko`). Setup writes none on a Chinese system, where
/// its English screens are only a fallback, so the app follows the system.
const installerLanguageFile = 'setup-language';

/// The look a fresh install starts with: the dark theme with the blue
/// accent and drifting clouds behind the workspace. Only called on the very
/// first launch (nothing saved before it, see `main`), so existing settings
/// are never touched; the installer's language is kept.
Future<void> applyFirstRunLook(SettingsStore store) async {
  await store.save(
    // The clouds play on the empty workspace only; behind notes stays off,
    // so an open note costs no animation frames.
    store.load().copyWith(
      themeId: 'dark',
      accent: 'blue',
      backdrop: 'clouds',
      backdropBehindNotes: false,
    ),
  );
}

/// On the very first launch, starts the app in the language picked in the
/// installer. Does nothing once settings have been saved, so the user's own
/// choice always wins. [appDir] defaults to the executable's folder.
Future<void> applyInstallerLanguage(
  SettingsStore store, {
  String? appDir,
}) async {
  if (store.hasSaved) return;
  final file = File(
    p.join(
      appDir ?? p.dirname(Platform.resolvedExecutable),
      installerLanguageFile,
    ),
  );
  try {
    if (!await file.exists()) return;
    final code = (await file.readAsString()).trim().toLowerCase();
    if (!AppStrings.languageNames.containsKey(code)) return;
    await store.save(store.load().copyWith(language: code));
  } on FileSystemException {
    // Unreadable marker: keep following the system language.
  }
}
