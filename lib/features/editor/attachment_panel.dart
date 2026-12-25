import '../../core/widgets/app_menu_item.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:convert';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers.dart';
import '../../application/persistence_coordinator.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../data/models/note.dart';
import '../../data/note_attachment_service.dart';
import '../dialogs/dialogs.dart';
import '../../core/util/file_dialogs.dart';

class AttachmentPanel extends ConsumerWidget {
  const AttachmentPanel({
    super.key,
    required this.note,
    this.padding = const EdgeInsets.symmetric(horizontal: Sp.xlg),
  });
  final Note note;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: padding,
    child: SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final e in note.attachments.entries)
            Padding(
              padding: const EdgeInsets.only(right: Sp.sm),
              child: Builder(
                builder: (chipContext) => ActionChip(
                  mouseCursor: WidgetStateMouseCursor.clickable,
                  avatar: Icon(
                    LucideIcons.paperclip,
                    size: 15,
                    color: context.palette.textMuted,
                  ),
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      '${e.value.name} • ${(e.value.size / 1024).ceil()} KB',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  onPressed: () async {
                    final p = context.palette;
                    final box = chipContext.findRenderObject() as RenderBox?;
                    final overlay =
                        Overlay.of(chipContext).context.findRenderObject()
                            as RenderBox?;
                    if (box == null || overlay == null) return;
                    final topLeft = box.localToGlobal(
                      Offset(0, box.size.height + 4),
                      ancestor: overlay,
                    );
                    PopupMenuItem<String> item(
                      String value,
                      IconData icon,
                      String label, {
                      Color? color,
                    }) => AppMenuItem<String>(
                      value: value,
                      height: 38,
                      child: Row(
                        children: [
                          Icon(icon, size: 18, color: color ?? p.textMuted),
                          const SizedBox(width: 10),
                          Text(label, style: TextStyle(color: color ?? p.text)),
                        ],
                      ),
                    );
                    final action = await showMenu<String>(
                      context: context,
                      position: RelativeRect.fromLTRB(
                        topLeft.dx,
                        topLeft.dy,
                        overlay.size.width - topLeft.dx,
                        0,
                      ),
                      items: [
                        item(
                          'open',
                          LucideIcons.externalLink,
                          context.tr('Open'),
                        ),
                        item(
                          'export',
                          LucideIcons.download,
                          context.tr('Export'),
                        ),
                        if (!note.trashed) ...[
                          const PopupMenuDivider(height: 8),
                          item(
                            'delete',
                            LucideIcons.trash2,
                            context.tr('Remove attachment'),
                            color: p.danger,
                          ),
                        ],
                      ],
                    );
                    if (action == null || !context.mounted) return;
                    try {
                      if (action == 'open') {
                        await NoteAttachmentService.open(e.value);
                      } else if (action == 'export') {
                        await saveBytesAs(
                          fileName: e.value.name,
                          bytes: base64Decode(e.value.data),
                        );
                      } else {
                        ref.read(persistenceProvider).flushEditors();
                        final current = ref
                            .read(libraryProvider)
                            .notes[note.id];
                        if (current == null) return;
                        final ok = await confirmAction(
                          context,
                          title: context.tr('Remove attachment'),
                          message: e.value.name,
                        );
                        if (ok) {
                          final latest = ref
                              .read(libraryProvider)
                              .notes[note.id];
                          if (latest == null || latest.trashed) return;
                          final files = {...latest.attachments}..remove(e.key);
                          final body = latest.body.replaceAll(
                            RegExp(
                              r'\[[^\]]*\]\(markbit://attachment/' +
                                  RegExp.escape(e.key) +
                                  r'\)',
                            ),
                            '',
                          );
                          ref
                              .read(libraryProvider.notifier)
                              .updateContent(
                                note.id,
                                body: body,
                                attachments: files,
                              );
                        }
                      }
                    } catch (error) {
                      if (context.mounted) {
                        showToast(
                          context,
                          context.tr(
                            error is FormatException
                                ? error.message
                                : 'Could not open this attachment.',
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
