// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/actions.dart';
import '../../application/calendar_sync.dart';
import '../../application/library_notifier.dart';
import '../../application/note_vault.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/ids.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/segmented_control.dart';
import '../../data/integrations/calendar_source.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../../domain/note_tasks.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/task_meta.dart';
import '../dialogs/task_row.dart';
import '../notelist/note_link_row.dart';
import '../settings/settings_dialog.dart';

/// The start page: what is due, today's events and note, and the way back
/// to the notes used last.
class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode(debugLabel: 'today-quick-add');
  bool _asTask = false;

  /// Tasks ticked on this page stay in the list, so a wrong click can be
  /// taken back.
  final _recentlyDone = <String>{};

  /// Rows shown here at most; the rest is on the Tasks page.
  static const _maxTasks = 20;

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _add(String value) {
    final text = checklistLabel(value);
    if (text.isEmpty) return;
    ref.read(persistenceProvider).flushEditors();
    final library = ref.read(libraryProvider.notifier);
    final daily = library.dailyNote();
    final body = _asTask
        ? addChecklistTask(daily, text, id: newId(), due: dayOf(DateTime.now()))
        : appendParagraph(daily, value);
    if (body == null) {
      showToast(context, context.tr('Today’s note cannot be edited here.'));
      return;
    }
    library.updateContent(daily.id, body: body);
    setState(_input.clear);
    _inputFocus.requestFocus();
  }

  void _openNote(String id) => ref.read(openNoteProvider.notifier).open(id);

  void _openDaily() {
    final note = ref.read(libraryProvider.notifier).dailyNote();
    _openNote(note.id);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    // Tasks of a protected note leave the page when the note locks again.
    ref.watch(noteVaultProvider);
    ref.watch(todayProvider);
    final now = DateTime.now();
    final sync = ref.watch(calendarSyncProvider);
    final notes = library.notes.values.where((n) => !n.trashed);
    final tasks = [
      for (final note in notes)
        for (final task in noteTasks(
          ref.read(libraryProvider.notifier).readable(note.id) ?? note,
        ))
          if (task.text.isNotEmpty &&
              (dueByToday(task, now) ||
                  task.done && _recentlyDone.contains(task.key)))
            task,
    ]..sort(compareTasks);
    final date = dayOf(now).toIso8601String().substring(0, 10);
    final daily = notes.where((n) => n.dailyDate == date).firstOrNull;
    final pinned = notes.where((n) => n.pinned).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    var recent = [
      for (final id in ref.watch(recentNotesProvider))
        if (library.notes[id] case final note? when !note.trashed) note,
    ];
    if (recent.isEmpty) {
      recent = notes.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }

    return AppDialog(
      icon: LucideIcons.sun,
      title: context.tr('Today'),
      caption: MaterialLocalizations.of(context).formatFullDate(now),
      pageWidth: 1080,
      headerActions: [
        if (MediaQuery.sizeOf(context).width >= 600)
          OutlinedButton.icon(
            key: const ValueKey('today-daily-note'),
            onPressed: _openDaily,
            icon: const Icon(LucideIcons.calendarDays, size: Density.icon),
            label: Text(context.tr('Daily note')),
          )
        else
          AppIconButton(
            key: const ValueKey('today-daily-note'),
            icon: LucideIcons.calendarDays,
            tooltip: context.tr('Daily note'),
            onPressed: _openDaily,
          ),
        PageAction(
          icon: LucideIcons.squarePen,
          label: context.tr('New note'),
          onPressed: () =>
              createNoteInContext(ProviderScope.containerOf(context)),
        ),
      ],
      content: LayoutBuilder(
        builder: (context, constraints) {
          final main = [
            _quickAdd(context),
            _tasks(context, library, tasks, now),
            _daily(context, daily),
          ];
          final side = [
            _events(context, sync, now),
            if (pinned.isNotEmpty)
              _noteList(context, 'Pinned', LucideIcons.pin, pinned.take(5)),
            if (recent.isNotEmpty)
              _noteList(
                context,
                'Recently opened',
                LucideIcons.history,
                recent.take(6),
              ),
          ];
          Widget column(List<Widget> children) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Sp.lg,
            children: children,
          );
          if (constraints.maxWidth < 760) return column([...main, ...side]);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: Sp.lg,
            children: [
              Expanded(flex: 8, child: column(main)),
              Expanded(flex: 5, child: column(side)),
            ],
          );
        },
      ),
    );
  }

  Widget _quickAdd(BuildContext context) => Row(
    spacing: Sp.sm,
    children: [
      Expanded(
        child: AppSearchField(
          fieldKey: const ValueKey('today-quick-add'),
          icon: LucideIcons.plus,
          controller: _input,
          focusNode: _inputFocus,
          onChanged: (_) => setState(() {}),
          onSubmitted: _add,
          hint: context.tr(
            _asTask ? 'Add a task for today' : 'Write to today’s note',
          ),
          trailing: _input.text.trim().isEmpty
              ? null
              : AppIconButton(
                  icon: LucideIcons.cornerDownLeft,
                  tooltip: context.tr('Add'),
                  onPressed: () => _add(_input.text),
                ),
        ),
      ),
      SegmentedControl<bool>(
        selected: _asTask,
        onChanged: (value) {
          setState(() => _asTask = value);
          _inputFocus.requestFocus();
        },
        segments: [
          Segment(value: false, label: context.tr('Note')),
          Segment(value: true, label: context.tr('Task')),
        ],
      ),
    ],
  );

  Widget _tasks(
    BuildContext context,
    Library library,
    List<NoteTask> tasks,
    DateTime now,
  ) {
    final overdue = tasks.where((t) => taskOverdue(t, now)).length;
    void showAll() => ref.read(appPageProvider.notifier).show(AppPage.tasks);
    return _Panel(
      icon: LucideIcons.listChecks,
      title: context.tr('Tasks'),
      note: overdue == 0 ? null : context.tr('{n} overdue', {'n': overdue}),
      alert: overdue > 0,
      actionLabel: context.tr('All tasks'),
      onAction: showAll,
      child: tasks.isEmpty
          ? _Quiet(context.tr('Nothing is due today.'))
          : Column(
              children: [
                for (final task in tasks.take(_maxTasks))
                  TaskRow(
                    key: ValueKey(task.key),
                    task: task,
                    note: library.notes[task.noteId]!,
                    now: now,
                    onDone: (done) {
                      setState(
                        () => done
                            ? _recentlyDone.add(task.key)
                            : _recentlyDone.remove(task.key),
                      );
                      setTaskDone(context, ref, task, done);
                    },
                  ),
                if (tasks.length > _maxTasks)
                  _PanelAction(
                    context.tr('and {n} more', {'n': tasks.length - _maxTasks}),
                    showAll,
                  ),
              ],
            ),
    );
  }

  Widget _daily(BuildContext context, Note? note) {
    final p = context.palette;
    final text = note == null || note.isLocked
        ? ''
        : makeSnippet(
            note.body,
            max: 400,
            title: note.displayTitle,
            headings: false,
          );
    return _Panel(
      icon: LucideIcons.calendarDays,
      title: context.tr('Daily note'),
      actionLabel: context.tr(note == null ? 'Create' : 'Open'),
      onAction: _openDaily,
      child: text.isEmpty
          ? _Quiet(context.tr('Nothing written today yet.'))
          : AppPressable(
              onTap: _openDaily,
              builder: (context, state) => Padding(
                padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.md, Sp.sm),
                child: Text(
                  text,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: state.hover ? p.text : p.textMuted,
                    fontSize: Fs.small,
                    height: 1.5,
                  ),
                ),
              ),
            ),
    );
  }

  Widget _events(BuildContext context, CalendarSync sync, DateTime now) {
    final start = dayOf(now);
    final range = CalendarRange(
      start,
      DateTime(now.year, now.month, now.day + 1),
    );
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        // Tasks exported to the calendar are already in the task list.
        final events = [
          for (final event in sync.events)
            if (event.markbitTaskKey == null &&
                range.overlaps(event.start, event.end))
              event,
        ]..sort((a, b) => a.start.compareTo(b.start));
        return _Panel(
          icon: LucideIcons.calendar,
          title: context.tr('Calendar'),
          actionLabel: context.tr('Open'),
          onAction: () =>
              ref.read(appPageProvider.notifier).show(AppPage.calendar),
          child: events.isNotEmpty
              ? Column(
                  children: [
                    for (final event in events) _EventRow(event, start),
                  ],
                )
              : sync.hasConnections || sync.subscriptions.isNotEmpty
              ? _Quiet(context.tr('No events today.'))
              : _Quiet(
                  context.tr('No calendar is connected.'),
                  actionLabel: context.tr('Connect calendar'),
                  onAction: () => showSettingsDialog(
                    context,
                    initialTab: integrationsSettingsTab,
                  ),
                ),
        );
      },
    );
  }

  Widget _noteList(
    BuildContext context,
    String title,
    IconData icon,
    Iterable<Note> notes,
  ) => _Panel(
    icon: icon,
    title: context.tr(title),
    child: Column(
      children: [
        for (final note in notes)
          NoteLinkRow(
            key: ValueKey('today-$title-${note.id}'),
            note: note,
            onTap: () => _openNote(note.id),
          ),
      ],
    ),
  );
}

