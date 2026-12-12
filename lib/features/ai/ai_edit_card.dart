// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../domain/ai/ai_note_edit.dart';
import '../../core/widgets/cover_image.dart';
import 'ai_cover.dart';

class _CoverPreview extends CustomPainter {
  const _CoverPreview(this.cover);
  final AiCover cover;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / AiCoverArt.size.width,
      size.height / AiCoverArt.size.height,
    );
    AiCoverArt.paint(canvas, cover);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoverPreview oldDelegate) => cover != oldDelegate.cover;
}

enum DiffKind { added, removed, context, gap }

typedef DiffLine = ({DiffKind kind, String text});

/// Line diff of a proposed edit, for the review card: every patch becomes a
/// small hunk; appended or rewritten content shows as added lines.
List<DiffLine> editDiff(AiNoteEdit edit) {
  if (edit.operation == 'metadata') return const [];
  if (edit.operation != 'patch') {
    return [
      for (final line in edit.content.trimRight().split('\n'))
        (kind: DiffKind.added, text: line),
    ];
  }
  final out = <DiffLine>[];
  for (final (i, change) in edit.edits.indexed) {
    if (i > 0) out.add((kind: DiffKind.gap, text: ''));
    out.addAll(lineDiff(change.before, change.after));
  }
  return out;
}

/// Longest-common-subsequence line diff; large inputs fall back to
/// "all removed, all added" to stay cheap.
List<DiffLine> lineDiff(String before, String after) {
  final a = before.split('\n'),
      b = after.isEmpty ? <String>[] : after.split('\n');
  if (a.length * b.length > 90000) {
    return [
      for (final l in a) (kind: DiffKind.removed, text: l),
      for (final l in b) (kind: DiffKind.added, text: l),
    ];
  }
  final lcs = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      lcs[i][j] = a[i] == b[j]
          ? lcs[i + 1][j + 1] + 1
          : (lcs[i + 1][j] > lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }
  final out = <DiffLine>[];
  var i = 0, j = 0;
  while (i < a.length && j < b.length) {
    if (a[i] == b[j]) {
      out.add((kind: DiffKind.context, text: a[i]));
      i++;
      j++;
    } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
      out.add((kind: DiffKind.removed, text: a[i++]));
    } else {
      out.add((kind: DiffKind.added, text: b[j++]));
    }
  }
  while (i < a.length) {
    out.add((kind: DiffKind.removed, text: a[i++]));
  }
  while (j < b.length) {
    out.add((kind: DiffKind.added, text: b[j++]));
  }
  return out;
}

/// One part of the note an edit touches, named after the heading it sits
/// under, like a file in a code agent's change list.
class EditSection {
  EditSection(this.label);
  String? label;
  int added = 0, removed = 0;
  final lines = <DiffLine>[];
  bool get changed => added + removed > 0;
}

final _heading = RegExp(r'^#{1,6}\s+(.+?)\s*#*\s*$');

/// Groups a diff by the nearest heading above each change.
List<EditSection> editSections(List<DiffLine> diff) {
  final out = <EditSection>[];
  var current = EditSection(null);
  for (final line in diff) {
    if (line.kind == DiffKind.gap) {
      if (current.lines.isNotEmpty) current.lines.add(line);
      continue;
    }
    final heading = _heading.firstMatch(line.text)?.group(1);
    if (heading != null) {
      if (current.changed) {
        out.add(current);
        current = EditSection(heading);
      } else {
        // Context before the first change only names the section.
        current
          ..label = heading
          ..lines.clear();
      }
    }
    current.lines.add(line);
    if (line.kind == DiffKind.added) current.added++;
    if (line.kind == DiffKind.removed) current.removed++;
  }
  out.add(current);
  for (final s in out) {
    while (s.lines.isNotEmpty && s.lines.last.kind == DiffKind.gap) {
      s.lines.removeLast();
    }
  }
  return out.where((s) => s.changed).toList();
}

