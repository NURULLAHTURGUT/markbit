// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;

import '../../application/persistence_coordinator.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/ids.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../data/models/note.dart';
import '../../domain/note_tasks.dart';
import 'dialogs.dart';
import 'task_meta.dart';

/// Opens the note of [task] with the task's text selected.
void openTaskNote(WidgetRef ref, NoteTask task) {
  final lib = ref.read(libraryProvider.notifier);
  final current = lib.readable(task.noteId);
  if (current == null || current.trashed) return;
  final lines = current.body.split('\n');
  if (task.line < lines.length) {
    final start = lines
        .take(task.line)
        .fold<int>(0, (v, line) => v + line.length + 1);
    final offset = lines[task.line].indexOf(task.text);
    if (offset >= 0) {
      lib.queueReveal(
        task.noteId,
        start + offset,
        start + offset + task.text.length,
      );
    }
  }
  ref.read(openNoteProvider.notifier).open(task.noteId);
}

/// Ticks [task] off (or back on). A repeating task moves to its next date.
void setTaskDone(
  BuildContext context,
  WidgetRef ref,
  NoteTask task,
  bool done,
) {
  ref.read(persistenceProvider).flushEditors();
  final note = ref.read(libraryProvider.notifier).readable(task.noteId);
  if (note == null) return;
  final (body, next) = completeTask(note, task, done);
  ref.read(libraryProvider.notifier).updateContent(note.id, body: body);
  if (next != null) {
    showToast(
      context,
      context.tr('Repeats: next on {date}', {'date': dueLabel(context, next)}),
    );
  }
}

/// Stores a new date, priority or repeat rule for [task].
void setTaskMeta(WidgetRef ref, NoteTask task, TaskMeta meta) {
  ref.read(persistenceProvider).flushEditors();
  final note = ref.read(libraryProvider.notifier).readable(task.noteId);
  if (note == null) return;
  ref
      .read(libraryProvider.notifier)
      .updateContent(
        note.id,
        body: changeTask(
          note,
          task,
          id: newId(),
          due: meta.due,
          setDate: true,
          priority: meta.priority,
          repeat: meta.repeat,
          setRepeat: true,
        ),
      );
}

/// Column titles for [TaskRow]s with [TaskRow.columns] set.
class TaskRowHeader extends StatelessWidget {
  const TaskRowHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget label(String text) => Text(
      context.tr(text),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: p.textMuted,
        fontSize: Fs.caption,
        fontWeight: FontWeight.w500,
      ),
    );
    return Container(
      height: Density.row,
      padding: const EdgeInsets.symmetric(horizontal: Sp.md),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.separator)),
      ),
      child: Row(
        children: [
          const SizedBox(width: TaskRow.textStart - Sp.md),
          Expanded(child: label('Task')),
          const SizedBox(width: Sp.md),
          SizedBox(width: TaskRow.noteWidth, child: label('Note')),
          SizedBox(width: TaskMetaChips.dateWidth, child: label('Date')),
          SizedBox(
            width: TaskMetaChips.priorityWidth,
            child: label('Priority'),
          ),
          const SizedBox(width: Density.controlSm),
        ],
      ),
    );
  }
}

/// One task in a list, with its note, date and priority.
class TaskRow extends ConsumerStatefulWidget {
  const TaskRow({
    super.key,
    required this.task,
    required this.note,
    required this.now,
    required this.onDone,
    this.columns = false,
  });

  final NoteTask task;
  final Note note;
  final DateTime now;
  final ValueChanged<bool> onDone;

  /// Lines note, date and priority up in columns; needs [columnsFrom].
  final bool columns;

  static const double columnsFrom = 740;
  static const double noteWidth = 180;

  /// Where the task text starts, checkbox and gaps included.
  static const double textStart = Sp.md + 18 + Sp.md;

