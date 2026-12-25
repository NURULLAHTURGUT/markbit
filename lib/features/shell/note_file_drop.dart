import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;

import '../../application/persistence_coordinator.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_notification.dart';
import '../../core/widgets/kit/file_drop.dart';
import '../../data/importers.dart';
import '../../data/note_import_service.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/import_dialog.dart';

/// Opens files dropped anywhere on [child] as notes.
///
/// The text of an open note and a canvas take some files themselves, see
/// [FileDropZone]; Markdown files open as notes there too.
class NoteFileDrop extends StatefulWidget {
  const NoteFileDrop({super.key, required this.child, this.onOpened});

  final Widget child;

  /// Called after a dropped file was opened as a note.
  final VoidCallback? onOpened;

  /// Whether a Markdown file dropped on [context] opens as a note.
  static bool covers(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DropScope>() != null;

  static bool isMarkdown(String path) =>
      const {'.md', '.markdown'}.contains(p.extension(path).toLowerCase());

  @override
  State<NoteFileDrop> createState() => _NoteFileDropState();
}

class _NoteFileDropState extends State<NoteFileDrop> {
  bool _over = false;

  /// The zone under the files, and its area in this widget's coordinates.
  (FileDropZone, Rect)? _zone;

  /// The zone that takes files dropped at [position].
  RenderMetaData? _zoneAt(Offset position) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      if (entry.target case final RenderMetaData box
          when box.metaData is FileDropZone) {
        return box;
      }
    }
    return null;
  }

  void _hover(Offset? position) {
    final over = position != null;
    final box = over ? _zoneAt(position) : null;
    final zone = box == null
        ? null
        : (
            box.metaData as FileDropZone,
            MatrixUtils.transformRect(
              box.getTransformTo(context.findRenderObject()),
              Offset.zero & box.size,
            ),
          );
    if (over != _over || zone != _zone) {
      setState(() {
        _over = over;
        _zone = zone;
      });
    }
  }

  Future<void> _drop(List<String> paths, Offset position) async {
    var files = paths;
    if (_zoneAt(position)?.metaData case final FileDropZone zone) {
      files = [];
      final taken = <String>[];
      for (final path in paths) {
        // A folder can only be imported.
        final opens =
            NoteFileDrop.isMarkdown(path) ||
            FileSystemEntity.isDirectorySync(path) ||
            !zone.takes(path);
        (opens ? files : taken).add(path);
      }
      // First, because opening a note closes the editor that takes them.
      if (taken.isNotEmpty) await zone.onFiles(taken, position);
    }
    if (!mounted || files.isEmpty) return;
    if (await openDroppedFiles(context, files)) widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) => _DropScope(
    child: AppDropTarget(
      onHover: _hover,
      onFiles: _drop,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_over)
            if (_zone case (final zone, final area)?)
              Positioned.fromRect(
                rect: area,
                child: IgnorePointer(child: _DropHint(zone: zone)),
              )
            else
              const Positioned.fill(child: IgnorePointer(child: _DropHint())),
        ],
      ),
    ),
  );
}

class _DropScope extends InheritedWidget {
  const _DropScope({required super.child});

  @override
  bool updateShouldNotify(_DropScope oldWidget) => false;
}

/// A part of a page that takes some of the dropped files itself.
class FileDropZone extends StatelessWidget {
  const FileDropZone({
    super.key,
    required this.title,
    required this.hint,
    this.takes = _takesAll,
    required this.onFiles,
    this.outlined = false,
    this.enabled = true,
    required this.child,
  });

  /// What the hint over the zone says.
  final String title, hint;

  /// Whether a file belongs here; the others open as notes, and so do
  /// Markdown files.
  final bool Function(String path) takes;

  /// Takes the files dropped at a position in the window; completes when
  /// they are part of the page.
  final Future<void> Function(List<String> paths, Offset position) onFiles;

  /// Marks the edge while files are over it.
  final bool outlined;
  final bool enabled;
  final Widget child;

  static bool _takesAll(String path) => true;

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: enabled ? this : null,
    behavior: HitTestBehavior.translucent,
    child: child,
  );
}

