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
    'host': url.host,
    'color': color,
    if (matchingProvider != null) 'provider': matchingProvider!.name,
  };

  factory IcalSubscription.fromJson(Map<String, dynamic> json) =>
      IcalSubscription(
        json['id'] as String,
        json['name'] as String,
        json['url'] is String
            ? Uri.parse(json['url'] as String)
            : Uri(scheme: 'https', host: json['host'] as String),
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

  // Compare recurrence identifiers in the clock of the master event.
  // UTC DateTimes carry the wall-clock fields even for floating events.
  DateTime wallOf(_IcalDate value) {
    if (allDay) {
      return DateTime.utc(value.wall.year, value.wall.month, value.wall.day);
    }
    if (value.allDay || location == value.location && utc == value.utc) {
      return value.wall;
    }
    final instant = value.local(value.wall);
    if (utc) return instant.toUtc();
    final t = location == null
        ? instant
        : tz.TZDateTime.from(instant, location!);
    return DateTime.utc(t.year, t.month, t.day, t.hour, t.minute, t.second);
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
  final components = <_Fields>[];
  _Fields? properties;
  var nested = 0;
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
        components.add(properties);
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
  // CalDAV can also return detached events without a master. Keep those
  // visible, but process a complete series once, in original slot order.
  final masters = <String>{};
  final overrides = <String, List<_Fields>>{};
  for (final event in components) {
    final uid = event['UID']?.first.value;
    if (uid == null || uid.isEmpty) continue;
    if (event.containsKey('RECURRENCE-ID')) {
      overrides.putIfAbsent(uid, () => []).add(event);
    } else if (_IcalDate.parse(event['DTSTART']?.first) != null) {
      masters.add(uid);
    }
  }
  final results = <CalendarEvent>[];
  for (final (index, event) in components.indexed) {
    final uid = event['UID']?.first.value;
    if (event.containsKey('RECURRENCE-ID') && masters.contains(uid)) continue;
    final changes = masters.contains(uid) ? overrides.remove(uid) : null;
    results.addAll(
      _expand(event, range, source, color, index, changes ?? const []),
    );
  }
  return results;
}

typedef _Fields = Map<String, List<_Property>>;

// Calendar days are nominal. An interval of P1D can span 23 or 25 hours,
// whereas PT24H is always 24 elapsed hours.
class _Span {
  const _Span(this.days, this.elapsed);
  final int days;
  final Duration elapsed;
  Duration get estimate => Duration(days: days) + elapsed;

  static final _pattern = RegExp(
    r'^\+?P(?:(\d{1,7})W|(?:(\d{1,7})D)?(?:T(?:(\d{1,7})H)?(?:(\d{1,7})M)?(?:(\d{1,7})S)?)?)$',
  );
  static _Span? parse(_Fields fields, _IcalDate start, {_Span? fallback}) {
    final endField = fields['DTEND']?.first;
    if (endField != null) {
      final end = _IcalDate.parse(endField, defaultZone: start.location?.name);
      if (end == null || end.allDay != start.allDay) return null;
      if (start.allDay) {
        final days = end.wall.difference(start.wall).inDays;
        return days > 0 ? _Span(days, Duration.zero) : null;
      }
      final elapsed = end.local(end.wall).difference(start.local(start.wall));
      return elapsed.isNegative ? null : _Span(0, elapsed);
    }
    final raw = fields['DURATION']?.first.value.toUpperCase();
    if (raw == null) {
      return fallback ?? _Span(start.allDay ? 1 : 0, Duration.zero);
    }
    final match = _pattern.firstMatch(raw);
    if (match == null || raw.endsWith('T')) return null;
    int part(int n) => int.parse(match[n] ?? '0');
    final days = part(1) * 7 + part(2);
    final elapsed = Duration(
      hours: part(3),
      minutes: part(4),
      seconds: part(5),
    );
    if ((days == 0 && elapsed == Duration.zero) ||
        (start.allDay && elapsed != Duration.zero)) {
      return null;
    }
    return _Span(days, elapsed);
  }
}

class _Change {
  const _Change(this.anchor, this.fields, this.start, this.span);
  final DateTime anchor;
  final _Fields fields;
  // A cancellation can omit DTSTART.
  final _IcalDate? start;
  final _Span span;
  bool get future =>
      fields['RECURRENCE-ID']!.first.params['RANGE']?.toUpperCase() ==
      'THISANDFUTURE';
  int get sequence => int.tryParse(fields['SEQUENCE']?.first.value ?? '') ?? 0;
  String get stamp => fields['DTSTAMP']?.first.value ?? '';
}

Map<DateTime, _Change> _resolveChanges(
  List<_Fields> overrides,
  _IcalDate start,
  String? zone,
  _Span span,
) {
  final changes = <DateTime, _Change>{};
  for (final fields in overrides) {
    final original = _IcalDate.parse(
      fields['RECURRENCE-ID']?.first,
      defaultZone: zone,
    );
    if (original == null) continue;
    final anchor = start.wallOf(original);
    final cancelled =
        fields['STATUS']?.first.value.toUpperCase() == 'CANCELLED';
    final replacement = cancelled
        ? null
        : _IcalDate.parse(fields['DTSTART']?.first, defaultZone: zone);
    if (!cancelled && replacement == null) continue;
    final length = replacement == null
        ? span
        : _Span.parse(
            fields,
            replacement,
            fallback: replacement.allDay == start.allDay ? span : null,
          );
    if (length == null) continue;
    final change = _Change(anchor, fields, replacement, length);
    final previous = changes[anchor];
    if (previous == null ||
        change.sequence > previous.sequence ||
        change.sequence == previous.sequence &&
            change.stamp.compareTo(previous.stamp) >= 0) {
      changes[anchor] = change;
    }
  }
  return changes;
}

Iterable<CalendarEvent> _expand(
  _Fields properties,
  CalendarRange range,
  String source,
  int color,
  int component,
  List<_Fields> overrides,
) sync* {
  _Property? get(String key) => properties[key]?.firstOrNull;
  String text(String key) => _unescape(get(key)?.value ?? '');
  if (text('STATUS').toUpperCase() == 'CANCELLED') return;
  final start = _IcalDate.parse(get('DTSTART'));
  if (start == null) return;
  final span = _Span.parse(properties, start);
  if (span == null) return;
  final zone = get('DTSTART')?.params['TZID'];
  final changes = _resolveChanges(overrides, start, zone, span);
  // Invert each range shift when choosing the expansion window. A slot
  // originally outside the view can move into it from either direction.
  var earliest = range.start.subtract(span.estimate);
  var horizon = range.end;
  for (final change in changes.values) {
    final replacement = change.start;
    if (!change.future || replacement == null) continue;
    final delta = replacement
        .local(replacement.wall)
        .difference(start.local(change.anchor));
    final lower = range.start.subtract(delta).subtract(change.span.estimate);
    final upper = range.end.subtract(delta);
    if (lower.isBefore(earliest)) earliest = lower;
    if (upper.isAfter(horizon)) horizon = upper;
  }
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
  Iterable<DateTime> dates(String key) sync* {
    for (final field in properties[key] ?? const <_Property>[]) {
      for (final value in field.value.split(',')) {
        final date = _IcalDate.parse(
          _Property(value, field.params),
          defaultZone: zone,
        );
        if (date != null) yield start.wallOf(date);
      }
    }
  }

  final excluded = dates('EXDATE').toSet();
  final byDays = (rule['BYDAY'] ?? '')
      .split(',')
      .where(_weekdays.contains)
      .toSet();
  final slots = <DateTime>{...dates('RDATE'), ...changes.keys};
  final lowerBound = earliest.subtract(const Duration(days: 2));
  var count = 0;
  for (final wall in _occurrences(
    start.wall,
    rule['FREQ'],
    interval,
    byDays,
    horizon,
    earliest: limit == null ? lowerBound : null,
  )) {
    if (limit != null && count >= limit) break;
    if (until != null &&
        (until.allDay
            ? DateTime.utc(wall.year, wall.month, wall.day).isAfter(until.wall)
            : start.local(wall).isAfter(until.local(until.wall)))) {
      break;
    }
    // COUNT and UNTIL apply to the original series, before exclusions.
    count++;
    if (!wall.isBefore(lowerBound)) slots.add(wall);
  }

  final uid = text('UID');
  final detachedId = _IcalDate.parse(get('RECURRENCE-ID'))?.wall;
  _Change? active;
  for (final wall in slots.toList()..sort()) {
    final exact = changes[wall];
    // RFC 5545 section 3.8.4.4: a separate VEVENT takes priority for
    // its own slot. Only a new RANGE changes the remaining series.
    if (exact?.future == true) active = exact;
    if (exact == null && excluded.contains(wall)) continue;
    final change = exact ?? active;
    if (change != null && change.start == null) continue;
    // Apply the offset in the series time zone even when the server
    // serializes an override in UTC. Keep the exact instance as supplied.
    final replacement = change?.start;
    final clock =
        replacement != null &&
            (exact != null || replacement.allDay != start.allDay)
        ? replacement
        : start;
    final shifted = change == null
        ? wall
        : clock.wallOf(replacement!).add(wall.difference(change.anchor));
    final length = change?.span ?? span;
    final from = clock.local(shifted);
    final dayEnd = length.days == 0
        ? from
        : clock.local(shifted.add(Duration(days: length.days)));
    final to = dayEnd.add(length.elapsed);
    if (!range.overlaps(from, to)) continue;
    String field(String name) =>
        _unescape(change?.fields[name]?.first.value ?? get(name)?.value ?? '');
    yield CalendarEvent(
      id: '${uid.isEmpty ? component : uid}/${(detachedId ?? wall).toIso8601String()}',
      title: field('SUMMARY'),
      start: from,
      end: to,
      source: source,
      color: color,
      allDay: clock.allDay,
      location: field('LOCATION'),
      description: field('DESCRIPTION'),
    );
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
