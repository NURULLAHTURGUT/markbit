// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../domain/note_tasks.dart';

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

bool _late(DateTime due, DateTime now) =>
    due.isBefore(due.hour == 0 && due.minute == 0 ? dayOf(now) : now);

bool taskOverdue(NoteTask task, DateTime now) {
  final due = task.due;
  return !task.done && due != null && _late(due, now);
}

/// Overdue first, then by date (undated last), then by priority.
int compareTasks(NoteTask a, NoteTask b) {
  final da = a.due ?? DateTime(9999), db = b.due ?? DateTime(9999);
  final c = da.compareTo(db);
  if (c != 0) return c;
  return b.priority.index.compareTo(a.priority.index);
}

Color priorityColor(TaskPriority p, AppPalette palette) => switch (p) {
  TaskPriority.high => palette.danger,
  TaskPriority.medium => palette.warning,
  TaskPriority.low => palette.info,
  TaskPriority.none => palette.textFaint,
};

/// "Today 14:00", "Tomorrow", "3 days overdue", "Mon 12 Oct"...
String dueLabel(BuildContext context, DateTime due, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  // Counted in UTC: a day with a clock change is not 24 hours long.
  final days = DateTime.utc(
    due.year,
    due.month,
    due.day,
  ).difference(DateTime.utc(clock.year, clock.month, clock.day)).inDays;
  final time = TimeOfDay.fromDateTime(due).format(context);
  final hasTime = due.hour != 0 || due.minute != 0;
  if (due.isBefore(clock) && days < 0) {
    return context.tr('{n} days overdue', {'n': -days});
  }
  final day = switch (days) {
    0 => context.tr('Today'),
    1 => context.tr('Tomorrow'),
    -1 => context.tr('Yesterday'),
    _ => MaterialLocalizations.of(context).formatShortMonthDay(due),
  };
  return hasTime ? '$day $time' : day;
}

/// Asks for a day and an optional time; null when the date was not picked.
Future<DateTime?> pickTaskDate(BuildContext context, DateTime? due) async {
  // An imported date can lie outside the usual range.
  final first = DateTime(2020), last = DateTime(2100);
  final date = await showDatePicker(
    context: context,
    initialDate: due ?? DateTime.now(),
    firstDate: due != null && due.isBefore(first) ? due : first,
    lastDate: due != null && due.isAfter(last) ? due : last,
  );
  if (date == null || !context.mounted) return null;
  final hadTime = due != null && (due.hour != 0 || due.minute != 0);
  // The time is optional: skipping it keeps the picked day as a
  // date-only due date instead of discarding it.
  final time = await showTimePicker(
    context: context,
    cancelText: context.tr('No time'),
    initialTime: hadTime
        ? TimeOfDay.fromDateTime(due)
        : const TimeOfDay(hour: 9, minute: 0),
  );
  return DateTime(
    date.year,
    date.month,
    date.day,
    time?.hour ?? 0,
    time?.minute ?? 0,
  );
}

/// The date, priority and repeat rule of a task, shown in the note in place
/// of the comment that stores them. A click changes the value.
class TaskMetaChips extends StatelessWidget {
  const TaskMetaChips({
    super.key,
    required this.meta,
    this.done = false,
    this.columns = false,
    this.revealEmpty = false,
    this.onChanged,
  });

  final TaskMeta meta;
  final bool done;

  /// Puts the values in cells of [dateWidth] and [priorityWidth], so rows
  /// of a list line up.
  final bool columns;

  /// With [columns]: offers a button in cells without a value.
  final bool revealEmpty;

  /// Null: the chips only inform.
  final ValueChanged<TaskMeta>? onChanged;

  static const height = 20.0;
  static const dateWidth = 176.0;
  static const priorityWidth = 112.0;

  Future<T?> _menu<T>(BuildContext anchor, List<PopupMenuEntry<T>> items) {
    final box = anchor.findRenderObject();
    final overlay = Overlay.of(anchor).context.findRenderObject();
    if (box is! RenderBox || overlay is! RenderBox) return Future.value();
    final origin = box.localToGlobal(
      Offset(0, box.size.height + Sp.xs),
      ancestor: overlay,
    );
    return showMenu<T>(
      context: anchor,
      position: RelativeRect.fromSize(origin & Size.zero, overlay.size),
      items: items,
    );
  }

  Future<void> _changeDate(BuildContext context) async {
    final now = DateTime.now();
    final due = meta.due;
    // Moving to another day keeps the time.
    DateTime on(int days) => DateTime(
      now.year,
      now.month,
      now.day + days,
      due?.hour ?? 0,
      due?.minute ?? 0,
    );
    final choice = await _menu<String>(context, [
      for (final (value, label) in const [
        ('0', 'Today'),
        ('1', 'Tomorrow'),
        ('7', 'In a week'),
      ])
        AppMenuItem(value: value, child: Text(context.tr(label))),
      AppMenuItem(value: 'pick', child: Text(context.tr('Pick a date…'))),
      if (due != null) ...[
        const PopupMenuDivider(),
        AppMenuItem(value: 'clear', child: Text(context.tr('Remove date'))),
      ],
    ]);
    if (choice == null || !context.mounted) return;
    if (choice == 'clear') {
      onChanged?.call(meta.withDue(null));
      return;
    }
    final next = choice == 'pick'
        ? await pickTaskDate(context, due)
        : on(int.parse(choice));
    if (next != null && context.mounted) onChanged?.call(meta.withDue(next));
  }

