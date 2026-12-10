import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../domain/note_tasks.dart';

String calendarDate(DateTime date) {
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${pad(date.month)}-${pad(date.day)}';
}

class TaskCalendarEvent {
  const TaskCalendarEvent(
    this.key,
    this.title,
    this.due, {
    required this.allDay,
  });
  final String key, title;
  final DateTime due;
  final bool allDay;

  static List<TaskCalendarEvent> fromTasks(Iterable<NoteTask> tasks) => [
    for (final task in tasks)
      if (task.due case final due?)
        TaskCalendarEvent(task.key, task.text, due, allDay: false),
  ];

  String get fingerprint => _hash(jsonEncode(toGoogleJson()));

  Map<String, Object> toGoogleJson() {
    final end = allDay
        ? DateTime(due.year, due.month, due.day + 1)
        : due.add(const Duration(minutes: 30));
    Map<String, String> date(DateTime value) => allDay
        ? {'date': calendarDate(value)}
        : {'dateTime': value.toUtc().toIso8601String()};
    return {
      'summary': title,
      'start': date(due),
      'end': date(end),
      'extendedProperties': {
        'private': {'markbitTask': key},
      },
    };
  }
}

String _hash(String text) => sha256.convert(utf8.encode(text)).toString();
String taskEventId(String nonce, String key) => 'mb${_hash('$nonce:$key')}';

class TaskEventMapping {
  const TaskEventMapping(this.eventId, this.fingerprint);
  final String eventId;
  // Null records an attempted write, which can safely be retried after a crash.
  final String? fingerprint;

  Map<String, String?> toJson() => {'id': eventId, 'fingerprint': fingerprint};

  factory TaskEventMapping.fromJson(Map<String, dynamic> json) =>
      TaskEventMapping(json['id'] as String, json['fingerprint'] as String?);
}

({List<TaskCalendarEvent> upserts, List<String> deletes}) taskPushDiff(
  Iterable<TaskCalendarEvent> desired,
  Map<String, TaskEventMapping> mapped,
) {
  final byKey = {for (final event in desired) event.key: event};
  return (
    upserts: [
      for (final event in byKey.values)
        if (mapped[event.key]?.fingerprint != event.fingerprint) event,
    ],
    deletes: [
      for (final key in mapped.keys)
        if (!byKey.containsKey(key)) key,
    ],
  );
}

String tasksAsIcal(Iterable<TaskCalendarEvent> events, {DateTime? now}) {
  String timestamp(DateTime d) =>
      '${d.toUtc().toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '')}Z';
  String date(DateTime d) => calendarDate(d).replaceAll('-', '');
  String escape(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll(RegExp(r'\r\n|\r|\n'), r'\n')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');
  final stamp = timestamp(now ?? DateTime.now());
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Markbit//Task Calendar//EN',
    for (final event in events) ...[
      'BEGIN:VEVENT',
      'UID:${_hash(event.key)}@markbit',
      'DTSTAMP:$stamp',
      if (event.allDay) ...[
        'DTSTART;VALUE=DATE:${date(event.due)}',
        'DTEND;VALUE=DATE:${date(DateTime(event.due.year, event.due.month, event.due.day + 1))}',
      ] else ...[
        'DTSTART:${timestamp(event.due)}',
        'DTEND:${timestamp(event.due.add(const Duration(minutes: 30)))}',
      ],
      'SUMMARY:${escape(event.title)}',
      'END:VEVENT',
    ],
    'END:VCALENDAR',
  ];
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

String _fold(String line) {
  final out = StringBuffer();
  var bytes = 0;
  for (final rune in line.runes) {
    final character = String.fromCharCode(rune);
    final length = utf8.encode(character).length;
    if (bytes + length > 75) {
      out.write('\r\n ');
      bytes = 1;
    }
    out.write(character);
    bytes += length;
  }
  return out.toString();
}