  @override
  ConsumerState<TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends ConsumerState<TaskRow> {
  bool _hover = false;
  bool _menuOpen = false;

  TaskMeta get _meta => widget.task.meta;

  void _change(TaskMeta meta) => setTaskMeta(ref, widget.task, meta);

  Future<void> _pickDate() async {
    final due = await pickTaskDate(context, widget.task.due);
    if (due != null && mounted) _change(_meta.withDue(due));
  }

  Widget _menu(BuildContext context) {
    final p = context.palette;
    final t = widget.task;
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    return AnimatedOpacity(
      opacity: _hover || _menuOpen || touch ? 1 : .65,
      duration: Motion.fast,
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _menuOpen = focused),
        child: PopupMenuButton<Object>(
          borderRadius: BorderRadius.circular(Rad.md),
          tooltip: context.tr('Task options'),
          icon: Icon(
            LucideIcons.ellipsis,
            size: Density.icon,
            color: p.textMuted,
          ),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(Density.controlSm),
            fixedSize: const Size.square(Density.controlSm),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onOpened: () => setState(() => _menuOpen = true),
          onCanceled: () => setState(() => _menuOpen = false),
          onSelected: (v) {
            setState(() => _menuOpen = false);
            if (v == 'date') _pickDate();
            if (v == 'clear') _change(_meta.withDue(null));
            if (v is TaskPriority) _change(_meta.withPriority(v));
            if (v is TaskRepeat) _change(_meta.withRepeat(v));
            if (v == 'norepeat') _change(_meta.withRepeat(null));
          },
          itemBuilder: (ctx) => [
            AppMenuItem(
              value: 'date',
              child: Text(ctx.tr('Set date and reminder')),
            ),
            if (t.due != null)
              AppMenuItem(value: 'clear', child: Text(ctx.tr('Remove date'))),
            const PopupMenuDivider(),
            for (final pr in TaskPriority.values.reversed)
              AppMenuItem(
                value: pr,
                checked: t.priority == pr,
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.flag,
                      size: Density.icon,
                      color: priorityColor(pr, p),
                    ),
                    const SizedBox(width: Sp.sm),
                    Text(ctx.tr(pr.label)),
                  ],
                ),
              ),
            const PopupMenuDivider(),
            for (final r in TaskRepeat.values)
              AppMenuItem(
                value: r,
                checked: t.repeat == r,
                child: Text(ctx.tr(r.label)),
              ),
            AppMenuItem(
              value: 'norepeat',
              checked: t.repeat == null,
              child: Text(ctx.tr('Does not repeat')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = widget.task;
    final columns = widget.columns;
    final text = Text.rich(
      TextSpan(children: _inlineTaskText(t.text, p)),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: TextStyle(
        color: t.done ? p.textMuted : p.text,
        fontSize: Fs.small,
        decoration: t.done ? TextDecoration.lineThrough : null,
      ),
    );
    final note = Text(
      widget.note.displayTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
    );
    final chips = TaskMetaChips(
      meta: _meta,
      done: t.done,
      columns: columns,
      revealEmpty: _hover,
      onChanged: _change,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Material(
        color: Colors.transparent,
        shape: Squircle.border(Rad.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          hoverColor: p.hover,
          onTap: () => openTaskNote(ref, t),
          child: Container(
            constraints: BoxConstraints(
              minHeight:
                  (columns ? 40 : 50) +
                  (MediaQuery.textScalerOf(context).scale(32) - 32).clamp(
                    0.0,
                    double.infinity,
                  ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: 2),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  SizedBox(
                    width: TaskRow.textStart - Sp.md,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AppCheckbox(
                        value: t.done,
                        onChanged: (v) => widget.onDone(v ?? false),
                      ),
                    ),
                  ),
                  if (columns) ...[
                    Expanded(child: text),
                    const SizedBox(width: Sp.md),
                    SizedBox(
                      width: TaskRow.noteWidth,
                      child: Padding(
                        padding: const EdgeInsets.only(right: Sp.md),
                        child: note,
                      ),
                    ),
                    chips,
                  ] else ...[
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [text, note],
                      ),
                    ),
                    const SizedBox(width: Sp.sm),
                    // Long labels wrap before they push the task out.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .55),
                      child: chips,
                    ),
                    const SizedBox(width: Sp.xs),
                  ],
                  _menu(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final _taskMarkdown = md.Document(inlineSyntaxes: [_TaskWikiSyntax()]);

class _TaskWikiSyntax extends md.InlineSyntax {
  _TaskWikiSyntax()
    : super(r'\[\[([^\[\]\n|]+)(?:\|([^\[\]\n]+))?\]\]', startCharacter: 91);

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(md.Element.text('wiki', (match[2] ?? match[1]!).trim()));
    return true;
  }
}

List<TextSpan> _inlineTaskText(String text, AppPalette palette) {
  TextSpan span(md.Node node) {
    if (node is md.Element) {
      final style = switch (node.tag) {
        'strong' => const TextStyle(fontWeight: FontWeight.w600),
        'em' => const TextStyle(fontStyle: FontStyle.italic),
        'del' => const TextStyle(decoration: TextDecoration.lineThrough),
        'a' || 'wiki' => TextStyle(color: palette.accentText),
        'code' => AppTheme.mono(
          size: Fs.caption,
        ).copyWith(backgroundColor: palette.fill),
        _ => null,
      };
      return TextSpan(
        style: style,
        children: node.children?.map(span).toList(),
      );
    }
    return TextSpan(text: node.textContent);
  }

  return _taskMarkdown.parseInline(text).map(span).toList();
}
