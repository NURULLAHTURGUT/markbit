// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;

import '../../application/heading_bookmarks.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../core/util/external_links.dart';
import 'dialogs.dart' show showToast;
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/safe_markdown_image.dart';
import '../../core/widgets/cover_image.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../canvas/canvas_painters.dart';
import '../editor/preview/markdown_render.dart';
import '../../core/widgets/kit/text_menu.dart';

/// Read the current version without opening a tab or disturbing the selection.
/// A dialog can outlive the original note, so watch the library directly.
Future<void> showNotePreview(
  BuildContext context,
  String sourceId, {
  String heading = '',
  required VoidCallback onOpen,
  VoidCallback? onOpenBeside,
  VoidCallback? onFollow,
}) async {
  final scope = ProviderScope.containerOf(context);
  scope.read(persistenceProvider).flushEditors();
  final history = [sourceId];
  bool wholeNote = false;
  final beside = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, update) => Consumer(
        builder: (context, ref, _) {
          final id = history.last;
          final headingKey = history.length == 1 ? heading : '';
          final back = history.length > 1
              ? () => update(() {
                  history.removeLast();
                })
              : null;
          final lib = ref.watch(libraryProvider);
          final note = lib.notes[id];
          final current = ref.watch(openNoteIdProvider);
          final canSplit =
              !PlatformInfo.isMobile &&
              current != null &&
              current != id &&
              MediaQuery.sizeOf(context).width >= Breakpoints.compact;
          if (note == null || note.trashed) {
            return AppDialog(title: context.tr('Note not found'), onBack: back);
          }
          final section = headingKey.isEmpty
              ? null
              : noteHeadings(note)[headingKey];
          final p = context.palette;
          // A card can point at a heading with no visible paragraph of its own.
          String visible(String source) => source
              .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
              .replaceAll(RegExp(r'[\u200b\ufeff]'), '')
              .trim();
          final excerpt = section == null ? '' : sectionBody(section);
          final scoped =
              !wholeNote && section != null && visible(excerpt).isNotEmpty;
          final body = scoped ? excerpt : note.body;
          Widget content() {
            if (note.isLocked) {
              return DialogEmptyState(
                icon: LucideIcons.lock,
                message: context.tr('Locked note'),
              );
            }
            if (!wholeNote && headingKey.isNotEmpty && section == null) {
              return DialogEmptyState(
                icon: LucideIcons.heading,
                message: context.tr('Heading not found'),
              );
            }
            if (note.canvas case final canvas?) return CanvasThumbnail(canvas);
            if (note.kind == NoteKind.canvas) {
              return DialogEmptyState(
                icon: LucideIcons.fileWarning,
                message: context.tr('This canvas version cannot be opened.'),
              );
            }
            final empty = note.kind == NoteKind.code
                ? body.trim().isEmpty
                : visible(body).isEmpty;
            return SingleChildScrollView(
              key: PageStorageKey('peek-$id-$headingKey-$scoped'),
              padding: const EdgeInsets.all(Sp.xl),
              child: SelectionArea(
                contextMenuBuilder: selectionMenu,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!scoped && note.coverImage != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(Rad.lg),
                        child: CoverImage(
                          data: note.coverImage!,
                          height: 124,
                          width: double.infinity,
                        ),
                      ),
                      const SizedBox(height: Sp.lg),
                    ],
                    if (empty) ...[
                      Text(
                        note.displayTitle,
                        style: TextStyle(
                          fontSize: Fs.headline,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: Sp.md),
                      Text(
                        context.tr('This note is empty.'),
                        style: TextStyle(color: p.textMuted),
                      ),
                    ] else if (note.kind == NoteKind.code)
                      Text(
                        body,
                        style: const TextStyle(fontFamily: 'monospace'),
                      )
                    else
                      MarkdownBody(
                        data: linkifyWikiLinks(
                          body,
                          lib.findNoteIdByTitle,
                        ).replaceAll(RegExp(r'<!-- task:.*? -->'), ''),
                        styleSheet: markdownStyleSheet(context),
                        onTapLink: (text, href, title) {
                          if (href == null) return;
                          final uri = Uri.tryParse(href);
                          if (uri?.scheme == 'markbit') {
                            final target =
                                uri!.host == 'note' &&
                                    uri.pathSegments.isNotEmpty
                                ? lib.notes[uri.pathSegments.first]
                                : null;
                            if (target == null || target.trashed) {
                              showToast(context, context.tr('Note not found'));
                            } else if (target.id != id) {
                              update(() => history.add(target.id));
                            }
                            return;
                          }
                          openExternalLink(href);
                        },
                        extensionSet: md.ExtensionSet.gitHubFlavored,
                        imageBuilder: (uri, title, alt) {
                          final data = uri.scheme == 'attachment'
                              ? note.images[uri.path]
                              : null;
                          return safeMarkdownImage(
                            data == null ? uri : Uri.tryParse(data) ?? uri,
                            title,
                            alt,
                          );
                        },
                      ),
                  ],
                ),
              ),
            );
          }

          return AppDialog(
            icon: LucideIcons.eye,
            onBack: back,
            title: scoped ? section.heading.text : note.displayTitle,
            subtitle: scoped ? note.displayTitle : context.tr('Preview'),
            headerActions: [
              if (!note.isLocked &&
                  headingKey.isNotEmpty &&
                  (section == null || visible(excerpt).isNotEmpty))
                AppIconButton(
                  key: const ValueKey('preview-whole-note'),
                  tooltip: context.tr(
                    wholeNote ? 'Show section' : 'Whole note',
                  ),
                  icon: wholeNote ? LucideIcons.heading : LucideIcons.fileText,
                  onPressed: () => update(() => wholeNote = !wholeNote),
                ),
            ],
            width: 720,
            height: 590,
            scrollable: false,
            bodyPadding: EdgeInsets.zero,
            content: ColoredBox(color: p.editorBg, child: content()),
            footerLeading: canSplit
                ? AppIconButton(
                    icon: LucideIcons.columns2,
                    tooltip: context.tr('Open side by side'),
                    onPressed: () => Navigator.pop(ctx, true),
                  )
                : null,
            actions: [
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, false),
                icon: const Icon(LucideIcons.arrowUpRight, size: 16),
                label: Text(context.tr('Open note')),
              ),
            ],
          );
        },
      ),
    ),
  );
  final id = history.last;
  if (!context.mounted ||
      beside == null ||
      scope.read(libraryProvider).notes[id]?.trashed != false) {
    return;
  }
  if (history.length > 1) {
    final tabs = scope.read(openNoteProvider.notifier);
    if (beside) {
      tabs.openSideBySide(id);
    } else {
      tabs.open(id);
    }
    onFollow?.call();
  } else if (beside) {
    if (onOpenBeside != null) {
      onOpenBeside();
    } else {
      scope.read(openNoteProvider.notifier).openSideBySide(id);
    }
  } else {
    onOpen();
  }
}
