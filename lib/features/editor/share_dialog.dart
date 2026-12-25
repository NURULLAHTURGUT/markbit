import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../application/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../data/docx_export.dart';
import '../../data/export_service.dart';
import '../../data/html_export.dart';
import '../../data/models/note.dart';
import '../../data/note_images.dart';
import '../../data/pdf_export_service.dart';
import '../dialogs/dialogs.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/util/friendly_error.dart';
import '../../core/util/file_dialogs.dart';

/// Export one note as Markdown, HTML, Word or PDF, copy it, or e-mail it.
Future<void> showShareDialog(BuildContext context, Note note) =>
    showAppDialog<void>(
      context: context,
      builder: (_) => _ShareDialog(note: note),
    );

class _ShareDialog extends ConsumerWidget {
  const _ShareDialog({required this.note});
  final Note note;

  Future<void> _save(
    BuildContext context,
    String extension,
    Uint8List bytes,
  ) async {
    final name = '${ExportService.safeName(note.displayTitle)}.$extension';
    try {
      final path = await saveBytesAs(
        dialogTitle: context.tr('Export note'),
        fileName: name,
        bytes: bytes,
        extension: extension,
      );
      if (path == null) return;
      if (context.mounted) {
        Navigator.pop(context);
        showToast(context, context.tr('Exported to {path}', {'path': path}));
      }
    } catch (e) {
      if (context.mounted) {
        showToast(
          context,
          context.tr('Export failed: {error}', {
            'error': friendlyError(context, e),
          }),
        );
      }
    }
  }

  void _copy(BuildContext context, String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    Navigator.pop(context);
    showToast(context, context.tr(message));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final lib = ref.read(libraryProvider);
    final markdown = note.kind == NoteKind.canvas
        ? '# ${note.displayTitle}\n\n${note.readableBody}'
        : note.kind == NoteKind.code
        ? note.body
        : '${note.title.trim().isEmpty ? '' : '# ${note.title.trim()}\n\n'}${NoteImages.expand(note)}';
    String html() => HtmlExport.page(
      note,
      resolveNoteId: lib.findNoteIdByTitle,
      language: AppStrings.current.locale.languageCode,
    );
    final plain = note.readableBody
        .replaceAll(RegExp(r'\s*<!-- task:.*? -->'), '')
        .replaceAll(NoteImages.references, '');

    Widget option(
      IconData icon,
      String title,
      String subtitle,
      VoidCallback onTap,
    ) => DialogListItem(
      leading: Icon(icon),
      title: Text(context.tr(title)),
      subtitle: Text(context.tr(subtitle)),
      onTap: onTap,
    );

    return AppDialog(
      icon: LucideIcons.share,
      title: context.tr('Export and share'),
      subtitle: note.displayTitle,
      width: 520,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DialogLabel(context.tr('Save as file')),
          option(
            LucideIcons.fileText,
            note.kind == NoteKind.code ? 'Source file' : 'Markdown (.md)',
            'Plain text, opens anywhere',
            () {
              Navigator.pop(context);
              ExportService.exportNote(context, note);
            },
          ),
          if (note.kind != NoteKind.code) ...[
            option(
              LucideIcons.fileCode,
              'Web page (.html)',
              'One file with images, math and diagrams',
              () => _save(
                context,
                'html',
                Uint8List.fromList(utf8.encode(html())),
              ),
            ),
            option(
              LucideIcons.fileText,
              'Word document (.docx)',
              'Headings, lists, tables and images for Word or Google Docs',
              () => _save(context, 'docx', DocxExport.build(note)),
            ),
          ],
          option(LucideIcons.fileDown, 'PDF', 'For printing and sending', () {
            Navigator.pop(context);
            PdfExportService.export(context, note);
          }),
          const SizedBox(height: Sp.md),
          DialogLabel(context.tr('Copy or send')),
          option(
            LucideIcons.copy,
            'Copy as Markdown',
            'Paste into GitHub, Obsidian or another note app',
            () => _copy(context, markdown, 'Copied to clipboard'),
          ),
          if (note.kind != NoteKind.code)
            option(
              LucideIcons.code,
              'Copy as HTML',
              'Paste into a web page or an HTML e-mail',
              () => _copy(
                context,
                HtmlExport.bodyHtml(note, resolveNoteId: lib.findNoteIdByTitle),
                'Copied to clipboard',
              ),
            ),
          option(
            LucideIcons.mail,
            'Send by e-mail',
            'Opens your mail app with the note as text',
            () async {
              final body = plain.length > 1800
                  ? '${plain.substring(0, 1800)}\n…'
                  : plain;
              final uri = Uri(
                scheme: 'mailto',
                query: [
                  'subject=${Uri.encodeComponent(note.displayTitle)}',
                  'body=${Uri.encodeComponent(body)}',
                ].join('&'),
              );
              Navigator.pop(context);
              if (!await launchUrl(uri) && context.mounted) {
                showToast(context, context.tr('No e-mail app is set up.'));
              } else if (plain.length > 1800 && context.mounted) {
                showToast(
                  context,
                  context.tr(
                    'The e-mail holds the beginning of the note. Attach an exported file for the rest.',
                  ),
                );
              }
            },
          ),
          if (note.isLocked)
            Padding(
              padding: const EdgeInsets.only(top: Sp.sm),
              child: Text(
                context.tr(
                  'Exports contain the unlocked content as plain text.',
                ),
                style: TextStyle(color: p.warningText, fontSize: Fs.small),
              ),
            ),
        ],
      ),
    );
  }
}
