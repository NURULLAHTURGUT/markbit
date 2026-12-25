import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../application/auto_backup.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/button.dart';
import '../../../core/widgets/kit/modal.dart';
import 'connection_detail_dialog.dart';
import '../../../core/util/file_dialogs.dart';
import '../../../core/util/time_ago.dart';
import '../../../core/theme/tokens.dart';

const backupDestinationBrands = [
  Brand.folder,
  Brand.dropbox,
  Brand.oneDrive,
  Brand.googleDrive,
  Brand.icloudDrive,
];
const _backupDestination = 'auto_backup_connection_destination';

bool backupDestinationIsSelected(
  SharedPreferences prefs,
  AutoBackup backup,
  Brand brand,
) {
  return backup.last != null &&
      backup.error == null &&
      backupDestinationConfigured(prefs, backup, brand);
}

bool backupDestinationConfigured(
  SharedPreferences prefs,
  AutoBackup backup,
  Brand brand,
) {
  if (!backup.enabled || backup.folder == null) return false;
  try {
    final entry =
        jsonDecode(prefs.getString(_backupDestination) ?? '{}') as Map;
    if (entry['path'] == backup.folder) return entry['brand'] == brand.name;
  } on Exception {
    // Existing destinations may have been selected from Data settings.
  }
  return brand == Brand.folder;
}

Future<void> showBackupDestination(
  BuildContext context,
  AutoBackup backup,
  SharedPreferences prefs,
  Brand brand,
) => showAppDialog<void>(
  context: context,
  builder: (_) => ListenableBuilder(
    listenable: backup,
    builder: (_, _) => ConnectionDetailDialog(
      brand: brand,
      methods: [
        ConnectionMethod(
          'Backup folder',
          'Automatic Markbit backups',
          LucideIcons.folderOpen,
          (_) => _BackupFolder(backup, prefs, brand),
          connected: backupDestinationIsSelected(prefs, backup, brand),
        ),
      ],
    ),
  ),
);

class _BackupFolder extends StatefulWidget {
  const _BackupFolder(this.backup, this.prefs, this.brand);
  final AutoBackup backup;
  final SharedPreferences prefs;
  final Brand brand;

  @override
  State<_BackupFolder> createState() => _BackupFolderState();
}

class _BackupFolderState extends State<_BackupFolder> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    final backup = widget.backup;
    final prefs = widget.prefs;
    final brand = widget.brand;
    try {
      final path = await pickFolder(
        dialogTitle: context.tr('Backup folder'),
        initialDirectory: backup.folder,
      );
      if (path == null || !mounted) return;
      final previous = prefs.getString(_backupDestination);
      if (!await prefs.setString(
        _backupDestination,
        jsonEncode({'brand': brand.name, 'path': path}),
      )) {
        throw StateError('Could not save backup destination');
      }
      try {
        await backup.configure(enabled: true, folder: path);
      } catch (_) {
        if (previous == null) {
          await prefs.remove(_backupDestination);
        } else {
          await prefs.setString(_backupDestination, previous);
        }
        rethrow;
      }
      if (backup.error != null || backup.last == null) {
        throw StateError('Backup failed');
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final backup = widget.backup;
    final configured = backupDestinationConfigured(
      widget.prefs,
      backup,
      widget.brand,
    );
    return ConnectionMethodPane(
      brand: widget.brand,
      mockIcon: LucideIcons.archive,
      description: widget.brand == Brand.folder
          ? 'Save automatic backups to a folder on this computer.'
          : 'Select a folder managed by the desktop sync app. The desktop app uploads Markbit’s backup files.',
      capabilities: const [
        'Keep daily copies of your Markbit workspace.',
        'Use one destination for automatic backups.',
      ],
      form: [
        if (backup.folder case final folder?)
          Text(context.tr('Current backup folder: {path}', {'path': folder})),
        if (configured && backup.last != null)
          Text(
            context.tr('Last backup: {time}', {'time': timeAgo(backup.last!)}),
            style: TextStyle(
              color: context.palette.textMuted,
              fontSize: Fs.small,
            ),
          ),
        if (configured && backup.error != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton.secondary(
              label: context.tr('Retry'),
              onPressed: backup.busy
                  ? null
                  : () async {
                      await backup.check(force: true);
                      if (mounted) {
                        setState(() => _failed = backup.error != null);
                      }
                    },
            ),
          ),
        if (_failed || configured && backup.error != null)
          Text(
            context.tr('Could not set the backup folder.'),
            style: TextStyle(color: context.palette.dangerText),
          ),
      ],
      action: AppButton.primary(
        label: context.tr('Choose backup folder'),
        onPressed: _busy || backup.busy ? null : _choose,
        leadingIcon: LucideIcons.folderOpen,
        busy: _busy,
      ),
    );
  }
}
