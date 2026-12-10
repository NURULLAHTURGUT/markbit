import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/data/models/app_settings.dart';

void main() {
  test('removed Glass themes fall back to the plain light, dark or system', () {
    String themeOf(String id) => AppSettings.fromJson({'themeId': id}).themeId;
    expect(themeOf('zen-glass'), 'light');
    expect(themeOf('glass'), 'light');
    expect(themeOf('glass-dark'), 'dark');
    expect(themeOf('glass-system'), 'system');
    expect(themeOf('nord'), 'nord');
  });

  test('no Glass palette is offered any more', () {
    expect(Palettes.all.map((p) => p.id), isNot(contains('zen-glass')));
    expect(Palettes.all.map((p) => p.id), isNot(contains('glass-dark')));
  });
}
