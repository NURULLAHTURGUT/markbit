import '../../core/widgets/app_menu_item.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/widgets/app_notification.dart';
import 'dart:async';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/grouped_list.dart';
import '../../core/widgets/segmented_control.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/note_vault.dart';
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
import 'searchable_picker.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../domain/search_query.dart';
import 'task_meta.dart';
import 'task_row.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/text_menu.dart';

export 'task_meta.dart';

part 'task_capture.dart';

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

/// Whether [t] belongs in [view] at [now].
bool taskInView(NoteTask t, TaskView view, DateTime now) {
  final due = t.due;
  return switch (view) {
    TaskView.today => dueByToday(t, now),
    TaskView.week =>
      !t.done &&
          due != null &&
          due.isBefore(DateTime(now.year, now.month, now.day + 7)),
    TaskView.overdue => taskOverdue(t, now),
    TaskView.open => !t.done,
    TaskView.done => t.done,
    TaskView.all => true,
  };
}

/// All tasks of all notes, as a page of the main window.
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

  void _complete(NoteTask t, bool done) {
    setState(() {
      if (done) {
        _recentlyDone.add(t.key);
      } else {
        _recentlyDone.remove(t.key);
      }
    });
    setTaskDone(context, ref, t, done);
  }

  @override
  Widget build(BuildContext context) {
    final lib = ref.watch(libraryProvider), p = context.palette;
    // Tasks of a protected note leave the list when the note locks again.
    ref.watch(noteVaultProvider);
    ref.watch(todayProvider);
    final now = DateTime.now();
    final all = [
      for (final n in lib.notes.values)
        for (final task in noteTasks(
          ref.read(libraryProvider.notifier).readable(n.id) ?? n,
        ))
          if (task.text.isNotEmpty) task,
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
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final nextWeek = DateTime(now.year, now.month, now.day + 7);
    for (final task in tasks) {
      final due = task.due;
      final bucket = due == null
          ? 'No due date'
          : taskOverdue(task, now)
          ? 'Overdue'
          : dayOf(due) == dayOf(now)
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
      pageWidth: 1200,
      scrollable: false,
      headerActions: [
        if (MediaQuery.sizeOf(context).width >= 650)
          OutlinedButton.icon(
            key: const ValueKey('task-calendar'),
            onPressed: () =>
                ref.read(appPageProvider.notifier).show(AppPage.calendar),
            icon: const Icon(LucideIcons.calendar, size: Density.icon),
            label: Text(context.tr('Calendar')),
          )
        else
          AppIconButton(
            key: const ValueKey('task-calendar'),
            icon: LucideIcons.calendar,
            tooltip: context.tr('Calendar'),
            onPressed: () =>
                ref.read(appPageProvider.notifier).show(AppPage.calendar),
          ),
        PageAction(
          key: const ValueKey('task-new'),
          icon: LucideIcons.plus,
          label: context.tr('New task'),
          onPressed: _capture,
        ),
      ],
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (matching.isNotEmpty &&
              MediaQuery.sizeOf(context).height > 540) ...[
            LayoutBuilder(
              builder: (context, box) => Row(
                spacing: 12,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                    child: Text(
                      context.tr('Tasks done'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                    ),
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
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final columns =
                          constraints.maxWidth >= TaskRow.columnsFrom;
                      final list = CustomScrollView(
                        slivers: [
                          for (final group in groups.entries.where(
                            (group) => group.value.isNotEmpty,
                          ))
                            GroupedListSliver(
                              label: context.tr(group.key),
                              background: AppPageHost.background(context),
                              itemCount: group.value.length,
                              itemBuilder: (ctx, i) {
                                final task = group.value[i];
                                return TaskRow(
                                  key: ValueKey(task.key),
                                  task: task,
                                  note: lib.notes[task.noteId]!,
                                  now: now,
                                  columns: columns,
                                  onDone: (v) => _complete(task, v),
                                );
                              },
                            ),
                        ],
                      );
                      if (!columns) return list;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const TaskRowHeader(),
                          Expanded(child: list),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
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
    final due = <NoteTask>[];
    for (final n in ref.read(libraryProvider).notes.values) {
      for (final t in noteTasks(n)) {
        final at = t.due;
        if (t.done || at == null) continue;
        if (at.isAfter(now)) {
          if (next == null || at.isBefore(next)) next = at;
          continue;
        }
        final key = 'task_notice:${t.key}:${at.toIso8601String()}';
        if (_shown.contains(key) || prefs.getBool(key) == true) continue;
        _shown.add(key);
        unawaited(prefs.setBool(key, true));
        due.add(t);
      }
    }
    if (due.isNotEmpty) _remind(due);
    return next;
  }

  /// One notice for everything that is due: after a few days away, a notice
  /// for each task would keep covering the window.
  void _remind(List<NoteTask> tasks) {
    tasks.sort(compareTasks);
    final single = tasks.length == 1 ? tasks.single : null;
    AppNotifications.show(
      context,
      single != null
          ? '${context.tr('Task reminder')}: ${single.text}'
          : context.tr('{n} tasks are due: {names}', {
              'n': tasks.length,
              'names':
                  '${tasks.take(3).map((t) => t.text).join(', ')}'
                  '${tasks.length > 3 ? '…' : ''}',
            }),
      duration: const Duration(seconds: 12),
      actionLabel: context.tr('Open'),
      onAction: () => single != null
          ? ref.read(openNoteProvider.notifier).open(single.noteId)
          : ref.read(appPageProvider.notifier).show(AppPage.tasks),
    );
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