/// A note change in the chat. Header: what happened, +/− totals and the
/// decision; below, the touched sections, each opening its own diff.
class AiEditCard extends StatefulWidget {
  const AiEditCard({
    super.key,
    required this.edit,
    this.coverAttachment,
    required this.canApprove,
    required this.onApply,
    required this.onReject,
    this.onUndo,
  });

  final AiNoteEdit edit;
  final String? coverAttachment;
  final bool canApprove;
  final VoidCallback onApply, onReject;

  /// Offered after the edit was applied in this session.
  final VoidCallback? onUndo;

  @override
  State<AiEditCard> createState() => _AiEditCardState();
}

class _AiEditCardState extends State<AiEditCard> {
  static const _sectionsShown = 4;
  final _open = <int, bool>{};
  bool _allSections = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final edit = widget.edit;
    final pending = edit.status == AiEditStatus.pending;
    final actions = _actions(context, pending);
    final diff = editDiff(edit);
    final sections = editSections(diff);
    final added = sections.fold(0, (n, s) => n + s.added);
    final removed = sections.fold(0, (n, s) => n + s.removed);
    // A proposal opens its changes for review; once decided, it folds.
    final openByDefault = pending && diff.length <= 40;
    final shown = _allSections || sections.length <= _sectionsShown + 1
        ? sections.length
        : _sectionsShown;

    final (title, icon, tone) = switch (edit.status) {
      AiEditStatus.pending => switch (edit.operation) {
        'append' => ('Add to note', LucideIcons.filePlus, p.accent),
        'replace' => ('Rewrite note', LucideIcons.fileWarning, p.warning),
        _ => ('Edit note', LucideIcons.filePen, p.accent),
      },
      AiEditStatus.applied => (
        'Note updated',
        LucideIcons.fileCheck,
        p.successFg,
      ),
      AiEditStatus.reverted => (
        'Change undone',
        LucideIcons.undo2,
        p.textMuted,
      ),
      AiEditStatus.declined => (
        'Change rejected',
        LucideIcons.fileX,
        p.textMuted,
      ),
      AiEditStatus.stale => ('Proposal outdated', LucideIcons.clock, p.warning),
    };
    final subtitle = switch (edit.status) {
      AiEditStatus.declined => context.tr('No changes were made to the note.'),
      AiEditStatus.stale => context.tr(
        'Your note changed after this proposal. Ask again to keep your latest changes.',
      ),
      _ => edit.summary,
    };

