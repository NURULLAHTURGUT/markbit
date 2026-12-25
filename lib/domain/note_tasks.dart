import '../data/models/note.dart';
import 'markdown_utils.dart' show splitSegments, TextSegment;

enum TaskPriority {
  none('No priority'),
  low('Low'),
  medium('Medium'),
  high('High');

  const TaskPriority(this.label);
  final String label;

  static TaskPriority parse(String? v) =>
      TaskPriority.values.where((p) => p.name == v).firstOrNull ??
      TaskPriority.none;
}

/// How a task repeats once it is completed.
enum TaskRepeat {
  daily('Every day'),
  weekdays('Every weekday'),
  weekly('Every week'),
  monthly('Every month'),
  yearly('Every year');

  const TaskRepeat(this.label);
  final String label;

  static TaskRepeat? parse(String? v) =>
      TaskRepeat.values.where((r) => r.name == v).firstOrNull;

  /// The occurrence after [from].
  DateTime next(DateTime from) {
    switch (this) {
      case daily:
        return from.add(const Duration(days: 1));
      case weekdays:
        var d = from.add(const Duration(days: 1));
        while (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
          d = d.add(const Duration(days: 1));
        }
        return d;
      case weekly:
        return from.add(const Duration(days: 7));
      case monthly:
        return _addMonths(from, 1);
      case yearly:
        return _addMonths(from, 12);
    }
  }

  static DateTime _addMonths(DateTime d, int months) {
    final total = d.month - 1 + months;
    final year = d.year + total ~/ 12;
    final month = total % 12 + 1;
    final last = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, d.day > last ? last : d.day, d.hour, d.minute);
  }
}

class NoteTask {
  const NoteTask(
    this.noteId,
    this.line,
    this.text,
    this.done,
    this.id,
    this.due, {
    this.priority = TaskPriority.none,
    this.repeat,
  });
  final String noteId, text;
  final int line;
  final bool done;
  final String? id;
  final DateTime? due;
  final TaskPriority priority;
  final TaskRepeat? repeat;
  String get key => '$noteId:${id ?? line}';

  /// Its date, priority and repeat rule; the id is empty while the task has
  /// none of them.
  TaskMeta get meta =>
      TaskMeta(id ?? '', due: due, priority: priority, repeat: repeat);
}

/// Whether [task] is open and due before the end of today, overdue included.
bool dueByToday(NoteTask task, DateTime now) =>
    !task.done &&
    task.due?.isBefore(DateTime(now.year, now.month, now.day + 1)) == true;

final _taskLine = RegExp(r'^\s*(?:[-*+]|\d+[.)]) \[([ xX])\]\s+(.*)$');
final _meta = RegExp(r'\s*<!-- task:([\w-]+)((?: [a-z]+:[^ ]+)*) -->');
final _metaTag = RegExp(r'<!-- task:.*? -->');

/// Fields stored in a task's `<!-- task:… -->` comment.
Map<String, String> _fields(String raw) => {
  for (final part in raw.trim().split(' '))
    if (part.contains(':'))
      part.substring(0, part.indexOf(':')): part.substring(
        part.indexOf(':') + 1,
      ),
};

/// The date, priority and repeat rule a task keeps in its hidden comment.
class TaskMeta {
  const TaskMeta(
    this.id, {
    this.due,
    this.priority = TaskPriority.none,
    this.repeat,
  });

  final String id;
  final DateTime? due;
  final TaskPriority priority;
  final TaskRepeat? repeat;

  /// Reads the first task comment in [source].
  static TaskMeta? parse(String source) {
    final match = _meta.firstMatch(source);
    if (match == null) return null;
    final fields = _fields(match[2]!);
    return TaskMeta(
      match[1]!,
      due: DateTime.tryParse(fields['due'] ?? ''),
      priority: TaskPriority.parse(fields['prio']),
      repeat: TaskRepeat.parse(fields['repeat']),
    );
  }

  bool get isEmpty =>
      due == null && priority == TaskPriority.none && repeat == null;

  TaskMeta withId(String id) =>
      TaskMeta(id, due: due, priority: priority, repeat: repeat);
  TaskMeta withDue(DateTime? due) =>
      TaskMeta(id, due: due, priority: priority, repeat: repeat);
  TaskMeta withPriority(TaskPriority priority) =>
      TaskMeta(id, due: due, priority: priority, repeat: repeat);
  TaskMeta withRepeat(TaskRepeat? repeat) =>
      TaskMeta(id, due: due, priority: priority, repeat: repeat);

