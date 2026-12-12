import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markbit/application/calendar_sync.dart';
import 'package:markbit/data/integrations/calendar_source.dart';
import 'package:markbit/data/integrations/google_calendar.dart';
import 'package:markbit/data/integrations/google_oauth.dart';
import 'package:markbit/data/integrations/ical.dart';
import 'package:markbit/data/integrations/task_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TokenStore implements GoogleTokenStore {
  _TokenStore(this.tokens);
  GoogleTokens? tokens;

  @override
  Future<GoogleTokens?> read() async => tokens;
  @override
  Future<void> write(GoogleTokens tokens) async => this.tokens = tokens;
  @override
  Future<void> clear() async => tokens = null;
}

const _credentials = GoogleCredentials('desktop-id', 'optional-secret');

String _feed(String body) =>
    'BEGIN:VCALENDAR\nVERSION:2.0\n$body\nEND:VCALENDAR';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 4, 1);
  final range = CalendarRange(DateTime(2026, 3), DateTime(2026, 7));
  List<CalendarEvent> parse(String input) =>
      parseIcal(_feed(input), range, source: 'Team', color: 0xff123456);

  test(
    'feed address is migrated, verified before saving and removed securely',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const key = 'calendar_integrations_v1';
      const secret = 'https://example.org/private.ics?code=secret';
      SharedPreferences.setMockInitialValues({
        key: jsonEncode({
          'subscriptions': [
            {'id': 'ical/legacy', 'name': 'Private', 'url': secret, 'color': 1},
          ],
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final client = MockClient(
        (r) async => r.url.toString() == secret
            ? http.Response(_feed(''), 200)
            : http.Response('unavailable', 503),
      );
      final sync = CalendarSync(prefs, client, () => []);
      addTearDown(sync.dispose);
      await sync.syncNow();
      expect(sync.errors, isEmpty);
      expect(prefs.getString(key), isNot(contains('private.ics')));
      const secure = FlutterSecureStorage();
      expect((await secure.readAll()).values, contains(secret));
      expect(
        await sync.addSubscription(
          'Failed',
          Uri.parse('https://example.org/broken'),
          0,
        ),
        isFalse,
      );
      expect(
        await sync.addSubscription(
          'Replace',
          Uri.parse('https://example.org/broken'),
          0,
          replaceId: 'ical/legacy',
        ),
        isFalse,
      );
      expect(sync.subscriptions.single.name, 'Private');
      await sync.removeSubscription('ical/legacy');
      expect((await secure.readAll()).values, isNot(contains(secret)));
      expect(sync.subscriptions, isEmpty);
    },
  );

  test('disconnecting Google keeps Outlook visibility after restart', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'calendar_integrations_v1': jsonEncode({
        'connected': true,
        'hidden': ['account/outlook/personal', 'google-id'],
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final client = MockClient((_) async => http.Response('', 503));
    final sync = CalendarSync(
      prefs,
      client,
      () => [],
      tokenStore: _TokenStore(null),
    );
    await sync.disconnect();
    sync.dispose();
    final reopened = CalendarSync(prefs, client, () => []);
    expect(reopened.connected, isFalse);
    expect(reopened.isVisible('google-id'), isTrue);
    expect(
      reopened.isAccountCalendarVisible(
        CalendarAccountKind.outlook,
        'personal',
      ),
      isFalse,
    );
    reopened.dispose();
  });

  test(
    'distant dates fetch more events and preserve the current agenda',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final client = MockClient(
        (_) async => http.Response(
          _feed('''BEGIN:VEVENT
UID:near
DTSTART;VALUE=DATE:20260404
SUMMARY:Near
END:VEVENT
BEGIN:VEVENT
UID:far
DTSTART;VALUE=DATE:20280604
SUMMARY:Far
END:VEVENT'''),
          200,
        ),
      );
      final sync = CalendarSync(prefs, client, () => [], now: () => now);
      addTearDown(sync.dispose);
      await sync.addSubscription(
        'Team',
        Uri.parse('https://example.org/private'),
        0,
      );
      expect(sync.events.single.title, 'Near');
      sync.showDate(DateTime(2028, 6));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(sync.events.map((e) => e.title), unorderedEquals(['Near', 'Far']));
      await sync.clearForDataReset();
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    },
  );

  test('ICS preserves floating all-day ranges and unescapes folded text', () {
    final events = parse(r'''
BEGIN:VEVENT
UID:annual-break
DTSTART;VALUE=DATE:20260402
DTEND;VALUE=DATE:20260405
SUMMARY:Team\, day
LOCATION:Office\; upstairs
DESCRIPTION:First line\nA long
  second line
END:VEVENT''');
    final event = events.single;
    expect(event.allDay, isTrue);
    expect(event.start, DateTime(2026, 4, 2));
    expect(event.end, DateTime(2026, 4, 5));
    expect(event.title, 'Team, day');
    expect(event.location, 'Office; upstairs');
    expect(event.description, 'First line\nA long second line');
    expect(event.source, 'Team');
    expect(event.color, 0xff123456);
  });

  test(
    'ICS expands daily, weekly, monthly and yearly recurrence within the window',
    () {
      final events = parse('''
BEGIN:VEVENT
UID:daily
DTSTART;VALUE=DATE:20260227
RRULE:FREQ=DAILY;COUNT=4;INTERVAL=2
EXDATE;VALUE=DATE:20260303
SUMMARY:Daily
END:VEVENT
BEGIN:VEVENT
UID:weekly
DTSTART;VALUE=DATE:20260406
RRULE:FREQ=WEEKLY;BYDAY=MO,WE;INTERVAL=2;UNTIL=20260422
SUMMARY:Weekly
END:VEVENT
BEGIN:VEVENT
UID:monthly
DTSTART;VALUE=DATE:20260131
RRULE:FREQ=MONTHLY;COUNT=3
SUMMARY:Monthly
END:VEVENT
BEGIN:VEVENT
UID:yearly
DTSTART;VALUE=DATE:20240405
RRULE:FREQ=YEARLY;INTERVAL=2
SUMMARY:Yearly
END:VEVENT''');
      List<String> dates(String title) => events
          .where((e) => e.title == title)
          .map((e) => calendarDate(e.start))
          .toList();
      expect(dates('Daily'), ['2026-03-01', '2026-03-05']);
      expect(dates('Weekly'), [
        '2026-04-06',
        '2026-04-08',
        '2026-04-20',
        '2026-04-22',
      ]);
      expect(dates('Monthly'), ['2026-03-31', '2026-05-31']);
      expect(dates('Yearly'), ['2026-04-05']);
    },
  );

  test(
    'ICS keeps recurring TZID wall time through a daylight saving change',
    () {
      final events = parse('''
BEGIN:VEVENT
UID:tz
DTSTART;TZID="America/New_York":20260301T090000
DTEND;TZID=America/New_York:20260301T100000
RRULE:FREQ=WEEKLY;COUNT=2
END:VEVENT''');
      expect(events.map((e) => e.start.toUtc()), [
        DateTime.utc(2026, 3, 1, 14),
        DateTime.utc(2026, 3, 8, 13),
      ]);
      expect(events.map((e) => e.end.difference(e.start)), [
        const Duration(hours: 1),
        const Duration(hours: 1),
      ]);
    },
  );

  test(
    'Google authorization uses the RFC 7636 S256 example and loopback URL',
    () {
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      const challenge = 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM';
      expect(pkceChallenge(verifier), challenge);
      final redirect = Uri.parse('http://127.0.0.1:46127/oauth2/callback');
      final url = googleAuthorizationUrl(
        clientId: 'desktop+client',
        redirect: redirect,
        state: 'CSRF-state',
        verifier: verifier,
      );
      expect(url.host, 'accounts.google.com');
      expect(url.queryParameters, {
        'client_id': 'desktop+client',
        'redirect_uri': redirect.toString(),
        'response_type': 'code',
        'scope': googleCalendarScope,
        'access_type': 'offline',
        'prompt': 'select_account consent',
        'state': 'CSRF-state',
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      });
      expect(url.toString(), isNot(contains(verifier)));
      expect(oauthRandomString(), matches(r'^[A-Za-z0-9_-]{43}$'));
    },
  );

  test(
    'OAuth coalesces concurrent refreshes and keeps the old refresh token',
    () async {
      final store = _TokenStore(GoogleTokens('old-access', 'refresh', now));
      var exchanges = 0;
      final client = MockClient((request) async {
        exchanges++;
        expect(request.url.toString(), 'https://oauth2.googleapis.com/token');
        expect(request.bodyFields, {
          'client_id': 'desktop-id',
          'client_secret': 'optional-secret',
          'grant_type': 'refresh_token',
          'refresh_token': 'refresh',
        });
        return http.Response(
          '{"access_token":"new-access","expires_in":3600}',
          200,
        );
      });
      final oauth = GoogleOAuth(client, store, now: () => now);
      expect(
        await Future.wait([
          oauth.accessToken(_credentials),
          oauth.accessToken(_credentials),
        ]),
        ['new-access', 'new-access'],
      );
      expect(await oauth.accessToken(_credentials), 'new-access');
      expect(exchanges, 1);
      expect(store.tokens!.refreshToken, 'refresh');
      expect(store.tokens!.expiresAt, now.add(const Duration(hours: 1)));
    },
  );

  test(
    'Google Calendar retries a rejected access token and persists a rotated refresh token',
    () async {
      final store = _TokenStore(
        GoogleTokens('rejected', 'refresh', now.add(const Duration(hours: 1))),
      );
      final calls = <String?>[];
      final client = MockClient((request) async {
        if (request.url.host == 'oauth2.googleapis.com') {
          return http.Response(
            '{"access_token":"new","refresh_token":"rotated","expires_in":3600}',
            200,
          );
        }
        calls.add(request.headers['authorization']);
        if (calls.length == 1) return http.Response('', 401);
        return http.Response(
          '{"items":[{"id":"primary","summary":"Team","accessRole":"owner"}]}',
          200,
        );
      });
      final api = GoogleCalendarApi(
        client,
        GoogleOAuth(client, store, now: () => now),
        _credentials,
      );
      expect((await api.calendars()).single.writable, isTrue);
      expect(calls, ['Bearer rejected', 'Bearer new']);
      expect(store.tokens!.refreshToken, 'rotated');
    },
  );

  test(
    'task push diff creates, updates, retries, deletes and skips unchanged tasks',
    () {
      TaskCalendarEvent task(String key, [String title = 'Original']) =>
          TaskCalendarEvent(key, title, DateTime(2026, 4, 2), allDay: true);
      final mapped = {
        'same': TaskEventMapping('sameid', task('same').fingerprint),
        'updated': TaskEventMapping('updateid', task('updated').fingerprint),
        'deleted': const TaskEventMapping('deleteid', 'deleted'),
        'pending': const TaskEventMapping('retryid', null),
      };
      final diff = taskPushDiff([
        task('same'),
        task('updated', 'Renamed'),
        task('new'),
        task('pending'),
      ], mapped);
      expect(diff.upserts.map((e) => e.key), ['updated', 'new', 'pending']);
      expect(diff.deletes, ['deleted']);
      expect(
        taskEventId('installation', 'updated'),
        matches(r'^mb[0-9a-f]{64}$'),
      );
      expect(
        taskEventId('installation', 'updated'),
        isNot(taskEventId('other', 'updated')),
      );
      expect(task('updated').toGoogleJson()['end'], {'date': '2026-04-03'});
    },
  );

  test(
    'Google task mappings survive restart and drive update and delete calls',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({
        'calendar_integrations_v1': jsonEncode({
          'connected': true,
          'clientId': 'desktop-id',
          'pushTarget': 'primary',
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final token = _TokenStore(
        GoogleTokens('access', 'refresh', now.add(const Duration(hours: 1))),
      );
      final writes = <(String, String, String?)>[];
      final client = MockClient((request) async {
        final path = request.url.pathSegments;
        if (path.last == 'calendarList') {
          return http.Response(
            '{"items":[{"id":"primary","summary":"Team","accessRole":"owner"}]}',
            200,
          );
        }
        if (request.method == 'GET') return http.Response('{"items":[]}', 200);
        final data = request.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>;
        writes.add((
          request.method,
          data['id'] as String? ?? path.last,
          data['summary'] as String?,
        ));
        return http.Response('', 204);
      });
      final tasks = <TaskCalendarEvent>[];
      TaskCalendarEvent task(String title) => TaskCalendarEvent(
        'note:task-id',
        title,
        DateTime(2026, 4, 2),
        allDay: false,
      );
      CalendarSync open() => CalendarSync(
        prefs,
        client,
        () => tasks,
        tokenStore: token,
        now: () => now,
      );
      tasks.add(task('Original'));
      final first = open();
      await first.syncGoogle();
      expect(first.errors, isEmpty);
      first.dispose();
      final eventId = writes.single.$2;
      expect(writes.single, ('POST', eventId, 'Original'));

      final reopened = open();
      addTearDown(reopened.dispose);
      await reopened.syncGoogle();
      expect(writes, hasLength(1));
      tasks[0] = task('Updated');
      await reopened.syncGoogle();
      tasks.clear();
      await reopened.syncGoogle();
      expect(writes.skip(1), [
        ('PATCH', eventId, 'Updated'),
        ('DELETE', eventId, null),
      ]);
      tasks.add(task('Restored'));
      await reopened.syncGoogle();
      expect(writes.last.$1, 'POST');
      expect(writes.last.$2, isNot(eventId));
      expect(reopened.errors, isEmpty);
    },
  );

  test(
    'task ICS export round-trips escaped titles, dates and UTF-8 line folds',
    () {
      final title = 'Colons: commas, semicolons; ${'è' * 45}';
      final data = tasksAsIcal([
        TaskCalendarEvent('one', title, DateTime(2026, 4, 4), allDay: true),
      ], now: now);
      expect(data, contains('DTSTAMP:20260401T000000Z'));
      expect(
        data.split('\r\n').every((line) => utf8.encode(line).length <= 75),
        isTrue,
      );
      final event = parseIcal(data, range, source: '', color: 0).single;
      expect(event.title, title);
      expect(event.start, DateTime(2026, 4, 4));
      expect(event.end, DateTime(2026, 4, 5));
    },
  );

  test(
    'an ICS range edit replaces cached times and survives an offline restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var changed = false, offline = false;
      final client = MockClient((_) async {
        if (offline) return http.Response('offline', 503);
        final feed = _feed(
          [
            '''BEGIN:VEVENT
UID:team
DTSTART:20260601T100000Z
DURATION:PT1H
RRULE:FREQ=WEEKLY;COUNT=5
SUMMARY:Weekly
END:VEVENT''',
            if (changed)
              '''BEGIN:VEVENT
UID:team
RECURRENCE-ID;RANGE=THISANDFUTURE:20260615T100000Z
DTSTART:20260615T140000Z
END:VEVENT''',
          ].join('\n'),
        );
        return http.Response(feed, 200);
      });
      CalendarSync open() => CalendarSync(
        prefs,
        client,
        () => [],
        now: () => DateTime(2026, 6, 1),
      );
      final sync = open();
      await sync.addSubscription(
        'Team',
        Uri.parse('https://calendar.example.test/events.ics'),
        0,
      );
      final ids = sync.events.map((e) => e.id).toList();
      expect(ids, hasLength(5));
      expect(sync.events.every((e) => e.start.toUtc().hour == 10), isTrue);
      changed = true;
      await sync.syncNow();
      expect(sync.errors, isEmpty);
      void verify(CalendarSync calendar) {
        expect(calendar.events.map((e) => e.start.toUtc().hour), [
          10,
          10,
          14,
          14,
          14,
        ]);
        expect(calendar.events.map((e) => e.id), ids);
        expect(calendar.events.last.end.toUtc(), DateTime.utc(2026, 6, 29, 15));
      }

      verify(sync);
      sync.dispose();
      offline = true;
      final reopened = open();
      addTearDown(reopened.dispose);
      await reopened.syncNow();
      expect(reopened.errors, contains(reopened.subscriptions.single.id));
      verify(reopened);
    },
  );

  test(
    'failed feed refresh retains the last good events across restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      FlutterSecureStorage.setMockInitialValues({});
      var offline = false;
      final client = MockClient(
        (_) async => offline
            ? http.Response('unavailable', 503)
            : http.Response(
                _feed('''
BEGIN:VEVENT
UID:cached
DTSTART;VALUE=DATE:20260404
SUMMARY:Cached event
END:VEVENT'''),
                200,
              ),
      );
      final sync = CalendarSync(prefs, client, () => [], now: () => now);
      await sync.addSubscription(
        'Sample ICS',
        Uri.parse('https://example.com/test.ics'),
        0xff123456,
      );
      final id = sync.subscriptions.single.id;
      expect(sync.events.single.title, 'Cached event');
      sync.dispose();

      offline = true;
      final reopened = CalendarSync(prefs, client, () => [], now: () => now);
      addTearDown(reopened.dispose);
      expect(reopened.events.single.title, 'Cached event');
      await reopened.retrySubscription(id);
      expect(reopened.events.single.title, 'Cached event');
      expect(reopened.errors[id], 'Could not sync the calendar feed.');
      offline = false;
      await reopened.retrySubscription(id);
      expect(reopened.errors, isEmpty);
    },
  );
}
