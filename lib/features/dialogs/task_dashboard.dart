import '../../core/widgets/app_menu_item.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/widgets/app_notification.dart';
import 'dart:async';
import 'package:markdown/markdown.dart' as md;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/grouped_list.dart';
import '../../core/widgets/segmented_control.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/reminders.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/util/ids.dart';
import '../../data/models/note.dart';
import '../../domain/note_tasks.dart';
import 'calendar_view.dart';
import 'searchable_picker.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../domain/search_query.dart';
import 'dialogs.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/toggles.dart';

part 'task_capture.dart';

Future<void> showTaskDashboard(BuildContext context) => showAppDialog<void>(
  context: context,
  builder: (_) => const TaskDashboard(),
);

/// Views of the task list.
enum TaskView {
  today('Today'),
  week('This week'),
  overdue('Overdue'),
  open('Open tasks'),
  done('Completed'),
  all('All');

  const TaskView(this.label);
  final String label;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

bool taskOverdue(NoteTask task, DateTime now) {
  final due = task.due;
  if (task.done || due == null) return false;
  return due.isBefore(due.hour == 0 && due.minute == 0 ? _day(now) : now);
}

/// Whether [t] belongs in [view] at [now].
bool taskInView(NoteTask t, TaskView view, DateTime now) {
  final today = _day(now);
  final due = t.due;
  return switch (view) {
    TaskView.today =>
      !t.done &&
          due != null &&
          due.isBefore(today.add(const Duration(days: 1))),
    TaskView.week =>
      !t.done &&
          due != null &&
          due.isBefore(today.add(const Duration(days: 7))),
    TaskView.overdue => taskOverdue(t, now),
    TaskView.open => !t.done,
    TaskView.done => t.done,
    TaskView.all => true,
  };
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
  final days = _day(due).difference(_day(clock)).inDays;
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

class TaskDashboard extends ConsumerStatefulWidget {
  const TaskDashboard({super.key});
  @override
  ConsumerState<TaskDashboard> createState() => _TaskDashboardState();
}

class _TaskDashboardState extends ConsumerState<TaskDashboard> {
  TaskView _view = TaskView.open;
  final _search = TextEditingController();
  TaskPriority? _priority;

  /// Tasks ticked in this session stay in open-task views (struck through)
  /// until the view changes, so a click never makes a row jump away and it
  /// can be unticked right there.
  final _recentlyDone = <String>{};

  @override
  void initState() {
    super.initState();
    // Start on "Today" when something is due.
    final now = DateTime.now();
    final hasToday = ref
        .read(libraryProvider)
        .notes
        .values
        .expand(noteTasks)
        .any((t) => taskInView(t, TaskView.today, now));
    if (hasToday) _view = TaskView.today;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    ref.read(persistenceProvider).flushEditors();
    final added = await showAppDialog<bool>(
      context: context,
      builder: (_) => const _TaskCapture(),
    );
    if (added != true || !mounted) return;
    setState(() {
      _search.clear();
      _view = TaskView.open;
      _priority = null;
      _recentlyDone.clear();
    });
  }

  void _openTask(NoteTask task) {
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
    Navigator.pop(context);
  }

  void _update(NoteTask t, String Function(Note note) change) {
    ref.read(persistenceProvider).flushEditors();
    final note = ref.read(libraryProvider.notifier).readable(t.noteId);
    if (note == null) return;
    ref
        .read(libraryProvider.notifier)
        .updateContent(note.id, body: change(note));
  }

  Future<void> _date(NoteTask task) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: task.due ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final due = task.due;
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
    if (!mounted) return;
    _update(
      task,
      (note) => changeTask(
        note,
        task,
        id: newId(),
        due: DateTime(
          date.year,
          date.month,
          date.day,
          time?.hour ?? 0,
          time?.minute ?? 0,
        ),
        setDate: true,
      ),
    );
  }

  void _complete(NoteTask t, bool done) {
    setState(() {
      if (done) {
        _recentlyDone.add(t.key);
      } else {
        _recentlyDone.remove(t.key);
      }
    });
    ref.read(persistenceProvider).flushEditors();
    final note = ref.read(libraryProvider.notifier).readable(t.noteId);
    if (note == null) return;
    final (body, next) = completeTask(note, t, done);
    ref.read(libraryProvider.notifier).updateContent(note.id, body: body);
    if (next != null) {
      showToast(
        context,
        context.tr('Repeats: next on {date}', {
          'date': dueLabel(context, next),
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lib = ref.watch(libraryProvider), p = context.palette;
    final now = DateTime.now();
    final all = [
      for (final n in lib.notes.values)
        ...noteTasks(ref.read(libraryProvider.notifier).readable(n.id) ?? n),
    ];
    final needle = foldSearch(_search.text.trim());
    final matching = all
        .where(
          (t) =>
              (_priority == null || t.priority == _priority) &&
              (needle.isEmpty ||
                  foldSearch(t.text).contains(needle) ||
                  foldSearch(
                    lib.notes[t.noteId]!.displayTitle,
                  ).contains(needle)),
        )
        .toList();
    final counts = {
      for (final v in TaskView.values)
        v: matching.where((t) => taskInView(t, v, now)).length,
    };
    final tasks =
        matching
            .where(
              (t) =>
                  taskInView(t, _view, now) ||
                  t.done && _recentlyDone.contains(t.key),
            )
            .toList()
          ..sort(compareTasks);
    final notifications =
        ref.watch(settingsProvider.select((s) => s.systemNotifications)) &&
        TaskReminders.supported;
    final groups = <String, List<NoteTask>>{
      for (final bucket in [
        'Overdue',
        'Earlier',
        'Today',
        'This week',
        'Later',
        'No due date',
      ])
        bucket: [],
    };
    final tomorrow = _day(now.add(const Duration(days: 1)));
    final nextWeek = _day(now.add(const Duration(days: 7)));
    for (final task in tasks) {
      final due = task.due;
      final bucket = due == null
          ? 'No due date'
          : taskOverdue(task, now)
          ? 'Overdue'
          : _day(due) == _day(now)
          ? 'Today'
          : due.isBefore(tomorrow)
          ? 'Earlier'
          : due.isBefore(nextWeek)
          ? 'This week'
          : 'Later';
      groups[bucket]!.add(task);
    }
    Widget filters(Iterable<TaskView> views, {bool expand = false}) =>
        SegmentedControl<TaskView>(
          expand: expand,
          selected: _view,
          onChanged: (view) => setState(() {
            _view = view;
            _recentlyDone.clear();
          }),
          segments: [
            for (final view in views)
              Segment(
                value: view,
                label: context.tr(view.label),
                count: counts[view],
              ),
          ],
        );
    return AppDialog(
      icon: LucideIcons.listChecks,
      title: context.tr('Tasks'),
      subtitle: context.tr(
        notifications
            ? 'Tasks from all notes. Reminders arrive as system notifications, even when Markbit is closed.'
            : 'Tasks from all notes. Reminders appear while Markbit is open.',
      ),
      width: 1120,
      height: 760,
      scrollable: false,
      headerActions: [
        if (MediaQuery.sizeOf(context).width >= 650)
          FilledButton.icon(
            key: const ValueKey('task-new'),
            onPressed: _capture,
            icon: const Icon(LucideIcons.plus, size: 16),
            label: Text(context.tr('New task')),
          )
        else
          AppIconButton(
            key: const ValueKey('task-new'),
            boxSize: Density.control,
            icon: LucideIcons.plus,
            tooltip: context.tr('New task'),
            onPressed: _capture,
          ),
        TextButton.icon(
          key: const ValueKey('task-calendar'),
          onPressed: () {
            Navigator.pop(context);
            showCalendarView(context);
          },
          style: TextButton.styleFrom(
            foregroundColor: p.textMuted,
            minimumSize: const Size(0, Density.control),
            padding: const EdgeInsets.symmetric(horizontal: Sp.md),
            backgroundColor: Colors.transparent,
          ),
          icon: const Icon(LucideIcons.calendar, size: Density.icon),
          label: Text(context.tr('Calendar')),
        ),
      ],
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (matching.isNotEmpty &&
              MediaQuery.sizeOf(context).height > 540) ...[
            Row(
              spacing: 12,
              children: [
                Text(
                  context.tr('Tasks done'),
                  style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                ),
                Expanded(
                  child: LinearProgressIndicator(
                    value: counts[TaskView.done]! / matching.length,
                    minHeight: 5,
                    color: p.success,
                    backgroundColor: p.bgTertiary,
                    borderRadius: BorderRadius.circular(5),
                    semanticsLabel: context.tr('Tasks done'),
                  ),
                ),
                Text(
                  '${counts[TaskView.done]} / ${matching.length}',
                  style: TextStyle(
                    color: p.text,
                    fontWeight: FontWeight.w600,
                    fontSize: Fs.small,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Sp.lg),
          ],
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: Sp.md,
              runSpacing: Sp.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 700
                      ? constraints.maxWidth
                      : 260,
                  child: AppSearchField(
                    controller: _search,
                    hint: context.tr('Search tasks'),
                    onChanged: (_) => setState(() {}),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_search.text.isNotEmpty)
                          AppIconButton(
                            icon: LucideIcons.x,
                            tooltip: context.tr('Clear search'),
                            onPressed: () => setState(_search.clear),
                          ),
                        PopupMenuButton<String>(
                          tooltip: context.tr('Priority'),
                          position: PopupMenuPosition.under,
                          onSelected: (v) => setState(
                            () => _priority = v == 'all'
                                ? null
                                : TaskPriority.parse(v),
                          ),
                          itemBuilder: (_) => [
                            AppMenuItem(
                              value: 'all',
                              checked: _priority == null,
                              child: Text(context.tr('All')),
                            ),
                            for (final pr in TaskPriority.values.reversed)
                              AppMenuItem(
                                value: pr.name,
                                checked: _priority == pr,
                                child: Text(context.tr(pr.label)),
                              ),
                          ],
                          child: SizedBox.square(
                            dimension: 32,
                            child: Icon(
                              LucideIcons.flag,
                              size: 16,
                              color: _priority == null
                                  ? p.textMuted
                                  : priorityColor(_priority!, p),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (constraints.maxWidth < 540 &&
                    MediaQuery.sizeOf(context).height >= 440)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: Sp.xs,
                    children: [
                      filters(TaskView.values.take(3), expand: true),
                      filters(TaskView.values.skip(3), expand: true),
                    ],
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: filters(TaskView.values),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Sp.md),
          Expanded(
            child: tasks.isEmpty
                ? DialogEmptyState(
                    icon: LucideIcons.circleCheckBig,
                    message: context.tr('No tasks found'),
                  )
                : CustomScrollView(
                    slivers: [
                      for (final group in groups.entries.where(
                        (group) => group.value.isNotEmpty,
                      ))
                        GroupedListSliver(
                          label: context.tr(group.key),
                          background: p.surface,
                          itemCount: group.value.length,
                          itemBuilder: (ctx, i) {
                            final task = group.value[i];
                            return _TaskRow(
                              task: task,
                              note: lib.notes[task.noteId]!,
                              now: now,
                              onDone: (v) => _complete(task, v),
                              onOpen: () => _openTask(task),
                              onDate: () => _date(task),
                              onClearDate: () => _update(
                                task,
                                (n) => changeTask(n, task, setDate: true),
                              ),
                              onPriority: (pr) => _update(
                                task,
                                (n) => changeTask(
                                  n,
                                  task,
                                  id: newId(),
                                  priority: pr,
                                ),
                              ),
                              onRepeat: (r) => _update(
                                task,
                                (n) => changeTask(
                                  n,
                                  task,
                                  id: newId(),
                                  repeat: r,
                                  setRepeat: true,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _TaskRow extends StatefulWidget {
  const _TaskRow({
    required this.task,
    required this.note,
    required this.now,
    required this.onDone,
    required this.onOpen,
    required this.onDate,
    required this.onClearDate,
    required this.onPriority,
    required this.onRepeat,
  });

  final NoteTask task;
  final Note note;
  final DateTime now;
  final ValueChanged<bool> onDone;
  final VoidCallback onOpen, onDate, onClearDate;
  final ValueChanged<TaskPriority> onPriority;
  final ValueChanged<TaskRepeat?> onRepeat;

  @override
  State<_TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<_TaskRow> {
  bool _hover = false;
  bool _menuOpen = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = widget.task;
    final overdue = taskOverdue(t, widget.now);
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final dateColor = overdue ? p.danger : p.textMuted;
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
          onTap: widget.onOpen,
          child: SizedBox(
            height:
                50 +
                (MediaQuery.textScalerOf(context).scale(32) - 32).clamp(
                  0.0,
                  double.infinity,
                ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.md),
              child: Row(
                children: [
                  AppCheckbox(
                    value: t.done,
                    onChanged: (v) => widget.onDone(v ?? false),
                  ),
                  const SizedBox(width: Sp.md),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(children: _inlineTaskText(t.text, p)),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            color: t.done ? p.textMuted : p.text,
                            fontSize: Fs.small,
                            decoration: t.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        Text(
                          widget.note.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.textMuted,
                            fontSize: Fs.caption,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (t.due != null)
                    Flexible(
                      child: Container(
                        margin: const EdgeInsets.only(left: Sp.sm),
                        padding: const EdgeInsets.symmetric(
                          horizontal: Sp.sm,
                          vertical: Sp.xs,
                        ),
                        decoration: Squircle.decoration(
                          Rad.sm,
                          color: overdue
                              ? p.danger.withValues(alpha: .10)
                              : p.fill,
                        ),
                        child: Text(
                          dueLabel(context, t.due!, now: widget.now),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: dateColor,
                            fontSize: Fs.caption,
                          ),
                        ),
                      ),
                    ),
                  if (t.repeat != null)
                    Padding(
                      padding: const EdgeInsets.only(left: Sp.sm),
                      child: Tooltip(
                        message: context.tr(t.repeat!.label),
                        child: Icon(
                          LucideIcons.repeat,
                          size: Density.iconSm,
                          color: p.textMuted,
                        ),
                      ),
                    ),
                  if (t.priority != TaskPriority.none)
                    Padding(
                      padding: const EdgeInsets.only(left: Sp.sm),
                      child: Tooltip(
                        message: context.tr(t.priority.label),
                        child: Icon(
                          LucideIcons.flag,
                          size: Density.iconSm,
                          color: priorityColor(t.priority, p),
                        ),
                      ),
                    ),
                  const SizedBox(width: Sp.sm),
                  AnimatedOpacity(
                    opacity: _hover || _menuOpen || touch ? 1 : .65,
                    duration: Motion.fast,
                    child: Focus(
                      canRequestFocus: false,
                      onFocusChange: (focused) =>
                          setState(() => _menuOpen = focused),
                      child: PopupMenuButton<Object>(
                        borderRadius: BorderRadius.circular(Rad.md),
                        tooltip: context.tr('Task options'),
                        icon: Icon(
                          LucideIcons.ellipsis,
                          size: Density.icon,
                          color: p.textMuted,
                        ),
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(Density.controlSm),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onOpened: () => setState(() => _menuOpen = true),
                        onCanceled: () => setState(() => _menuOpen = false),
                        onSelected: (v) {
                          setState(() => _menuOpen = false);
                          if (v == 'date') widget.onDate();
                          if (v == 'clear') widget.onClearDate();
                          if (v is TaskPriority) widget.onPriority(v);
                          if (v is TaskRepeat) widget.onRepeat(v);
                          if (v == 'norepeat') widget.onRepeat(null);
                        },
                        itemBuilder: (ctx) => [
                          AppMenuItem(
                            value: 'date',
                            child: Text(ctx.tr('Set date and reminder')),
                          ),
                          if (t.due != null)
                            AppMenuItem(
                              value: 'clear',
                              child: Text(ctx.tr('Remove date')),
                            ),
                          const PopupMenuDivider(),
                          for (final pr in TaskPriority.values.reversed)
                            AppMenuItem(
                              value: pr,
                              checked: t.priority == pr,
                              child: Row(
                                children: [
                                  Icon(
                                    LucideIcons.flag,
                                    size: 16,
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
                  ),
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

/// Keeps reminders scheduled: operating-system notifications when
/// available (they also arrive while Markbit is closed), in-app notices
/// otherwise.
class TaskReminderHost extends ConsumerStatefulWidget {
  const TaskReminderHost({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<TaskReminderHost> createState() => _TaskReminderHostState();
}

class _TaskReminderHostState extends ConsumerState<TaskReminderHost> {
  /// Wakes up when the next in-app reminder is due, instead of scanning
  /// every task on a fixed interval.
  Timer? _timer;
  Timer? _rearm;
  Timer? _syncTimer;
  final Set<String> _shown = {};
  TaskReminders? _system;
  late final AppLifecycleListener _lifecycle;

  /// Longest single wait: a timer can run late after the computer sleeps,
  /// so the next due time is looked up again at least this often.
  static const _maxWait = Duration(minutes: 15);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _wake());
    // Edits can add or move due dates; look again once typing settles.
    ref.listenManual(libraryProvider, (_, _) => _scheduleWake());
    ref.listenManual(
      settingsProvider.select((s) => s.systemNotifications),
      (_, _) => _scheduleWake(),
    );
    _lifecycle = AppLifecycleListener(onResume: _wake);
    if (ref.read(reminderPlatformEnabledProvider) && TaskReminders.supported) {
      final reminders = _system = TaskReminders(ref.read(sharedPrefsProvider))
        ..onOpen = (id) {
          if (mounted && ref.read(libraryProvider).notes.containsKey(id)) {
            ref.read(openNoteProvider.notifier).open(id);
          }
        };
      reminders.init().then((_) => _scheduleSync());
      ref.listenManual(libraryProvider, (_, _) => _scheduleSync());
      ref.listenManual(
        settingsProvider.select((s) => s.systemNotifications),
        (_, on) => on ? _scheduleSync() : reminders.clear(),
      );
    }
  }

  bool get _systemActive =>
      _system?.available == true &&
      ref.read(settingsProvider).systemNotifications;

  void _scheduleSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted || !_systemActive) return;
      final lib = ref.read(libraryProvider);
      _system!.sync([
        for (final n in lib.notes.values)
          if (!n.isLocked)
            for (final t in noteTasks(n)) (n, t),
      ]);
    });
  }

  void _scheduleWake() {
    _rearm?.cancel();
    _rearm = Timer(const Duration(seconds: 5), _wake);
  }

  /// Shows what is due now, then sleeps until the next due time.
  void _wake() {
    _timer?.cancel();
    _timer = null;
    if (!mounted) return;
    final next = _check();
    // System notifications already cover reminders: nothing to wait for.
    if (_systemActive) return;
    var wait = _maxWait;
    if (next != null) {
      final until =
          next.difference(DateTime.now()) + const Duration(seconds: 1);
      if (until < wait) wait = until.isNegative ? Duration.zero : until;
    }
    _timer = Timer(wait, _wake);
  }

  /// Shows in-app notices for tasks that are due; returns the earliest due
  /// time still ahead, if any.
  DateTime? _check() {
    // System notifications already cover this; avoid showing both.
    if (!mounted || _systemActive) return null;
    final prefs = ref.read(sharedPrefsProvider);
    final now = DateTime.now();
    DateTime? next;
    for (final n in ref.read(libraryProvider).notes.values) {
      for (final t in noteTasks(n)) {
        final due = t.due;
        if (t.done || due == null) continue;
        if (due.isAfter(now)) {
          if (next == null || due.isBefore(next)) next = due;
          continue;
        }
        final key = 'task_notice:${t.key}:${t.due!.toIso8601String()}';
        if (_shown.contains(key) || prefs.getBool(key) == true) continue;
        _shown.add(key);
        unawaited(prefs.setBool(key, true));
        AppNotifications.show(
          context,
          '${context.tr('Task reminder')}: ${t.text}',
          duration: const Duration(seconds: 12),
          actionLabel: context.tr('Open'),
          onAction: () => ref.read(openNoteProvider.notifier).open(n.id),
        );
      }
    }
    return next;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rearm?.cancel();
    _syncTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
