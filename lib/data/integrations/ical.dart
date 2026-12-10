import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'calendar_source.dart';

enum IcalProvider {
  google,
  iCloud,
  outlook;

  static IcalProvider? fromUrl(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == 'calendar.google.com' ||
        (host == 'www.google.com' && uri.path.startsWith('/calendar/'))) {
      return google;
    }
    if (host == 'icloud.com' || host.endsWith('.icloud.com')) return iCloud;
    if (host == 'outlook.com' ||
        host.endsWith('.outlook.com') ||
        host == 'outlook.office.com' ||
        host == 'outlook.office365.com') {
      return outlook;
    }
    return null;
  }
}

class IcalSubscription {
  const IcalSubscription(
    this.id,
    this.name,
    this.url,
    this.color, {
    this.provider,
  });
  final String id, name;
  final Uri url;
  final int color;
  final IcalProvider? provider;
  IcalProvider? get matchingProvider => provider ?? IcalProvider.fromUrl(url);

  static Uri? feedUri(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return switch (uri.scheme) {
      'https' || 'http' => uri,
      'webcal' => uri.replace(scheme: 'https'),
      _ => null,
    };
  }

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'url': url.toString(),
    'color': color,
    if (provider != null) 'provider': provider!.name,
  };

  factory IcalSubscription.fromJson(Map<String, dynamic> json) =>
      IcalSubscription(
        json['id'] as String,
        json['name'] as String,
        Uri.parse(json['url'] as String),
        json['color'] as int,
        provider: IcalProvider.values.asNameMap()[json['provider']],
      );
}

class IcalSource implements CalendarSource {
  IcalSource(this.subscription, this.httpClient);
  final IcalSubscription subscription;
  final http.Client httpClient;

  @override
  String get id => subscription.id;
  @override
  String get name => subscription.name;

  @override
  Future<List<CalendarEvent>> fetchEvents(CalendarRange range) async {
    final body = await download();
    return parse(body, range);
  }

