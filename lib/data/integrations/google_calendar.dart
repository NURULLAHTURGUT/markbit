import 'dart:convert';

import 'package:http/http.dart' as http;

import 'calendar_source.dart';
import 'google_oauth.dart';
import 'task_calendar.dart';

class GoogleCalendarInfo {
  const GoogleCalendarInfo({
    required this.id,
    required this.name,
    required this.color,
    required this.writable,
    required this.primary,
  });
  final String id, name;
  final int color;
  final bool writable, primary;

  Map<String, Object> toJson() => {
    'id': id,
    'summary': name,
    'backgroundColor':
        '#${(color & 0xffffff).toRadixString(16).padLeft(6, '0')}',
    'accessRole': writable ? 'writer' : 'reader',
    'primary': primary,
  };

  factory GoogleCalendarInfo.fromJson(
    Map<String, dynamic> json,
  ) => GoogleCalendarInfo(
    id: json['id'] as String,
    name: (json['summaryOverride'] ?? json['summary'] ?? json['id']) as String,
    color:
        0xff000000 |
        (int.tryParse(
              (json['backgroundColor'] as String? ?? '').replaceFirst('#', ''),
              radix: 16,
            ) ??
            0x4285f4),
    writable: const {'writer', 'owner'}.contains(json['accessRole']),
    primary: json['primary'] == true,
  );
}

class GoogleCalendarApi {
  GoogleCalendarApi(this.client, this.oauth, this.credentials);
  final http.Client client;
  final GoogleOAuth oauth;
  final GoogleCredentials credentials;

  Future<http.Response> _request(
    String method,
    List<String> path, {
    Map<String, String>? query,
    Map<String, Object>? body,
    Set<int> accept = const {},
  }) async {
    final uri = Uri(
      scheme: 'https',
      host: 'www.googleapis.com',
      pathSegments: ['calendar', 'v3', ...path],
      queryParameters: query,
    );
    Future<http.Response> send(String token) async {
      final request = http.Request(method, uri);
      request.headers['Authorization'] = 'Bearer $token';
      request.followRedirects = false;
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.body = jsonEncode(body);
      }
      return http.Response.fromStream(await client.send(request));
    }

    final token = await oauth.accessToken(credentials);
    var response = await send(token).timeout(calendarRequestTimeout);
    if (response.statusCode == 401) {
      final fresh = await oauth.accessToken(credentials, rejected: token);
      response = await send(fresh).timeout(calendarRequestTimeout);
    }
    if ((response.statusCode >= 200 && response.statusCode < 300) ||
        accept.contains(response.statusCode)) {
      return response;
    }
    throw const GoogleOAuthException('Google Calendar could not sync.');
  }

  Stream<Map<String, dynamic>> _items(
    List<String> path,
    Map<String, String> query,
  ) async* {
    String? page;
    final seenPages = <String>{};
    do {
      final response = await _request(
        'GET',
        path,
        query: {...query, 'pageToken': ?page},
      );
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      for (final item in json['items'] as List? ?? const []) {
        yield item as Map<String, dynamic>;
      }
      page = json['nextPageToken'] as String?;
      if (page != null && !seenPages.add(page)) {
        throw const FormatException('Repeated Google Calendar page token');
      }
    } while (page != null);
  }

  Future<List<GoogleCalendarInfo>> calendars() => _items(
    ['users', 'me', 'calendarList'],
    {'maxResults': '250'},
  ).map(GoogleCalendarInfo.fromJson).toList();

  Future<List<CalendarEvent>> events(
    GoogleCalendarInfo calendar,
    CalendarRange range,
  ) async {
    final zoneBuffer = const Duration(days: 1);
    // Pad the API query for floating all-day dates in the calendar's zone.
    final rows = _items(
      ['calendars', calendar.id, 'events'],
      {
        'timeMin': range.start.subtract(zoneBuffer).toUtc().toIso8601String(),
        'timeMax': range.end.add(zoneBuffer).toUtc().toIso8601String(),
        'singleEvents': 'true',
        'maxResults': '2500',
      },
    );
    final events = <CalendarEvent>[];
    await for (final json in rows) {
      final start = json['start'] as Map?;
      final end = json['end'] as Map?;
      final allDay = start?['date'] != null;
      final from = DateTime.tryParse(
        (start?['date'] ?? start?['dateTime'] ?? '') as String,
      )?.toLocal();
      final to = DateTime.tryParse(
        (end?['date'] ?? end?['dateTime'] ?? '') as String,
      )?.toLocal();
      if (from == null || to == null || !range.overlaps(from, to)) continue;
      final properties =
          (json['extendedProperties'] as Map?)?['private'] as Map?;
      events.add(
        CalendarEvent(
          id: json['id'] as String,
          title: json['summary'] as String? ?? '',
          start: from,
          end: to,
          source: calendar.name,
          color: calendar.color,
          allDay: allDay,
          location: json['location'] as String? ?? '',
          description: json['description'] as String? ?? '',
          markbitTaskKey: properties?['markbitTask'] as String?,
        ),
      );
    }
    return events;
  }

  Future<void> upsertTask(
    String calendarId,
    TaskCalendarEvent event, {
    required String eventId,
    required bool previouslyMapped,
  }) async {
    final base = ['calendars', calendarId, 'events'];
    final path = [...base, eventId];
    final body = event.toGoogleJson();
    if (previouslyMapped) {
      final updated = await _request(
        'PATCH',
        path,
        body: body,
        accept: {404, 410},
      );
      if (updated.statusCode != 404 && updated.statusCode != 410) return;
    }
    final inserted = await _request(
      'POST',
      base,
      body: {'id': eventId, ...body},
      accept: {409},
    );
    if (inserted.statusCode == 409) {
      await _request('PATCH', path, body: body);
    }
  }

  Future<void> deleteTask(String calendarId, String id) async {
    await _request(
      'DELETE',
      ['calendars', calendarId, 'events', id],
      accept: {404, 410},
    );
  }
}

class GoogleCalendarSource implements CalendarSource {
  GoogleCalendarSource(this.calendar, this.api);
  final GoogleCalendarInfo calendar;
  final GoogleCalendarApi api;

  @override
  String get id => calendar.id;
  @override
  String get name => calendar.name;
  @override
  Future<List<CalendarEvent>> fetchEvents(CalendarRange range) =>
      api.events(calendar, range);
}