  /// The comment stored in the note; empty when nothing is set.
  String get comment => _metaComment(id, due, priority, repeat).trimLeft();
}

/// The visible text of a checklist item and its task comment (empty when
/// it has none).
(String, String) splitTaskComment(String text) {
  final match = _meta.firstMatch(text);
  if (match == null) return (text, '');
  return (text.replaceRange(match.start, match.end, ''), match[0]!.trimLeft());
}

/// Tasks already parsed, per note version. Notes are immutable, so a parse
/// stays valid until the note is replaced; the dashboard, calendar and
/// reminders then share it instead of re-reading every body.
final _parsed = Expando<List<NoteTask>>('note tasks');

/// The tasks in [note]'s checklists (read-only list).
List<NoteTask> noteTasks(Note note) =>
    _parsed[note] ??= List.unmodifiable(_parseTasks(note));

Iterable<(int, String)> _proseLines(String body) sync* {
  if (!body.contains('```') && !body.contains('~~~')) {
    yield* body.split('\n').indexed;
    return;
  }
  for (final segment in splitSegments(body).whereType<TextSegment>()) {
    for (final (i, line) in segment.text.split('\n').indexed) {
      yield (segment.startLine + i, line);
    }
  }
}

List<NoteTask> _parseTasks(Note note) {
  if (note.trashed || note.kind != NoteKind.markdown) return const [];
  final tasks = <NoteTask>[];
  final ids = <String>{};
  for (final (i, line) in _proseLines(note.body)) {
    final m = _taskLine.firstMatch(
      line.endsWith('\r') ? line.substring(0, line.length - 1) : line,
    );
    if (m == null) continue;
    final meta = _meta.firstMatch(m[2]!);
    final fields = meta == null ? const <String, String>{} : _fields(meta[2]!);
    tasks.add(
      NoteTask(
        note.id,
        i,
        m[2]!.replaceAll(_metaTag, '').trim(),
        m[1]!.toLowerCase() == 'x',
        // Of tasks that share an id (a line copied by hand) only the first
        // owns it; the others get one with their next change.
        meta != null && ids.add(meta[1]!) ? meta[1] : null,
        DateTime.tryParse(fields['due'] ?? ''),
        priority: TaskPriority.parse(fields['prio']),
        repeat: TaskRepeat.parse(fields['repeat']),
      ),
    );
  }
  return tasks;
}

String _metaComment(
  String id,
  DateTime? due,
  TaskPriority priority,
  TaskRepeat? repeat,
) {
  if (due == null && priority == TaskPriority.none && repeat == null) {
    return '';
  }
  return ' <!-- task:$id'
      '${due == null ? '' : ' due:${due.toIso8601String()}'}'
      '${priority == TaskPriority.none ? '' : ' prio:${priority.name}'}'
      '${repeat == null ? '' : ' repeat:${repeat.name}'}'
      ' -->';
}

/// [text] on its way into [body]: tasks whose id is taken there, or used
/// twice in the text itself, get one from [newId].
String renewTaskIds(String text, String body, String Function() newId) {
  if (!_meta.hasMatch(text)) return text;
  final used = {for (final match in _meta.allMatches(body)) match[1]!};
  return text.replaceAllMapped(
    _meta,
    (match) => used.add(match[1]!)
        ? match[0]!
        : match[0]!.replaceFirst('task:${match[1]}', 'task:${newId()}'),
  );
}

String checklistLabel(String text) =>
    text.replaceAll(RegExp(r'[\r\n]+'), ' ').replaceAll(_metaTag, '').trim();

/// Adds one checklist row, keeping the original note text intact. When a
/// daily template still has its empty checkbox, fill that slot first.
String? addChecklistTask(
  Note note,
  String text, {
  required String id,
  DateTime? due,
  TaskPriority priority = TaskPriority.none,
}) {
  if (note.isLocked || note.trashed || note.kind != NoteKind.markdown) {
    return null;
  }
  final label = checklistLabel(text);
  if (label.isEmpty) return null;
  final line = '- [ ] $label${_metaComment(id, due, priority, null)}';
  final body = note.body;
  final newline = body.contains('\r\n') ? '\r\n' : '\n';
  if (note.dailyDate != null) {
    final slot = noteTasks(
      note,
    ).where((t) => t.text.isEmpty && !t.done && t.id == null).firstOrNull;
    if (slot != null) {
      final lines = body.split('\n');
      if (lines[slot.line].trim() == '- [ ]') {
        lines[slot.line] = line + (lines[slot.line].endsWith('\r') ? '\r' : '');
        return lines.join('\n');
      }
    }
  }
  final next = body.isEmpty || body.endsWith('\n')
      ? '$body$line'
      : '$body$newline$line';
  // An unclosed code fence would turn the new task into a code sample.
  if (noteTasks(note.copyWith(body: next)).length <= noteTasks(note).length) {
    return null;
  }
  return next;
}

