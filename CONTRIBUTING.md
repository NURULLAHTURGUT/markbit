# Contributing to Markbit

Bug reports, feature ideas, translations, documentation, and code are welcome. Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).

- Use the issue forms to report bugs or suggest features. Include the Markbit version, operating system, and reproduction steps for a bug. [Open an issue](https://github.com/NURULLAHTURGUT/markbit/issues/new/choose)
- For larger changes, discuss the approach in an issue before opening a pull request.
- Report security problems through GitHub's private reporting form. [Security policy](SECURITY.md)

## Development setup

Install Flutter 3.50.2 with its bundled Dart 3.14 SDK. Use Visual Studio with the Desktop development with C++ workload on Windows, Xcode on macOS, or the Linux dependencies listed in the build instructions. [Build from source](README.md#build-from-source)

Fork the repository, clone your fork, and create a branch from `main`. From the checkout, run the app on your desktop platform.

```sh
flutter pub get
flutter run -d windows  # Use macos or linux on those platforms.
```

## Format and test

```sh
dart format lib test
flutter analyze
flutter test
```

Follow the lints in `analysis_options.yaml` and the existing code style. Use the shared theme tokens in `lib/core/theme/`. Imports of `package:flutter/material.dart` deliberately carry `// ignore: deprecated_member_use` until dependencies migrate to `material_ui`. Keep the suppression limited to the affected imports and localization delegates.

## Translations

English source strings are the keys. Use `context.tr('English text')` in widgets and `trs()` outside widgets. For each new key, update the relevant map for each supported translation in `lib/core/l10n/`.

| Language | Translation files |
| --- | --- |
| Turkish | `tr_*.dart` |
| German | `de_*.dart` |
| Spanish | `es_*.dart` |
| French | `fr_strings.dart` |
| Portuguese (Brazil) | `pt_strings.dart` |
| Italian | `it_strings.dart` |
| Russian | `ru_strings.dart` |
| Simplified Chinese | `zh_strings.dart` |
| Japanese | `ja_strings.dart` |
| Korean | `ko_strings.dart` |

The single-file languages also hold the connector (MCP) strings that `mcp_strings.dart` keeps for Turkish, German, and Spanish. `test/l10n_languages_test.dart` fails when one of them misses a key or changes a placeholder.

Keep placeholders such as `{n}` and `{name}` intact. To add a language, register its locale, display name, and translation maps in `lib/core/l10n/app_strings.dart`. Also add its welcome note in `lib/data/seed.dart`, its weekday and month names in `lib/domain/template_variables.dart`, and, when Inno Setup ships an official translation, its entry and language code in `installer/markbit.iss`.

## Pull requests

- Keep the change focused and describe what changed and why. Link any related issue.
- List the checks you ran and the platforms you tested. Add or update tests for behavior changes and include screenshots for UI changes.
- Confirm the code is formatted, analysis and tests pass, and new user-facing strings have translations. [Pull request template](.github/PULL_REQUEST_TEMPLATE.md)

## License

By contributing, you agree to license your contributions under the [Apache License 2.0](LICENSE).
