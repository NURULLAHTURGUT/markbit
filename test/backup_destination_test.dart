import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/auto_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a new backup destination gets a verified copy immediately', () async {
    final dir = await Directory.systemTemp.createTemp('markbit-backup-test');
    addTearDown(() => dir.delete(recursive: true));
    SharedPreferences.setMockInitialValues({
      'auto_backup_last': DateTime.now().toIso8601String(),
      'auto_backup_folder': 'previous',
    });
    final prefs = await SharedPreferences.getInstance();
    const raw = '{"format":"markbit-backup","version":1,"notes":[]}';
    final backup = AutoBackup(prefs, () async => raw);
    addTearDown(backup.dispose);
    await backup.configure(enabled: true, folder: dir.path);
    expect(backup.last, isNotNull);
    expect(backup.error, isNull);
    final file = (await dir.list().single) as File;
    expect(await file.readAsString(), raw);
    await backup.configure(enabled: true, folder: file.path);
    expect(backup.error, isNotNull);
    expect(backup.last, isNull);
  });
}
