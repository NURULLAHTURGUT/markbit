import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../data/models/note.dart';
import '../theme/app_palette.dart';

/// Icon + colour for a [NoteStatus]. Status is always conveyed by both shape
/// and colour (never colour alone).
({IconData icon, Color color}) statusVisual(NoteStatus s, AppPalette p) =>
    switch (s) {
      NoteStatus.none => (icon: LucideIcons.circle, color: p.textFaint),
      NoteStatus.active => (icon: LucideIcons.circlePlay, color: p.textMuted),
      NoteStatus.onHold => (icon: LucideIcons.circlePause, color: p.warning),
      NoteStatus.completed => (icon: LucideIcons.circleCheck, color: p.success),
      NoteStatus.dropped => (icon: LucideIcons.circleX, color: p.danger),
    };