class _DropHint extends StatelessWidget {
  const _DropHint({this.zone});
  final FileDropZone? zone;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final zone = this.zone;
    return Container(
      key: const ValueKey('file-drop-hint'),
      padding: const EdgeInsets.all(Sp.xl),
      alignment: zone == null ? Alignment.center : Alignment.bottomCenter,
      decoration: BoxDecoration(
        color: zone == null ? palette.editorBg.withValues(alpha: .7) : null,
        border: zone?.outlined ?? true
            ? Border.all(color: palette.accent, width: 2)
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.xlg,
            vertical: Sp.lg,
          ),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(color: palette.border),
            boxShadow: palette.shadowDropdown,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Sp.md,
            children: [
              Icon(LucideIcons.fileDown, size: 20, color: palette.accentText),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      context.tr(zone?.title ?? 'Drop to open as a note'),
                      style: TextStyle(
                        color: palette.text,
                        fontSize: Fs.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      context.tr(
                        zone?.hint ??
                            'Markdown, text and code files open right away. Folders show a preview first.',
                      ),
                      style: TextStyle(
                        color: palette.textMuted,
                        fontSize: Fs.small,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// More files than this go through the import preview.
const _maxDirect = 10;

/// Imports [paths] and opens the first one; a file that is in the library
/// already just opens. Folders and exports of other apps show the import
/// preview. True when a note was opened.
Future<bool> openDroppedFiles(BuildContext context, List<String> paths) async {
  final container = ProviderScope.containerOf(context);
  ImportSource? export;
  if (paths.length == 1) {
    export = switch (p.extension(paths.single).toLowerCase()) {
      '.zip' => ImportSource.notion,
      '.enex' => ImportSource.evernote,
      '.jex' => ImportSource.joplin,
      _ => null,
    };
  }
  if (export != null ||
      paths.length > _maxDirect ||
      paths.any(FileSystemEntity.isDirectorySync)) {
    await showImportDialog(context, source: export, dropped: paths);
    return false;
  }

  container.read(persistenceProvider).flushEditors();
  final plan = await NoteImportService.prepare(
    paths,
    container.read(libraryProvider),
  );
  if (!context.mounted) return false;
  final library = container.read(libraryProvider);
  // Also covers the same text twice in one drop.
  final known = {
    for (final n in library.notes.values)
      if (!n.trashed && !n.isLocked) NoteImportService.fingerprint(n): n.id,
  };
  final fresh = <ImportCandidate>[];
  final ids = <String>[];
  for (final file in plan.files) {
    ids.add(
      known.putIfAbsent(NoteImportService.fingerprint(file.note), () {
        fresh.add(file);
        return file.note.id;
      }),
    );
  }
  if (plan.unreadable.isNotEmpty) {
    AppNotifications.show(
      context,
      context.tr(
        'Could not read {files}. Text files must be UTF-8 and at most 32 MB.',
        {'files': plan.unreadable.map(p.basename).join(', ')},
      ),
      kind: NoticeKind.warning,
    );
  }
  final unsupported = [
    for (final path in plan.skipped)
      if (!plan.unreadable.contains(path)) p.basename(path),
  ];
  if (ids.isEmpty) {
    if (unsupported.isNotEmpty) {
      AppNotifications.show(
        context,
        context.tr(
          'Only Markdown, text and code files can be opened as notes.',
        ),
        kind: NoticeKind.warning,
      );
    }
    return false;
  }

  final nav = container.read(navFilterProvider);
  if (fresh.isNotEmpty) {
    NoteImportService.apply(
      container.read(libraryProvider.notifier),
      library,
      fresh,
      notebookId: nav.kind == NavKind.notebook ? nav.id : library.inbox.id,
    );
  }
  // The note should be in the list that shows next to it.
  container.read(searchTextProvider.notifier).set('');
  if (!container.read(visibleNotesProvider).any((n) => n.id == ids.first)) {
    container.read(navFilterProvider.notifier).select(const NavFilter.all());
  }
  container.read(openNoteProvider.notifier).open(ids.first);

  final images = {for (final file in fresh) ...file.warnings};
  if (images.isNotEmpty) {
    AppNotifications.show(
      context,
      '${context.tr('Images could not be imported')}: ${images.join(', ')}',
      kind: NoticeKind.warning,
    );
  }
  if (unsupported.isNotEmpty) {
    AppNotifications.show(
      context,
      '${context.tr('Skipped files')}: ${unsupported.join(', ')}',
      kind: NoticeKind.warning,
    );
  }
  if (fresh.length > 1) {
    showToast(context, context.tr('Imported {n} notes', {'n': fresh.length}));
  } else if (fresh.isEmpty) {
    showToast(context, context.tr('Already imported'));
  }
  return true;
}
