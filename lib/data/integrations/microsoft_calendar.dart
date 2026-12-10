import 'dart:convert';

import 'package:http/http.dart' as http;

import 'calendar_source.dart';
import 'google_oauth.dart';

const microsoftCalendarScopes = 'offline_access User.Read Calendars.Read';
const _authority = 'login.microsoftonline.com';
const _oauthPath = '/common/oauth2/v2.0';
const _graph = 'graph.microsoft.com';
final _tokenUri = Uri.https(_authority, '$_oauthPath/token');

Uri microsoftAuthorizationUrl({
  required String clientId,
  required Uri redirect,
  required String state,
  required String verifier,
}) => Uri.https(_authority, '$_oauthPath/authorize', {
  'client_id': clientId,
  'redirect_uri': redirect.toString(),
  'response_type': 'code',
  'response_mode': 'query',
  'scope': microsoftCalendarScopes,
  'prompt': 'select_account',
  'state': state,
  'code_challenge': pkceChallenge(verifier),
  'code_challenge_method': 'S256',
});

class MicrosoftOAuth {
  MicrosoftOAuth(this.client, this.store, this.clientId, {required this.now});

  final http.Client client;
  final GoogleTokenStore store;
  final String clientId;
  final DateTime Function() now;

  Future<GoogleTokens> exchangeCode(
    String code,
    Uri redirect,
    String verifier,
  ) => _exchange({
    'grant_type': 'authorization_code',
    'code': code,
    'redirect_uri': redirect.toString(),
    'code_verifier': verifier,
  });

  Future<GoogleTokens> _exchange(Map<String, String> fields) async {
    final response = await client
        .post(
          _tokenUri,
          body: {
            'client_id': clientId,
            'scope': microsoftCalendarScopes,
            ...fields,
          },
        )
        .timeout(calendarRequestTimeout);
    if (response.statusCode != 200) {
      throw const CalendarConnectionException(
        'Microsoft authorization failed. Connect your account again.',
      );
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final access = json['access_token'] as String?;
    final refresh =
        (json['refresh_token'] ?? fields['refresh_token']) as String?;
    final lifetime = json['expires_in'] as num?;
    if (access == null ||
        access.isEmpty ||
        refresh == null ||
        refresh.isEmpty ||
        lifetime == null ||
        lifetime <= 0) {
      throw const CalendarConnectionException(
        'Microsoft did not provide offline access.',
      );
    }
    return GoogleTokens(
      access,
      refresh,
      now().add(Duration(seconds: lifetime.toInt())),
    );
  }

  Future<String> accessToken({String? rejected}) async {
    final tokens = await store.read();
    if (tokens == null || clientId.isEmpty) {
      throw const CalendarConnectionException(
        'Connect your Microsoft account again.',
      );
    }
    if (tokens.expiresAt.isAfter(now().add(const Duration(minutes: 1))) &&
        tokens.accessToken != rejected) {
      return tokens.accessToken;
    }
    final updated = await _exchange({
      'grant_type': 'refresh_token',
      'refresh_token': tokens.refreshToken,
    });
    await store.write(updated);
    return updated.accessToken;
  }
}

class MicrosoftCalendarApi implements CalendarAccountApi {
  MicrosoftCalendarApi(this.client, this.oauth, {this.initialAccessToken});

  final http.Client client;
  final MicrosoftOAuth oauth;
  final String? initialAccessToken;

  Uri _url(List<String> path, [Map<String, String>? query]) => Uri(
    scheme: 'https',
    host: _graph,
    pathSegments: ['v1.0', 'me', ...path],
    queryParameters: query,
  );

  Future<Map<String, dynamic>> _get(Uri uri) async {
    if (uri.origin != 'https://$_graph' ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/v1.0/me')) {
      throw const FormatException('Unexpected Microsoft Graph pagination URL');
    }
    Future<http.Response> send(String token) async {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': 'Bearer $token',
          'Prefer': 'outlook.timezone="UTC"',
        });
      return http.Response.fromStream(await client.send(request));
    }

    final token = initialAccessToken ?? await oauth.accessToken();
    var response = await send(token).timeout(calendarRequestTimeout);
    if (response.statusCode == 401 && initialAccessToken == null) {
      final fresh = await oauth.accessToken(rejected: token);
      response = await send(fresh).timeout(calendarRequestTimeout);
    }
    if (response.statusCode != 200) {
      throw const CalendarConnectionException(
        'Outlook Calendar could not sync.',
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Stream<Map<String, dynamic>> _items(Uri start) async* {
    Uri? page = start;
    final visited = <Uri>{};
    while (page != null) {
      if (!visited.add(page)) {
        throw const FormatException('Repeated Microsoft Graph page');
      }
      final response = await _get(page);
      for (final item in response['value'] as List) {
        yield item as Map<String, dynamic>;
      }
      final next = response['@odata.nextLink'] as String?;
      page = next == null ? null : page.resolve(next);
    }
  }

  Future<String> account() async {
    final user = await _get(
      _url([], {'\$select': 'mail,userPrincipalName,displayName'}),
    );
    return [
      user['mail'],
      user['userPrincipalName'],
      user['displayName'],
    ].whereType<String>().firstWhere((value) => value.isNotEmpty);
  }

  @override
  Future<List<AccountCalendar>> calendars() =>
      _items(
        _url(['calendars'], {'\$select': 'id,name,isDefaultCalendar,hexColor'}),
      ).map((row) {
        final id = row['id'] as String;
        return AccountCalendar(
          id,
          row['name'] as String? ?? id,
          0xff000000 |
              (int.tryParse(
                    (row['hexColor'] as String? ?? '').replaceFirst('#', ''),
                    radix: 16,
                  ) ??
                  0x0078d4),
          primary: row['isDefaultCalendar'] == true,
        );
      }).toList();

  @override
  Future<List<CalendarEvent>> events(
    AccountCalendar calendar,
    CalendarRange range,
  ) async {
    const pad = Duration(days: 1);
    final rows = _items(
      _url(
        calendar.primary
            ? ['calendarView']
            : ['calendars', calendar.id, 'calendarView'],
        {
          'startDateTime': range.start.subtract(pad).toUtc().toIso8601String(),
          'endDateTime': range.end.add(pad).toUtc().toIso8601String(),
          '\$select':
              'id,subject,start,end,isAllDay,isCancelled,location,bodyPreview',
          '\$top': '100',
        },
      ),
    );
    return [await for (final row in rows) ?_event(row, calendar, range)];
  }

  CalendarEvent? _event(
    Map<String, dynamic> row,
    AccountCalendar calendar,
    CalendarRange range,
  ) {
    if (row['isCancelled'] == true) return null;
    final allDay = row['isAllDay'] == true;
    DateTime? date(Object? field) {
      if (field is! Map || field['dateTime'] is! String) return null;
      final value = field['dateTime'] as String;
      if (allDay) {
        return value.length >= 10
            ? DateTime.tryParse(value.substring(0, 10))
            : null;
      }
      // Graph returns UTC because of the Prefer header; its dateTime may omit Z.
      return DateTime.tryParse(
        RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value) ? value : '${value}Z',
      )?.toLocal();
    }

    final start = date(row['start']);
    final end = date(row['end']);
    if (start == null || end == null || !range.overlaps(start, end)) {
      return null;
    }
    return CalendarEvent(
      id: row['id'] as String,
      title: row['subject'] as String? ?? '',
      start: start,
      end: end,
      source: calendar.name,
      color: calendar.color,
      allDay: allDay,
      location: (row['location'] as Map?)?['displayName'] as String? ?? '',
      description: row['bodyPreview'] as String? ?? '',
    );
  }
}