  Future<String> download() async {
    final response = await httpClient
        .get(subscription.url)
        .timeout(calendarRequestTimeout);
    if (response.statusCode != 200) {
      throw StateError('Calendar feed request failed');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  List<CalendarEvent> parse(String body, CalendarRange range) =>
      parseIcal(body, range, source: name, color: subscription.color);
}

class _Property {
  const _Property(this.value, this.params);
  final String value;
  final Map<String, String> params;
}

const _weekdays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
final _datePattern = RegExp(
  r'^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)(Z)?)?$',
);
bool _zonesLoaded = false;

class _IcalDate {
  const _IcalDate(this.wall, this.allDay, this.location, this.utc);
  final DateTime wall;
  final bool allDay, utc;
  final tz.Location? location;

  DateTime local(DateTime date) {
    if (allDay) return DateTime(date.year, date.month, date.day);
    if (location != null) {
      return tz.TZDateTime(
        location!,
        date.year,
        date.month,
        date.day,
        date.hour,
        date.minute,
        date.second,
      ).native.toLocal();
    }
    if (utc) return date.toLocal();
    return DateTime(
      date.year,
      date.month,
      date.day,
      date.hour,
      date.minute,
      date.second,
    );
  }

  static _IcalDate? parse(_Property? p, {String? defaultZone}) {
    if (p == null) return null;
    final m = _datePattern.firstMatch(p.value.trim());
    if (m == null) return null;
    int part(int i) => int.parse(m[i] ?? '0');
    final day = DateTime.utc(
      part(1),
      part(2),
      part(3),
      part(4),
      part(5),
      part(6),
    );
    if (day.month != part(2) ||
        day.day != part(3) ||
        day.hour != part(4) ||
        day.minute != part(5) ||
        day.second != part(6)) {
      return null;
    }
    final allDay = p.params['VALUE']?.toUpperCase() == 'DATE' || m[4] == null;
    final utc = m[7] != null;
    tz.Location? location;
    final zone = p.params['TZID'] ?? defaultZone;
    if (!allDay && !utc && zone != null) {
      if (!_zonesLoaded) {
        tz_data.initializeTimeZones();
        _zonesLoaded = true;
      }
      try {
        location = tz.getLocation(zone);
      } on tz.LocationNotFoundException {
        // Use the device's wall clock for unrecognized zone identifiers.
      }
    }
    return _IcalDate(day, allDay, location, utc);
  }
}

String _unescape(String value) => value.replaceAllMapped(
  RegExp(r'\\([nN,;\\])'),
  (m) => m[1]!.toLowerCase() == 'n' ? '\n' : m[1]!,
);

List<CalendarEvent> parseIcal(
  String input,
  CalendarRange range, {
  required String source,
  required int color,
}) {
  final lines = input
      .replaceFirst('\ufeff', '')
      .replaceAll(RegExp(r'\r?\n[ \t]'), '')
      .split(RegExp(r'\r?\n'));
  if (lines.first.trim().toUpperCase() != 'BEGIN:VCALENDAR' ||
      lines.lastWhere((line) => line.trim().isNotEmpty).trim().toUpperCase() !=
          'END:VCALENDAR') {
    throw const FormatException('Invalid iCalendar feed');
  }
  final events = <CalendarEvent>[];
  Map<String, List<_Property>>? properties;
  var nested = 0;
  var component = 0;
  for (final line in lines) {
    switch (line.trim().toUpperCase()) {
      case 'BEGIN:VEVENT':
        if (properties != null) {
          throw const FormatException('Nested calendar event');
        }
        properties = {};
        nested = 0;
        continue;
      case 'END:VEVENT':
        if (properties == null || nested != 0) {
          throw const FormatException('Unbalanced calendar event');
        }
        events.addAll(_expand(properties, range, source, color, component++));
        properties = null;
        continue;
    }
    if (properties == null) continue;
    if (line.toUpperCase().startsWith('BEGIN:')) {
      nested++;
    } else if (line.toUpperCase().startsWith('END:')) {
      nested--;
    }
    if (nested != 0) continue;
    // Find the first separator outside quoted parameter values.
    var split = line.indexOf(':');
    final quote = line.indexOf('"');
    if (quote >= 0 && quote < split) {
      var quoted = false;
      for (var i = quote; i < line.length; i++) {
        if (line[i] == '"') quoted = !quoted;
        if (!quoted && line[i] == ':') {
          split = i;
          break;
        }
      }
    }
    if (split < 0) continue;
    final header = line.substring(0, split).split(';');
    final params = <String, String>{};
    for (final param in header.skip(1)) {
      final equals = param.indexOf('=');
      if (equals > 0) {
        params[param.substring(0, equals).toUpperCase()] = param
            .substring(equals + 1)
            .replaceAll('"', '');
      }
    }
    properties
        .putIfAbsent(header.first.toUpperCase(), () => [])
        .add(_Property(line.substring(split + 1), params));
  }
  if (properties != null) {
    throw const FormatException('Unclosed calendar event');
  }
  return events;
}

Iterable<CalendarEvent> _expand(
  Map<String, List<_Property>> properties,
  CalendarRange range,
  String source,
  int color,
  int component,
) sync* {
  _Property? get(String key) => properties[key]?.firstOrNull;
  String text(String key) => _unescape(get(key)?.value ?? '');
  if (text('STATUS').toUpperCase() == 'CANCELLED') return;
  final start = _IcalDate.parse(get('DTSTART'));
  if (start == null) return;
  final end = _IcalDate.parse(
    get('DTEND'),
    defaultZone: get('DTSTART')?.params['TZID'],
  );
  final first = start.local(start.wall);
  final duration = end == null
      ? Duration(days: start.allDay ? 1 : 0)
      : end.local(end.wall).difference(first);
  final dayCount = end == null ? 1 : end.wall.difference(start.wall).inDays;
  if (duration.isNegative || (start.allDay && dayCount < 1)) return;
  final rule = <String, String>{};
  for (final part in text('RRULE').toUpperCase().split(';')) {
    final fields = part.split('=');
    if (fields.length == 2) rule[fields[0]] = fields[1];
  }
  final interval = (int.tryParse(rule['INTERVAL'] ?? '') ?? 1).clamp(1, 100000);
  final limit = int.tryParse(rule['COUNT'] ?? '');
  final until = _IcalDate.parse(
    _Property(rule['UNTIL'] ?? '', const {}),
    defaultZone: get('DTSTART')?.params['TZID'],
  );
  final exceptions = <int>{};
  for (final property in properties['EXDATE'] ?? const <_Property>[]) {
    for (final value in property.value.split(',')) {
      final exception = _IcalDate.parse(
        _Property(value, property.params),
        defaultZone: get('DTSTART')?.params['TZID'],
      );
      if (exception != null) {
        exceptions.add(exception.local(exception.wall).millisecondsSinceEpoch);
      }
    }
  }
  final byDays = (rule['BYDAY'] ?? '')
      .split(',')
      .where(_weekdays.contains)
      .toSet();
  final uid = text('UID');
  var count = 0;
  for (final wall in _occurrences(
    start.wall,
    rule['FREQ'],
    interval,
    byDays,
    range.end,
    earliest: limit == null
        ? range.start.subtract(duration + const Duration(days: 2))
        : null,
  )) {
    final from = start.local(wall);
    if (from.isAfter(range.end) ||
        (until != null &&
            (until.allDay
                ? DateTime.utc(
                    wall.year,
                    wall.month,
                    wall.day,
                  ).isAfter(until.wall)
                : from.isAfter(until.local(until.wall)))) ||
        (limit != null && count >= limit)) {
      break;
    }
    count++;
    if (exceptions.contains(from.millisecondsSinceEpoch)) continue;
    final to = start.allDay
        ? DateTime(from.year, from.month, from.day + dayCount)
        : from.add(duration);
    if (range.overlaps(from, to)) {
      yield CalendarEvent(
        id: '${uid.isEmpty ? component : uid}/${wall.toIso8601String()}',
        title: text('SUMMARY'),
        start: from,
        end: to,
        source: source,
        color: color,
        allDay: start.allDay,
        location: text('LOCATION'),
        description: text('DESCRIPTION'),
      );
    }
  }
}

Iterable<DateTime> _occurrences(
  DateTime first,
  String? freq,
  int interval,
  Set<String> byDays,
  DateTime horizon, {
  DateTime? earliest,
}) sync* {
  yield first;
  DateTime date(int year, int month, int day) =>
      DateTime.utc(year, month, day, first.hour, first.minute, first.second);
  final last = DateTime.utc(horizon.year, horizon.month, horizon.day + 2);
  final lower = earliest == null
      ? first
      : date(earliest.year, earliest.month, earliest.day);
  final elapsedDays = lower.difference(first).inDays;
  if (freq == 'WEEKLY' && byDays.isNotEmpty) {
    // RFC default WKST is Monday.
    final offset = math.max(0, elapsedDays ~/ (interval * 7)) * interval * 7;
    final monday = first.add(Duration(days: offset - first.weekday + 1));
    for (
      var week = monday;
      !week.isAfter(last);
      week = week.add(Duration(days: 7 * interval))
    ) {
      for (var day = 0; day < 7; day++) {
        final candidate = week.add(Duration(days: day));
        if (candidate.isAfter(first) && byDays.contains(_weekdays[day])) {
          yield candidate;
        }
      }
    }
    return;
  }
  if (!{'DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'}.contains(freq)) return;
  final elapsed = switch (freq) {
    'DAILY' => elapsedDays,
    'WEEKLY' => elapsedDays ~/ 7,
    'MONTHLY' => (lower.year - first.year) * 12 + lower.month - first.month,
    _ => lower.year - first.year,
  };
  for (var i = math.max(1, elapsed ~/ interval) * interval; ; i += interval) {
    final candidate = switch (freq) {
      'DAILY' => date(first.year, first.month, first.day + i),
      'WEEKLY' => date(first.year, first.month, first.day + i * 7),
      'MONTHLY' => date(first.year, first.month + i, first.day),
      _ => date(first.year + i, first.month, first.day),
    };
    if (candidate.isAfter(last)) break;
    if ((freq == 'MONTHLY' || freq == 'YEARLY') && candidate.day != first.day) {
      continue;
    }
    yield candidate;
  }
}