/// A titled box on the page.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.icon,
    required this.title,
    required this.child,
    this.note,
    this.alert = false,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? note;

  /// Shows [note] as something to look at first.
  final bool alert;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(Sp.xs),
      decoration: BoxDecoration(
        color: p.editorBg,
        borderRadius: BorderRadius.circular(Rad.lg),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.xs, Sp.xs),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Density.controlSm),
              child: Row(
                children: [
                  Icon(icon, size: Density.icon, color: p.textMuted),
                  const SizedBox(width: Sp.sm),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontSize: Fs.small,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (note case final note?) ...[
                          const SizedBox(width: Sp.sm),
                          Text(
                            note,
                            style: TextStyle(
                              color: alert ? p.dangerText : p.textMuted,
                              fontSize: Fs.caption,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onAction != null) _PanelAction(actionLabel!, onAction!),
                ],
              ),
            ),
          ),
          child,
          const SizedBox(height: Sp.xs),
        ],
      ),
    );
  }
}

class _PanelAction extends StatelessWidget {
  const _PanelAction(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      builder: (context, state) => AppFocusRing(
        visible: state.focused,
        radius: Rad.sm,
        color: p.focusRing,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.sm,
            vertical: Sp.xs,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: state.hover ? p.text : p.accentText,
              fontSize: Fs.caption,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// What a panel says when it has nothing to list.
class _Quiet extends StatelessWidget {
  const _Quiet(this.message, {this.actionLabel, this.onAction});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.xs, Sp.sm),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          message,
          style: TextStyle(
            color: context.palette.textMuted,
            fontSize: Fs.small,
          ),
        ),
        if (onAction != null) _PanelAction(actionLabel!, onAction!),
      ],
    ),
  );
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.event, this.day);

  final CalendarEvent event;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final locale = MaterialLocalizations.of(context);
    final time = event.allDay || event.start.isBefore(day)
        ? context.tr('All day')
        : locale.formatTimeOfDay(
            TimeOfDay.fromDateTime(event.start),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.textMuted,
                fontSize: Fs.caption,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Text(
              event.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.text, fontSize: Fs.small),
            ),
          ),
        ],
      ),
    );
  }
}