    return Container(
      key: const ValueKey('ai-edit-card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.bgSecondary,
        borderRadius: BorderRadius.circular(Rad.lg),
        border: Border.all(
          color: pending ? p.accent.withValues(alpha: .4) : p.border,
        ),
        boxShadow: p.shadowXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.md, Sp.md, Sp.sm, Sp.md),
            child: Row(
              spacing: Sp.sm + 2,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: p.isDark ? .15 : .1),
                    borderRadius: BorderRadius.circular(Rad.md),
                    border: Border.all(color: tone.withValues(alpha: .18)),
                  ),
                  child: Icon(icon, size: 16, color: tone),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        context.tr(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.text,
                          fontSize: Fs.body,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                      Row(
                        spacing: Sp.xs + 2,
                        children: [
                          if (diff.isNotEmpty) ...[
                            _Stat('+$added', p.successFg),
                            _Stat('−$removed', p.errorFg),
                          ],
                          if (subtitle.trim().isNotEmpty)
                            Flexible(
                              child: Text(
                                subtitle,
                                maxLines: edit.changesHeader ? 3 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: Fs.caption,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!edit.changesHeader) ...actions,
              ],
            ),
          ),
          if (edit.changesHeader &&
              (pending || edit.status == AiEditStatus.applied))
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.md, 0, Sp.md, Sp.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Sp.sm,
                children: [
                  if (edit.cover case final cover?)
                    if (cover == AiCover.remove)
                      Text(
                        context.tr('Remove cover'),
                        style: TextStyle(color: p.warning),
                      )
                    else
                      ClipRRect(
                        borderRadius: BorderRadius.circular(Rad.md),
                        child: AspectRatio(
                          aspectRatio: 4,
                          child: cover == AiCover.attachment
                              ? CoverImage(data: widget.coverAttachment ?? '')
                              : CustomPaint(painter: _CoverPreview(cover)),
                        ),
                      ),
                  if (edit.title case final title?) ...[
                    Text(
                      context.tr('Note title'),
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: Fs.caption,
                      ),
                    ),
                    Text(
                      title,
                      style: TextStyle(
                        color: p.text,
                        fontSize: Fs.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (edit.operation == 'replace' && pending)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Sp.md,
                vertical: Sp.sm,
              ),
              color: p.warning.withValues(alpha: .08),
              child: Row(
                spacing: Sp.xs + 2,
                children: [
                  Icon(LucideIcons.triangleAlert, size: 13, color: p.warning),
                  Expanded(
                    child: Text(
                      context.tr(
                        'Replaces the whole note. Review it before applying.',
                      ),
                      style: TextStyle(color: p.warning, fontSize: Fs.caption),
                    ),
                  ),
                ],
              ),
            ),
          for (var i = 0; i < shown; i++)
            _SectionRow(
              key: i == 0 ? const ValueKey('ai-edit-toggle-diff') : null,
              section: sections[i],
              fallback: switch (edit.operation) {
                'append' => context.tr('End of note'),
                'replace' => context.tr('Whole note'),
                _ => context.tr('Note'),
              },
              open:
                  _open[i] ?? (openByDefault && (i == 0 || diff.length <= 24)),
              onToggle: (open) => setState(() => _open[i] = open),
            ),
          if (shown < sections.length)
            AppPressable(
              key: const ValueKey('ai-edit-more-sections'),
              onTap: () => setState(() => _allSections = true),
              pressScale: 1,
              builder: (context, st) => Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Sp.md,
                  vertical: Sp.sm + 1,
                ),
                decoration: BoxDecoration(
                  color: st.hovered ? p.hover : null,
                  border: Border(top: BorderSide(color: p.separator)),
                ),
                child: Row(
                  spacing: Sp.xs,
                  children: [
                    Text(
                      context.tr('Show {n} more sections', {
                        'n': sections.length - shown,
                      }),
                      style: TextStyle(
                        color: st.hovered ? p.text : p.textMuted,
                        fontSize: Fs.small,
                      ),
                    ),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 14,
                      color: st.hovered ? p.text : p.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          if (edit.changesHeader && actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.md, Sp.md),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: Sp.sm,
                runSpacing: Sp.xs,
                children: actions,
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _actions(BuildContext context, bool pending) {
    final edit = widget.edit;
    if (pending) {
      return [
        AppButton(
          key: const ValueKey('ai-edit-reject'),
          label: context.tr('Reject'),
          variant: AppButtonVariant.ghost,
          size: AppButtonSize.small,
          onPressed: widget.canApprove ? widget.onReject : null,
        ),
        AppButton.primary(
          key: const ValueKey('ai-review-edit'),
          label: context.tr('Apply'),
          leadingIcon: LucideIcons.check,
          size: AppButtonSize.small,
          onPressed: widget.canApprove ? widget.onApply : null,
        ),
      ];
    }
    if (edit.status == AiEditStatus.applied && widget.onUndo != null) {
      return [
        AppButton(
          key: const ValueKey('ai-edit-undo'),
          label: context.tr('Undo'),
          leadingIcon: LucideIcons.undo2,
          variant: AppButtonVariant.secondary,
          size: AppButtonSize.small,
          onPressed: widget.onUndo,
        ),
      ];
    }
    return const [];
  }
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.section,
    required this.fallback,
    required this.open,
    required this.onToggle,
  });

  final EditSection section;
  final String fallback;
  final bool open;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final named = section.label != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPressable(
          onTap: () => onToggle(!open),
          pressScale: 1,
          builder: (context, st) => Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.md,
              vertical: Sp.sm + 1,
            ),
            decoration: BoxDecoration(
              color: st.hovered ? p.hover : null,
              border: Border(top: BorderSide(color: p.separator)),
            ),
            child: Row(
              spacing: Sp.sm,
              children: [
                Icon(
                  named ? LucideIcons.hash : LucideIcons.alignLeft,
                  size: 13,
                  color: p.textFaint,
                ),
                Expanded(
                  child: Text(
                    section.label ?? fallback,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: named ? p.text : p.textMuted,
                      fontSize: Fs.small,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                _Stat('+${section.added}', p.successFg),
                _Stat('−${section.removed}', p.errorFg),
                AnimatedRotation(
                  turns: open ? .5 : 0,
                  duration: Motion.normal,
                  curve: Motion.curve,
                  child: Icon(
                    LucideIcons.chevronDown,
                    size: 14,
                    color: st.hovered ? p.text : p.textFaint,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: Motion.normal,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: open
              ? _DiffView(lines: section.lines)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTheme.mono(
      size: 11.5,
      color: color,
      height: 1.2,
    ).copyWith(fontWeight: FontWeight.w600),
  );
}

class _DiffView extends StatefulWidget {
  const _DiffView({required this.lines});
  final List<DiffLine> lines;

  @override
  State<_DiffView> createState() => _DiffViewState();
}

class _DiffViewState extends State<_DiffView> {
  static const _limit = 12;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lines = widget.lines;
    final cut = !_all && lines.length > _limit + 2;
    final shown = cut ? lines.take(_limit).toList() : lines;
    final style = AppTheme.mono(size: 12, color: p.text, height: 1.55);
    Widget row(DiffLine line) {
      final (bg, sign, fg) = switch (line.kind) {
        DiffKind.added => (
          p.successFg.withValues(alpha: p.isDark ? .13 : .1),
          '+',
          p.successFg,
        ),
        DiffKind.removed => (
          p.errorFg.withValues(alpha: p.isDark ? .13 : .09),
          '−',
          p.errorFg,
        ),
        _ => (Colors.transparent, ' ', p.textFaint),
      };
      if (line.kind == DiffKind.gap) {
        return Container(
          height: 18,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(left: Sp.md),
          child: Text('⋯', style: style.copyWith(color: p.textFaint)),
        );
      }
      return Container(
        color: bg,
        padding: const EdgeInsets.only(right: Sp.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 26,
              child: Text(
                sign,
                textAlign: TextAlign.center,
                style: style.copyWith(color: fg),
              ),
            ),
            Expanded(
              child: Text(
                line.text.isEmpty ? ' ' : line.text,
                style: style.copyWith(
                  color: line.kind == DiffKind.context ? p.textMuted : p.text,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: p.codeBg,
        border: Border(top: BorderSide(color: p.separator)),
      ),
      padding: const EdgeInsets.symmetric(vertical: Sp.xs + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in shown) row(line),
          if (cut)
            AppPressable(
              key: const ValueKey('ai-edit-show-all'),
              onTap: () => setState(() => _all = true),
              pressScale: 1,
              builder: (context, st) => Padding(
                padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.md, 2),
                child: Row(
                  spacing: Sp.xs,
                  children: [
                    Icon(
                      LucideIcons.chevronsUpDown,
                      size: 13,
                      color: st.hovered ? p.text : p.textMuted,
                    ),
                    Text(
                      context.tr('Show all {n} lines', {'n': lines.length}),
                      style: TextStyle(
                        color: st.hovered ? p.text : p.textMuted,
                        fontSize: Fs.caption,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
