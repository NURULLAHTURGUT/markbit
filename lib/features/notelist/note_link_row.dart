// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/time_ago.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../data/models/note.dart';

/// One line that leads to a note: kind, title and when it last changed.
class NoteLinkRow extends StatelessWidget {
  const NoteLinkRow({super.key, required this.note, required this.onTap});

  final Note note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      builder: (context, state) => AppFocusRing(
        visible: state.focused,
        radius: Rad.md,
        color: p.focusRing,
        child: Container(
          constraints: const BoxConstraints(minHeight: Density.control),
          padding: const EdgeInsets.symmetric(horizontal: Sp.md),
          decoration: BoxDecoration(
            color: state.hover ? p.hover : null,
            borderRadius: BorderRadius.circular(Rad.md),
          ),
          child: Row(
            children: [
              Icon(
                note.isLocked
                    ? LucideIcons.lock
                    : switch (note.kind) {
                        NoteKind.canvas => LucideIcons.shapes,
                        NoteKind.code => LucideIcons.code,
                        NoteKind.markdown => LucideIcons.fileText,
                      },
                size: Density.iconSm,
                color: p.iconSecondary,
              ),
              const SizedBox(width: Sp.sm),
              Expanded(
                child: Text(
                  note.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.text, fontSize: Fs.small),
                ),
              ),
              const SizedBox(width: Sp.sm),
              Text(
                timeAgo(note.updatedAt),
                style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
