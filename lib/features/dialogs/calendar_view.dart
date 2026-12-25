import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/calendar_sync.dart';
import '../../application/library_notifier.dart';
import '../../application/note_vault.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/window_frame.dart';
import '../../data/integrations/calendar_source.dart';
import '../../data/models/note.dart';
import '../../domain/note_tasks.dart';
import '../../domain/template_variables.dart' show formatLocalDate;
import '../settings/integrations_tab.dart';
import '../settings/settings_dialog.dart';
import 'dialogs.dart';
import 'task_dashboard.dart';
import '../../core/widgets/kit/text_menu.dart';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _days(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

class CalendarEntry {
  const CalendarEntry(
    this.note,
    this.task, {
    this.repeatPreview = false,
    this.occurrence,
  });
  final Note note;
  final NoteTask? task;
  final bool repeatPreview;
  final DateTime? occurrence;
}

/// Tasks and daily notes keyed by local calendar date.
({Map<DateTime, List<CalendarEntry>> tasks, Map<DateTime, Note> daily})
calendarMonth(Library lib, DateTime month, LibraryNotifier library) =>
    _calendarDays(
      lib,
      CalendarRange(
        DateTime(month.year, month.month),
        DateTime(month.year, month.month + 1),
      ),
      library,
    );

({Map<DateTime, List<CalendarEntry>> tasks, Map<DateTime, Note> daily})
_calendarDays(Library lib, CalendarRange range, LibraryNotifier library) {
  final tasks = <DateTime, List<CalendarEntry>>{};
  final daily = <DateTime, Note>{};
  for (final stored in lib.notes.values) {
    if (stored.trashed) continue;
    final note = library.readable(stored.id) ?? stored;
    final date = DateTime.tryParse(note.dailyDate ?? '');
    if (date != null && range.overlaps(_day(date), _day(date))) {
      daily[_day(date)] = note;
    }
    for (final task in noteTasks(note)) {
      final initial = task.due;
      if (initial == null) continue;
      var due = initial;
      // Jump close to the visible range for old daily, weekly and weekday tasks.
      final elapsed = DateTime.utc(
        range.start.year,
        range.start.month,
        range.start.day,
      ).difference(DateTime.utc(due.year, due.month, due.day)).inDays;
      final days = switch (task.repeat) {
        TaskRepeat.daily => math.max(0, elapsed - 1),
        TaskRepeat.weekly ||
        TaskRepeat.weekdays => math.max(0, (elapsed - 1) ~/ 7 * 7),
        _ => 0,
      };
      if (!task.done &&
          days > 0 &&
          !(task.repeat == TaskRepeat.weekdays &&
              due.weekday > DateTime.friday)) {
        due = DateTime(
          due.year,
          due.month,
          due.day + days,
          due.hour,
          due.minute,
          due.second,
        );
      }
      while (_day(due.toLocal()).isBefore(range.end)) {
        final date = _day(due.toLocal());
        if (!date.isBefore(range.start)) {
          tasks
              .putIfAbsent(date, () => [])
              .add(
                CalendarEntry(
                  note,
                  task,
                  repeatPreview: due != initial,
                  occurrence: due.toLocal(),
                ),
              );
        }
        if (task.repeat == null || task.done) break;
        due = task.repeat!.next(due);
      }
    }
  }
  return (tasks: tasks, daily: daily);
}

enum _Mode {
  month('Month'),
  week('Week'),
  agenda('Agenda');

  const _Mode(this.label);
  final String label;
}

class CalendarView extends ConsumerStatefulWidget {
  const CalendarView({super.key});

  @override
  ConsumerState<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<CalendarView> {
  DateTime _selected = _day(DateTime.now());
  _Mode _mode = _Mode.month;
  CalendarSync? _activeSync;
  @override
  void dispose() {
    _activeSync?.endNavigation();
    super.dispose();
  }

  void _open(String id) => ref.read(openNoteProvider.notifier).open(id);

  void _shift(int delta) {
    setState(() {
      if (_mode == _Mode.week) {
        _selected = _days(_selected, delta * 7);
      } else {
        final year = _selected.year;
        final month = _selected.month + delta;
        _selected = DateTime(
          year,
          month,
          math.min(_selected.day, DateTime(year, month + 1, 0).day),
        );
      }
    });
    ref.read(calendarSyncProvider).showDate(_selected);
  }

  void _settings() =>
      showSettingsDialog(context, initialTab: integrationsSettingsTab);

  void _toggle(CalendarEntry entry, bool done) {
    ref.read(persistenceProvider).flushEditors();
    final library = ref.read(libraryProvider.notifier);
    final note = library.readable(entry.note.id);
    if (note == null || entry.task == null) return;
    final (body, next) = completeTask(note, entry.task!, done);
    library.updateContent(note.id, body: body);
    if (next != null) {
      showToast(
        context,
        context.tr('Repeats: next on {date}', {
          'date': dueLabel(context, next),
        }),
      );
    }
  }

  DateTime _startOfWeek(DateTime date, int weekday) =>
      _days(date, -((date.weekday % 7 - weekday + 7) % 7));

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    // Tasks of a protected note leave the page when the note locks again.
    ref.watch(noteVaultProvider);
    ref.watch(todayProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final sync = ref.watch(calendarSyncProvider);
    _activeSync = sync;
    final locale = MaterialLocalizations.of(context);
    final firstWeekday = locale.firstDayOfWeekIndex;
    final today = _day(DateTime.now());
    final first = DateTime(_selected.year, _selected.month);
    final next = DateTime(first.year, first.month + 1);
    final start = switch (_mode) {
      _Mode.month => _startOfWeek(first, firstWeekday),
      _Mode.week => _startOfWeek(_selected, firstWeekday),
      _Mode.agenda => first,
    };
    final end = switch (_mode) {
      _Mode.month => _days(_startOfWeek(_days(next, -1), firstWeekday), 7),
      _Mode.week => _days(start, 7),
      _Mode.agenda => next,
    };
    final days = <DateTime>[
      for (var date = start; date.isBefore(end); date = _days(date, 1)) date,
    ];
    final data = _calendarDays(library, CalendarRange(start, end), notifier);
    final taskKeys = {
      for (final note in library.notes.values)
        if (!note.isLocked)
          for (final task in noteTasks(note))
            if (task.due != null) task.key,
    };
    final p = context.palette;
    final size = MediaQuery.sizeOf(context);
    // The window's own buttons take part of the header.
    final compact = size.width - WindowFrame.captionWidth < 800;
    // The day's list stays next to the grid for as long as both have room.
    final split = size.width >= 720;
    void select(DateTime date) {
      setState(() => _selected = date);
      sync.showDate(date);
    }

    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final errors = sync.errors;
        final events = [
          for (final event in sync.events)
            if (!taskKeys.contains(event.markbitTaskKey) &&
                CalendarRange(start, end).overlaps(event.start, event.end))
              event,
        ]..sort((a, b) => a.start.compareTo(b.start));
        final perDay = {
          for (final date in days)
            date: [
              for (final event in events)
                if (CalendarRange(
                  date,
                  _days(date, 1),
                ).overlaps(event.start, event.end))
                  event,
            ],
        };
        List<_Item> items(DateTime date) =>
            [
              if (data.daily[date] case final note?)
                _Item(note.displayTitle, date, _days(date, 1), true, p.info),
              for (final entry in data.tasks[date] ?? const <CalendarEntry>[])
                if (!entry.task!.done)
                  _Item(
                    entry.task!.text,
                    entry.occurrence!,
                    entry.occurrence!.add(const Duration(minutes: 30)),
                    false,
                    p.accent,
                  ),
              for (final event in perDay[date] ?? const <CalendarEvent>[])
                _Item(
                  _eventTitle(context, event),
                  event.start,
                  event.end,
                  event.allDay,
                  Color(event.color),
                ),
            ]..sort(
              (a, b) => a.allDay == b.allDay
                  ? a.start.compareTo(b.start)
                  : (a.allDay ? -1 : 1),
            );

        final sheet = switch (_mode) {
          _Mode.month => _MonthGrid(
            days: days,
            month: first.month,
            today: today,
            selected: _selected,
            onSelect: select,
            items: items,
          ),
          _Mode.week => _WeekGrid(
            days: days,
            today: today,
            selected: _selected,
            onSelect: select,
            items: items,
          ),
          _Mode.agenda => _Agenda(
            days: days,
            selected: _selected,
            items: items,
            onSelect: select,
          ),
        };
        final detail = _DayDetail(
          date: _selected,
          entries: [...?data.tasks[_selected]]
            ..sort((a, b) => a.occurrence!.compareTo(b.occurrence!)),
          events: perDay[_selected] ?? const [],
          daily: data.daily[_selected],
          onOpen: _open,
          onDaily: () => _open(notifier.dailyNoteFor(_selected).id),
          onToggle: _toggle,
        );
        final navigation = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIconButton(
              icon: LucideIcons.chevronLeft,
              tooltip: context.tr(
                _mode == _Mode.week ? 'Previous week' : 'Previous month',
              ),
              onPressed: () => _shift(-1),
            ),
            AppButton(
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.small,
              label: context.tr('Today'),
              onPressed: () => select(today),
            ),
            AppIconButton(
              icon: LucideIcons.chevronRight,
              tooltip: context.tr(
                _mode == _Mode.week ? 'Next week' : 'Next month',
              ),
              onPressed: () => _shift(1),
            ),
          ],
        );
        final modes = SegmentedControl<_Mode>(
          height: Density.controlSm,
          segments: [
            for (final mode in _Mode.values)
              Segment(value: mode, label: context.tr(mode.label)),
          ],
          selected: _mode,
          onChanged: (mode) => setState(() => _mode = mode),
        );
        final account = sync.account;
        final integration = sync.hasConnections
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(
                    message: account ?? context.tr('Calendar connected'),
                    child: AppPressable(
                      builder: (context, state) => SizedBox.square(
                        dimension: Density.controlSm,
                        child: Center(
                          child: AppFocusRing(
                            visible: state.focused,
                            radius: Rad.pill,
                            color: p.focusRing,
                            child: account == null || account.trim().isEmpty
                                ? Icon(
                                    LucideIcons.calendarCheck,
                                    size: Density.icon,
                                    color: p.iconSecondary,
                                  )
                                : CircleAvatar(
                                    radius: 12,
                                    backgroundColor: p.selection,
                                    foregroundColor: p.accentText,
                                    child: Text(
                                      account
                                          .trim()
                                          .characters
                                          .first
                                          .toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: Fs.caption,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      onTap: _settings,
                    ),
                  ),
                  const SizedBox(width: Sp.xs),
                  AppIconButton(
                    icon: LucideIcons.refreshCw,
                    tooltip: context.tr('Sync now'),
                    onPressed: sync.busy ? null : sync.syncNow,
                  ),
                ],
              )
            : AppButton(
                variant: AppButtonVariant.secondary,
                size: AppButtonSize.small,
                leadingIcon: LucideIcons.plug,
                label: context.tr('Connect calendar'),
                onPressed: _settings,
              );
        final options = SizedBox.square(
          dimension: Density.controlSm,
          child: PopupMenuButton<String>(
            borderRadius: BorderRadius.circular(Rad.md),
            tooltip: context.tr('Calendar options'),
            padding: EdgeInsets.zero,
            icon: Icon(
              LucideIcons.ellipsis,
              size: Density.icon,
              color: p.textMuted,
            ),
            onSelected: (value) {
              switch (value) {
                case 'export':
                  exportCalendarTasks(context, ref);
                case 'settings':
                  _settings();
                case 'sync':
                  sync.syncNow();
              }
            },
            itemBuilder: (_) => [
              AppMenuItem(
                value: 'export',
                child: Text(context.tr('Export tasks as .ics')),
              ),
              if (compact)
                AppMenuItem(
                  value: 'settings',
                  child: Text(context.tr('Integrations')),
                ),
              if (sync.hasConnections && (compact || size.width < 530))
                AppMenuItem(
                  value: 'sync',
                  enabled: !sync.busy,
                  child: Text(context.tr('Sync now')),
                ),
            ],
          ),
        );
        return AppDialog(
          title: locale.formatMonthYear(first),
          scrollable: false,
          bodyPadding: EdgeInsets.zero,
          headerActions: [
            if (!compact)
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    navigation,
                    const SizedBox(width: Sp.sm),
                    modes,
                    // Gives way first where labels are long.
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: integration,
                      ),
                    ),
                    const SizedBox(width: Sp.xs),
                    options,
                  ],
                ),
              ),
            if (compact) options,
          ],
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (compact)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.sm,
                    vertical: Sp.xs,
                  ),
                  child: Wrap(
                    spacing: Sp.sm,
                    runSpacing: Sp.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      navigation,
                      modes,
                      if (size.width >= 530) integration,
                    ],
                  ),
                ),
              if (errors.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 120),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
                    child: Column(
                      children: [
                        if (errors[CalendarSync.googleError]
                            case final message?)
                          CalendarIntegrationError(
                            message: message,
                            onRetry: sync.busy
                                ? null
                                : (sync.connected
                                      ? sync.syncGoogle
                                      : _settings),
                          ),
                        for (final kind in sync.accountKinds)
                          if (errors[kind.name] case final message?)
                            CalendarIntegrationError(
                              source: sync.accountFor(kind)?.label,
                              message: message,
                              onRetry: sync.busy
                                  ? null
                                  : () => sync.syncAccount(kind),
                            ),
                        for (final s in sync.subscriptions)
                          if (errors[s.id] case final message?)
                            CalendarIntegrationError(
                              source: s.name,
                              message: message,
                              onRetry: sync.busy
                                  ? null
                                  : () => sync.retrySubscription(s.id),
                            ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: !split
                    ? Column(
                        children: [
                          Expanded(flex: 3, child: sheet),
                          Divider(height: 1, color: p.border),
                          Expanded(flex: 2, child: detail),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: sheet),
                          VerticalDivider(width: 1, color: p.border),
                          SizedBox(width: compact ? 260 : 300, child: detail),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

bool _weekend(DateTime date) =>
    date.weekday == DateTime.saturday || date.weekday == DateTime.sunday;

/// "Mon", "Tue"… as written in the app's language.
class _Weekday extends StatelessWidget {
  const _Weekday(this.date);
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Text(
      formatLocalDate(date, 'EEE', Localizations.localeOf(context).toString()),
      maxLines: 1,
      overflow: TextOverflow.clip,
      softWrap: false,
      style: TextStyle(
        color: _weekend(date) ? p.textFaint : p.textMuted,
        fontSize: Fs.caption,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

class _Item {
  const _Item(this.title, this.start, this.end, this.allDay, this.color);
  final String title;
  final DateTime start, end;
  final bool allDay;
  final Color color;
}

String _eventTitle(BuildContext context, CalendarEvent e) =>
    e.title.isEmpty ? context.tr('Untitled event') : e.title;

String _time(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

class _Pill extends StatelessWidget {
  const _Pill(this.item, {this.time, this.timed = false});

  final _Item item;
  final String? time;
  final bool timed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tint = item.color.withValues(alpha: p.isDark ? .18 : .12);
    return Tooltip(
      message: [item.title, ?time].join('\n'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Rad.xs),
        child: ColoredBox(
          color: timed ? Color.alphaBlend(tint, p.bgPrimary) : tint,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 3, child: ColoredBox(color: item.color)),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: Sp.xs,
                    vertical: timed ? 2 : 0,
                  ),
                  child: LayoutBuilder(
                    builder: (context, limits) {
                      final lineHeight = MediaQuery.textScalerOf(
                        context,
                      ).scale(13.5);
                      // Narrow overlap columns would break words letter by
                      // letter; keep one ellipsised line (tooltip has the rest).
                      final narrow = limits.maxWidth < 56;
                      if (limits.maxWidth < 18) return const SizedBox.shrink();
                      final lines = timed && !narrow
                          ? math.max(
                              1,
                              ((limits.maxHeight -
                                          (time == null ? 0 : lineHeight)) /
                                      lineHeight)
                                  .floor(),
                            )
                          : 1;
                      final title = Text(
                        item.title,
                        maxLines: math.min(3, lines),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.text,
                          fontSize: 11.5,
                          height: 1.15,
                        ),
                      );
                      if (time == null ||
                          narrow ||
                          limits.maxHeight <
                              MediaQuery.textScalerOf(context).scale(26)) {
                        return Align(
                          alignment: timed
                              ? Alignment.topLeft
                              : Alignment.centerLeft,
                          child: title,
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          Text(
                            time!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 10,
                              height: 1.15,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateBadge extends StatelessWidget {
  const _DateBadge(this.date, {required this.today, this.faint = false});
  final DateTime date, today;
  final bool faint;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: date == today ? p.accent : null,
      ),
      child: Text(
        '${date.day}',
        style: TextStyle(
          color: date == today ? p.onAccent : (faint ? p.textFaint : p.text),
          fontSize: Fs.caption,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.days,
    required this.month,
    required this.today,
    required this.selected,
    required this.onSelect,
    required this.items,
  });

  final List<DateTime> days;
  final int month;
  final DateTime today, selected;
  final ValueChanged<DateTime> onSelect;
  final List<_Item> Function(DateTime) items;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: Density.row,
          child: Row(
            children: [
              for (final date in days.take(7))
                Expanded(child: Center(child: _Weekday(date))),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final weeks = days.length ~/ 7;
              // Keep all weeks visible on short windows. A day with too
              // little space for a title still shows its event colours.
              final height = math.max(32.0, constraints.maxHeight / weeks);
              return ListView.builder(
                padding: EdgeInsets.zero,
                itemExtent: height,
                itemCount: weeks,
                itemBuilder: (context, row) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var col = 0; col < 7; col++)
                        Expanded(
                          child: _cell(
                            context,
                            days[row * 7 + col],
                            col,
                            height,
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _cell(BuildContext context, DateTime date, int col, double height) {
    final p = context.palette;
    final entries = items(date);
    final compact = height < 60;
    final rows = math.max(1, ((height - 36) / 20).floor());
    final shown = entries.length > rows ? rows - 1 : entries.length;
    return AppPressable(
      onTap: () => onSelect(date),
      selected: date == selected,
      semanticLabel: MaterialLocalizations.of(context).formatFullDate(date),
      builder: (context, state) => Container(
        key: ValueKey('month-day-${date.year}-${date.month}-${date.day}'),
        padding: compact ? EdgeInsets.zero : const EdgeInsets.all(Sp.xs),
        decoration: BoxDecoration(
          color: date == selected
              ? p.selection
              : state.hover || state.focused
              ? p.hover
              : _weekend(date)
              ? p.weekend
              : null,
          border: Border(
            top: BorderSide(color: p.border),
            left: col == 0 ? BorderSide.none : BorderSide(color: p.border),
          ),
        ),
        child: compact
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _DateBadge(date, today: today, faint: date.month != month),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 4,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 2,
                      children: [
                        for (final entry in entries.take(3))
                          Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: entry.color,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DateBadge(date, today: today, faint: date.month != month),
                  const SizedBox(height: Sp.xs),
                  for (final entry in entries.take(shown))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: SizedBox(
                        height: 18,
                        width: double.infinity,
                        child: _Pill(entry),
                      ),
                    ),
                  if (entries.length > shown)
                    Text(
                      context.tr('+{n} more', {'n': entries.length - shown}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textMuted, fontSize: Fs.micro),
                    ),
                ],
              ),
      ),
    );
  }
}

class _WeekGrid extends StatefulWidget {
  const _WeekGrid({
    required this.days,
    required this.today,
    required this.selected,
    required this.onSelect,
    required this.items,
  });
  final List<DateTime> days;
  final DateTime today, selected;
  final ValueChanged<DateTime> onSelect;
  final List<_Item> Function(DateTime) items;

  @override
  State<_WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<_WeekGrid> {
  static const _hour = 48.0;
  static const _gutter = 62.0;
  final _scroll = ScrollController(initialScrollOffset: 8 * _hour);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final locale = MaterialLocalizations.of(context);
    final allDay = {
      for (final d in widget.days)
        d: widget.items(d).where((e) => e.allDay).toList(),
    };
    final slots = allDay.values.fold(
      1,
      (n, events) => math.max(n, math.min(3, events.length)),
    );
    return Column(
      children: [
        SizedBox(
          height: Density.rowLg,
          child: Row(
            children: [
              const SizedBox(width: _gutter),
              for (final date in widget.days)
                Expanded(
                  child: InkWell(
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    onTap: () => widget.onSelect(date),
                    child: ColoredBox(
                      color: date == widget.selected
                          ? p.selection
                          : _weekend(date)
                          ? p.weekend
                          : Colors.transparent,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(child: _Weekday(date)),
                          const SizedBox(width: Sp.xs),
                          _DateBadge(date, today: widget.today),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        SizedBox(
          height: slots * 20.0 + Sp.sm,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _gutter,
                child: Center(
                  child: Text(
                    context.tr('All day'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textMuted, fontSize: Fs.micro),
                  ),
                ),
              ),
              for (final date in widget.days)
                Expanded(
                  child: InkWell(
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    onTap: () => widget.onSelect(date),
                    child: Container(
                      decoration: BoxDecoration(
                        color: date == widget.selected
                            ? p.selection
                            : _weekend(date)
                            ? p.weekend
                            : null,
                        border: Border(left: BorderSide(color: p.border)),
                      ),
                      padding: const EdgeInsets.all(Sp.xs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final entry in allDay[date]!.take(
                            allDay[date]!.length > 3 ? 2 : 3,
                          ))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: SizedBox(height: 18, child: _Pill(entry)),
                            ),
                          if (allDay[date]!.length > 3)
                            Text(
                              context.tr('+{n} more', {
                                'n': allDay[date]!.length - 2,
                              }),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: Fs.micro,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              child: SizedBox(
                height: 24 * _hour,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: _gutter,
                      child: Column(
                        children: [
                          for (var i = 0; i < 24; i++)
                            SizedBox(
                              height: _hour,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: Text(
                                  locale.formatTimeOfDay(
                                    TimeOfDay(hour: i, minute: 0),
                                    alwaysUse24HourFormat:
                                        MediaQuery.alwaysUse24HourFormatOf(
                                          context,
                                        ),
                                  ),
                                  style: TextStyle(
                                    color: p.textFaint,
                                    fontSize: Fs.micro,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    for (final date in widget.days)
                      Expanded(child: _hours(context, date)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _hours(BuildContext context, DateTime date) {
    final p = context.palette;
    final next = _days(date, 1);
    double minute(DateTime time) {
      if (time.isBefore(date)) return 0;
      if (!time.isBefore(next)) return 1440;
      return time.hour * 60 + time.minute + time.second / 60;
    }

    final blocks = [
      for (final item in widget.items(date).where((e) => !e.allDay))
        (
          item: item,
          from: math.min(1420.0, minute(item.start)),
          to: minute(item.end),
        ),
    ]..sort((a, b) => a.from.compareTo(b.from));
    return InkWell(
      mouseCursor: WidgetStateMouseCursor.clickable,
      onTap: () => widget.onSelect(date),
      child: LayoutBuilder(
        builder: (context, limits) {
          final lanes = <double>[];
          final positions =
              <({int lane, int group, double from, double to, _Item item})>[];
          final widths = <int>[];
          var group = 0;
          for (final block in blocks) {
            final from = block.from;
            final to = math.max(from + 20, block.to);
            if (lanes.isNotEmpty && lanes.every((end) => end <= from)) {
              widths.add(lanes.length);
              group++;
              lanes.clear();
            }
            var lane = lanes.indexWhere((end) => end <= from);
            if (lane < 0) {
              lane = lanes.length;
              lanes.add(to);
            } else {
              lanes[lane] = to;
            }
            positions.add((
              lane: lane,
              group: group,
              from: from,
              to: to,
              item: block.item,
            ));
          }
          widths.add(math.max(1, lanes.length));
          final usableWidth = math.max(0.0, limits.maxWidth - Sp.sm);
          final locale = MaterialLocalizations.of(context);
          final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
          // Draw later lanes above earlier lanes so each overlap retains a
          // visible left edge and a readable title area.
          positions.sort((a, b) => a.lane.compareTo(b.lane));
          Widget eventBlock(
            ({int lane, int group, double from, double to, _Item item})
            position,
          ) {
            // Overlapping events share the day column side by side (like
            // Google Calendar) so no block hides another's title.
            final count = widths[position.group];
            const gap = 2.0;
            final width = (usableWidth - gap * (count - 1)) / count;
            final step = width + gap;
            return Positioned(
              top: position.from * _hour / 60,
              height: (position.to - position.from) * _hour / 60 - 1,
              left: Sp.xs + position.lane * step,
              width: width,
              child: _Pill(
                position.item,
                timed: true,
                time: locale.formatTimeOfDay(
                  TimeOfDay.fromDateTime(position.item.start),
                  alwaysUse24HourFormat: use24Hour,
                ),
              ),
            );
          }

          return Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < 24; i++)
                    Container(
                      height: _hour,
                      decoration: BoxDecoration(
                        color: date == widget.selected
                            ? p.accent.withValues(alpha: p.isDark ? .07 : .045)
                            : null,
                        border: Border(
                          left: BorderSide(color: p.border),
                          bottom: BorderSide(color: p.border),
                        ),
                      ),
                    ),
                ],
              ),
              if (usableWidth >= 16)
                for (final position in positions) eventBlock(position),
            ],
          );
        },
      ),
    );
  }
}

class _Agenda extends StatelessWidget {
  const _Agenda({
    required this.days,
    required this.selected,
    required this.items,
    required this.onSelect,
  });
  final List<DateTime> days;
  final DateTime selected;
  final List<_Item> Function(DateTime) items;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final locale = MaterialLocalizations.of(context);
    final populated = [
      for (final d in days)
        if (items(d).isNotEmpty) d,
    ];
    return ListView(
      padding: const EdgeInsets.all(Sp.lg),
      children: [
        if (populated.isEmpty)
          Text(
            context.tr('Nothing scheduled this month.'),
            style: TextStyle(color: p.textMuted, fontSize: Fs.small),
          ),
        for (final date in populated) ...[
          Padding(
            padding: const EdgeInsets.only(top: Sp.sm, bottom: Sp.xs),
            child: Text(
              locale.formatFullDate(date),
              style: TextStyle(
                color: p.textMuted,
                fontWeight: FontWeight.w600,
                fontSize: Fs.caption,
              ),
            ),
          ),
          for (final item in items(date))
            InkWell(
              mouseCursor: WidgetStateMouseCursor.clickable,
              onTap: () => onSelect(date),
              borderRadius: BorderRadius.circular(Rad.md),
              child: Container(
                height: Density.rowLg,
                decoration: BoxDecoration(
                  color: date == selected ? p.selection : null,
                  borderRadius: BorderRadius.circular(Rad.md),
                ),
                padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        item.allDay
                            ? context.tr('All day')
                            : _time(
                                context,
                                item.start.isBefore(date) ? date : item.start,
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: Fs.caption,
                        ),
                      ),
                    ),
                    Expanded(child: SizedBox(height: 22, child: _Pill(item))),
                  ],
                ),
              ),
            ),
          Divider(height: Sp.xl, color: p.border),
        ],
      ],
    );
  }
}

class _DayDetail extends StatelessWidget {
  const _DayDetail({
    required this.date,
    required this.entries,
    required this.events,
    required this.daily,
    required this.onOpen,
    required this.onDaily,
    required this.onToggle,
  });

  final DateTime date;
  final List<CalendarEntry> entries;
  final List<CalendarEvent> events;
  final Note? daily;
  final ValueChanged<String> onOpen;
  final VoidCallback onDaily;
  final void Function(CalendarEntry entry, bool done) onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: const EdgeInsets.all(Sp.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MaterialLocalizations.of(context).formatFullDate(date),
                style: TextStyle(
                  color: p.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Sp.md),
              AppButton.secondary(
                label: context.tr(
                  daily == null ? 'Create daily note' : 'Open daily note',
                ),
                leadingIcon: LucideIcons.calendarDays,
                size: AppButtonSize.small,
                onPressed: daily == null ? onDaily : () => onOpen(daily!.id),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        _DetailSection(
          title: 'Tasks',
          empty: 'Nothing due this day',
          children: [
            for (final entry in entries)
              InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                onTap: () => onOpen(entry.note.id),
                borderRadius: BorderRadius.circular(Rad.md),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Sp.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: AppCheckbox(
                          value: entry.task!.done,
                          semanticLabel: entry.task!.text,
                          onChanged: entry.repeatPreview
                              ? null
                              : (value) => onToggle(entry, value ?? false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.task!.text,
                              style: TextStyle(
                                color: entry.task!.done ? p.textMuted : p.text,
                                decoration: entry.task!.done
                                    ? TextDecoration.lineThrough
                                    : null,
                                fontSize: Fs.small,
                              ),
                            ),
                            Text(
                              [
                                entry.note.displayTitle,
                                if (entry.task!.repeat != null)
                                  context.tr(entry.task!.repeat!.label),
                              ].join(' · '),
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: Fs.caption,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (entry.task!.priority != TaskPriority.none)
                        Icon(
                          LucideIcons.flag,
                          size: Density.iconSm,
                          color: priorityColor(entry.task!.priority, p),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        Divider(height: 1, color: p.border),
        _DetailSection(
          title: 'Events',
          empty: 'No events this day.',
          children: [
            for (final event in events)
              InkWell(
                mouseCursor: WidgetStateMouseCursor.clickable,
                onTap: () => _openEvent(context, event),
                borderRadius: BorderRadius.circular(Rad.md),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Sp.sm),
                  child: Row(
                    children: [
                      Container(
                        width: Sp.sm,
                        height: Sp.sm,
                        decoration: BoxDecoration(
                          color: Color(event.color),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: Sp.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _eventTitle(context, event),
                              style: TextStyle(
                                color: p.text,
                                fontSize: Fs.small,
                              ),
                            ),
                            Text(
                              event.source,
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
                      const SizedBox(width: Sp.sm),
                      Text(
                        event.allDay
                            ? context.tr('All day')
                            : _time(context, event.start),
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: Fs.caption,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  void _openEvent(BuildContext context, CalendarEvent event) {
    final locale = MaterialLocalizations.of(context);
    final from = locale.formatFullDate(event.start);
    final allDayEnd = _days(event.end, -1);
    final end = locale.formatFullDate(event.allDay ? allDayEnd : event.end);
    final timing = event.allDay
        ? '$from${from == end ? '' : ' – $end'} · ${context.tr('All day')}'
        : '$from, ${_time(context, event.start)} – ${from == end ? '' : '$end, '}${_time(context, event.end)}';
    showAppDialog<void>(
      context: context,
      builder: (_) => AppDialog(
        title: _eventTitle(context, event),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(timing),
            Text(event.source),
            if (event.location.isNotEmpty) ...[
              const SizedBox(height: Sp.md),
              Text(event.location),
            ],
            if (event.description.isNotEmpty) ...[
              const SizedBox(height: Sp.md),
              SelectableText(contextMenuBuilder: fieldMenu, event.description),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.title,
    required this.empty,
    required this.children,
  });
  final String title, empty;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.all(Sp.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(title),
            style: TextStyle(
              color: p.text,
              fontSize: Fs.small,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Sp.sm),
          if (children.isEmpty)
            Text(
              context.tr(empty),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ...children,
        ],
      ),
    );
  }
}