  Future<void> _changePriority(BuildContext context) async {
    final choice = await _menu<TaskPriority>(context, [
      for (final priority in TaskPriority.values.reversed)
        AppMenuItem(
          value: priority,
          checked: meta.priority == priority,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Sp.sm,
            children: [
              Icon(
                LucideIcons.flag,
                size: Density.icon,
                color: priorityColor(priority, context.palette),
              ),
              Text(context.tr(priority.label)),
            ],
          ),
        ),
    ]);
    if (choice != null && context.mounted) {
      onChanged?.call(meta.withPriority(choice));
    }
  }

  Future<void> _changeRepeat(BuildContext context) async {
    final choice = await _menu<String>(context, [
      for (final repeat in TaskRepeat.values)
        AppMenuItem(
          value: repeat.name,
          checked: meta.repeat == repeat,
          child: Text(context.tr(repeat.label)),
        ),
      AppMenuItem(
        value: 'none',
        checked: meta.repeat == null,
        child: Text(context.tr('Does not repeat')),
      ),
    ]);
    if (choice == null || !context.mounted) return;
    onChanged?.call(meta.withRepeat(TaskRepeat.parse(choice)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final due = meta.due;
    final late = !done && due != null && _late(due, DateTime.now());
    final date = due == null
        ? null
        : _MetaChip(
            key: const ValueKey('task-chip-date'),
            icon: LucideIcons.calendar,
            label: dueLabel(context, due),
            tooltip: 'Change date',
            color: late ? p.dangerText : p.textMuted,
            background: late ? p.danger.withValues(alpha: .1) : p.fill,
            onTap: onChanged == null ? null : _changeDate,
          );
    final priority = meta.priority == TaskPriority.none
        ? null
        : _MetaChip(
            key: const ValueKey('task-chip-priority'),
            icon: LucideIcons.flag,
            iconColor: done ? null : priorityColor(meta.priority, p),
            label: context.tr(meta.priority.label),
            tooltip: 'Change priority',
            color: p.textMuted,
            background: p.fill,
            onTap: onChanged == null ? null : _changePriority,
          );
    final repeat = meta.repeat == null
        ? null
        : _MetaChip(
            key: const ValueKey('task-chip-repeat'),
            icon: LucideIcons.repeat,
            tooltip: meta.repeat!.label,
            color: p.textMuted,
            background: p.fill,
            onTap: onChanged == null ? null : _changeRepeat,
          );
    if (!columns) {
      return Wrap(
        spacing: Sp.xs,
        runSpacing: 2,
        children: [?date, ?priority, ?repeat],
      );
    }
    Widget? add(
      IconData icon,
      String tooltip,
      void Function(BuildContext) onTap,
    ) => !revealEmpty || onChanged == null
        ? null
        : _MetaChip(
            icon: icon,
            tooltip: tooltip,
            color: p.textFaint,
            background: Colors.transparent,
            onTap: onTap,
          );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: dateWidth,
          child: Padding(
            padding: const EdgeInsets.only(right: Sp.md),
            child: Row(
              spacing: Sp.xs,
              children: [
                if (date != null)
                  Flexible(child: date)
                else
                  ?add(
                    LucideIcons.calendarPlus,
                    'Set date and reminder',
                    _changeDate,
                  ),
                ?repeat,
              ],
            ),
          ),
        ),
        SizedBox(
          width: priorityWidth,
          child: Align(
            alignment: Alignment.centerLeft,
            child:
                priority ?? add(LucideIcons.flag, 'Priority', _changePriority),
          ),
        ),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.background,
    this.iconColor,
    this.label,
    this.onTap,
  });

  final IconData icon;
  final String? label;
  final String tooltip;
  final Color color, background;
  final Color? iconColor;
  final void Function(BuildContext context)? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: context.tr(tooltip),
    child: AppPressable(
      onTap: onTap == null ? null : () => onTap!(context),
      builder: (context, state) => AppFocusRing(
        visible: state.focused,
        radius: Rad.sm,
        color: context.palette.focusRing,
        child: Container(
          constraints: const BoxConstraints(minHeight: TaskMetaChips.height),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: state.hover
                ? Color.alphaBlend(context.palette.hover, background)
                : background,
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Sp.xs,
            children: [
              Icon(icon, size: 12, color: iconColor ?? color),
              if (label case final label?)
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: Fs.caption,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
