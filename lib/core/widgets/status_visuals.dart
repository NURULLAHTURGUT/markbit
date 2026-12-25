import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../data/models/note.dart';
import '../l10n/app_strings.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// A note's status by name, the same height as a tag.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final NoteStatus status;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final visual = statusVisual(status, p);
    final color = visual.color;
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: Squircle.decoration(
        Rad.sm,
        color: color.withValues(alpha: .1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(visual.icon, size: 13, color: color),
          const SizedBox(width: Sp.xs),
          Flexible(
            child: Text(
              context.tr(status.label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.textMuted,
                fontSize: Fs.caption,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon + colour for a [NoteStatus]. Status is always conveyed by both shape
/// and colour (never colour alone).
({IconData icon, Color color}) statusVisual(NoteStatus s, AppPalette p) =>
    switch (s) {
      NoteStatus.none => (icon: LucideIcons.circle, color: p.textFaint),
      NoteStatus.active => (icon: LucideIcons.circlePlay, color: p.accentText),
      NoteStatus.onHold => (icon: LucideIcons.circlePause, color: p.warning),
      NoteStatus.completed => (icon: LucideIcons.circleCheck, color: p.success),
      NoteStatus.dropped => (icon: LucideIcons.circleX, color: p.danger),
    };
