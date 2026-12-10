// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_palette.dart';
import '../../domain/markdown_callout.dart';

enum MermaidTemplate {
  flowchart('Flowchart', 'flowchart TD\n  A --> B'),
  sequence('Sequence diagram', 'sequenceDiagram\n  A->>B: 1');

  const MermaidTemplate(this.label, this.source);
  final String label;
  final String source;

  String get markdown => '```mermaid\n$source\n```';
}

extension CalloutAppearance on CalloutType {
  IconData get icon => switch (this) {
    CalloutType.note => LucideIcons.stickyNote,
    CalloutType.tip => LucideIcons.lightbulb,
    CalloutType.info => LucideIcons.info,
    CalloutType.success => LucideIcons.circleCheck,
    CalloutType.warning || CalloutType.caution => LucideIcons.triangleAlert,
    CalloutType.danger => LucideIcons.octagonAlert,
    CalloutType.important => LucideIcons.circleAlert,
    CalloutType.question => LucideIcons.circleHelp,
    CalloutType.quote => LucideIcons.quote,
  };

  Color tint(AppPalette palette) => switch (this) {
    CalloutType.note || CalloutType.important => palette.accent,
    CalloutType.info || CalloutType.question => palette.info,
    CalloutType.tip || CalloutType.success => palette.successFg,
    CalloutType.warning || CalloutType.caution => palette.warning,
    CalloutType.danger => palette.errorFg,
    CalloutType.quote => palette.textMuted,
  };
}

String noteDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