/// The body of [note] with [text] added as a paragraph of its own; null when
/// the note cannot take it.
String? appendParagraph(Note note, String text) {
  final added = text.trim();
  if (added.isEmpty ||
      note.isLocked ||
      note.trashed ||
      note.kind != NoteKind.markdown) {
    return null;
  }
  final newline = note.body.contains('\r\n') ? '\r\n' : '\n';
  final body = note.body.replaceFirst(RegExp(r'[\r\n]+$'), '');
  if (body.trim().isEmpty) return added;
  final heading = RegExp(r'^#{1,6}\s').hasMatch(body.split('\n').last);
  return '$body$newline${heading ? '' : newline}$added$newline';
}

/// Rewrites the line of [task] in [note]. Returns the unchanged body when the
/// line no longer holds that task (the note was edited meanwhile).
String changeTask(
  Note note,
  NoteTask task, {
  bool? done,
  String? id,
  DateTime? due,
  bool setDate = false,
  TaskPriority? priority,
  TaskRepeat? repeat,
  bool setRepeat = false,
}) {
  final lines = note.body.split('\n');
  if (task.line >= lines.length) return note.body;
  final current = noteTasks(note).where((t) => t.line == task.line).firstOrNull;
  if (current == null ||
      (current.text != task.text ||
          (task.id != null && current.id != task.id))) {
    return note.body;
  }
  var line = lines[task.line];
  if (done != null) {
    line = line.replaceFirst(RegExp(r'\[[ xX]\]'), done ? '[x]' : '[ ]');
  }
  if (setDate || priority != null || setRepeat) {
    final cr = line.endsWith('\r');
    if (cr) line = line.substring(0, line.length - 1);
    line = line.replaceAll(RegExp(r'\s*<!-- task:.*? -->'), '');
    line += _metaComment(
      current.id ?? id ?? task.id ?? _shortId(task),
      setDate ? due : current.due,
      priority ?? current.priority,
      setRepeat ? repeat : current.repeat,
    );
    if (cr) line += '\r';
  }
  lines[task.line] = line;
  return lines.join('\n');
}

String _shortId(NoteTask task) =>
    '${task.noteId.hashCode.toUnsigned(20).toRadixString(36)}'
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

/// The next due date of a repeating task, skipping occurrences that are
/// already in the past.
DateTime nextOccurrence(TaskRepeat repeat, DateTime due, DateTime now) {
  var next = repeat.next(due);
  var guard = 0;
  while (!next.isAfter(now) && guard++ < 5000) {
    next = repeat.next(next);
  }
  return next;
}

/// Marks [task] done or not done. A repeating task with a date is not
/// checked off: it moves to its next occurrence instead. Returns the new
/// body and, for repeating tasks, the next date.
(String, DateTime?) completeTask(
  Note note,
  NoteTask task,
  bool done, {
  DateTime? now,
}) {
  if (done && task.repeat != null && task.due != null) {
    final next = nextOccurrence(task.repeat!, task.due!, now ?? DateTime.now());
    return (
      changeTask(note, task, done: false, due: next, setDate: true),
      next,
    );
  }
  return (changeTask(note, task, done: done), null);
}

/// Checkbox toggles from the preview: same rules as [completeTask] for the
/// task on [line].
(String, DateTime?) toggleTaskLine(Note note, int line, bool done) {
  final task = noteTasks(note).where((t) => t.line == line).firstOrNull;
  if (task == null) {
    final lines = note.body.split('\n');
    if (line >= lines.length) return (note.body, null);
    lines[line] = lines[line].replaceFirst(
      RegExp(r'\[[ xX]\]'),
      done ? '[x]' : '[ ]',
    );
    return (lines.join('\n'), null);
  }
  return completeTask(note, task, done);
}
