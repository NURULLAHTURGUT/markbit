class CalendarRange {
  const CalendarRange(this.start, this.end);
  final DateTime start, end;

  factory CalendarRange.around(DateTime date) => CalendarRange(
    DateTime(date.year, date.month - 3),
    DateTime(date.year, date.month + 4),
  );

  bool overlaps(DateTime from, DateTime until) =>
      from.isBefore(end) &&
      (until.isAfter(start) || from == until && !from.isBefore(start));
}

class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.source,
    required this.color,
    this.allDay = false,
    this.location = '',
    this.description = '',
    this.markbitTaskKey,
  });

  final String id, title, source, location, description;
  final String? markbitTaskKey;
  final DateTime start, end;
  final int color;
  final bool allDay;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'source': source,
    'color': color,
    'allDay': allDay,
    'location': location,
    'description': description,
    'task': markbitTaskKey,
  };

  factory CalendarEvent.fromJson(Map<String, dynamic> json) => CalendarEvent(
    id: json['id'] as String,
    title: json['title'] as String,
    start: DateTime.parse(json['start'] as String).toLocal(),
    end: DateTime.parse(json['end'] as String).toLocal(),
    source: json['source'] as String,
    color: json['color'] as int,
    allDay: json['allDay'] as bool,
    location: json['location'] as String,
    description: json['description'] as String,
    markbitTaskKey: json['task'] as String?,
  );
}

abstract interface class CalendarSource {
  String get id;
  String get name;
  Future<List<CalendarEvent>> fetchEvents(CalendarRange range);
}

const calendarRequestTimeout = Duration(seconds: 20);

enum CalendarAccountKind { outlook, iCloud, calDav }

class AccountCalendar {
  const AccountCalendar(this.id, this.name, this.color, {this.primary = false});

  final String id, name;
  final int color;
  final bool primary;

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'primary': primary,
  };

  factory AccountCalendar.fromJson(Map<String, dynamic> json) =>
      AccountCalendar(
        json['id'] as String,
        json['name'] as String,
        json['color'] as int,
        primary: json['primary'] == true,
      );
}

abstract interface class CalendarAccountApi {
  Future<List<AccountCalendar>> calendars();
  Future<List<CalendarEvent>> events(
    AccountCalendar calendar,
    CalendarRange range,
  );
}

class AccountCalendarSource implements CalendarSource {
  const AccountCalendarSource(this.calendar, this.api);
  final AccountCalendar calendar;
  final CalendarAccountApi api;

  @override
  String get id => calendar.id;
  @override
  String get name => calendar.name;
  @override
  Future<List<CalendarEvent>> fetchEvents(CalendarRange range) =>
      api.events(calendar, range);
}

class CalendarConnectionException implements Exception {
  const CalendarConnectionException(this.message);
  final String message;
}
