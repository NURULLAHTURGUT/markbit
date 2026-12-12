import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:markbit/application/calendar_sync.dart';
import 'package:markbit/core/widgets/brand_logo.dart';
import 'package:markbit/data/integrations/caldav.dart';
import 'package:markbit/data/integrations/calendar_source.dart';
import 'package:markbit/data/integrations/google_oauth.dart';
import 'package:markbit/data/integrations/microsoft_calendar.dart';
import 'package:markbit/data/integrations/task_calendar.dart';
import 'package:markbit/features/settings/connections/ai_provider_presets.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _success = 'You can return to Markbit';
const _failure = 'Could not finish';
final _now = DateTime.utc(2026, 12, 9);

class _RealLoopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all catalogue brands resolve to bundled SVGs', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final brands = {
      ...Brand.values,
      ...aiProviderPresets.map((preset) => preset.brand),
    };
    final known = manifest.listAssets().toSet();
    for (final brand in brands) {
      expect(known, contains(brand.assetPath), reason: brand.name);
      expect(
        await rootBundle.loadString(brand.assetPath),
        contains('<svg'),
        reason: brand.name,
      );
    }
  });

  test(
    'Microsoft desktop OAuth exchanges PKCE code and syncs paged calendars',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final callback = HttpOverrides.runWithHttpOverrides(
        () => IOClient(HttpClient()),
        _RealLoopback(),
      );
      addTearDown(callback.close);
      Uri? login;
      var refreshes = 0;
      final client = MockClient((request) async {
        if (request.url.host == 'login.microsoftonline.com') {
          expect(request.method, 'POST');
          expect(request.url.path, '/common/oauth2/v2.0/token');
          final form = request.bodyFields;
          expect(form['client_id'], 'markbit-test-client');
          expect(form['scope'], microsoftCalendarScopes);
          expect(form, isNot(contains('client_secret')));
          if (form['grant_type'] == 'refresh_token') {
            expect(form['refresh_token'], 'offline');
            refreshes++;
            return http.Response(
              '{"access_token":"renewed","refresh_token":"rotated","expires_in":3600}',
              200,
            );
          }
          expect(form['grant_type'], 'authorization_code');
          expect(form['code'], 'accepted');
          expect(form['redirect_uri'], login!.queryParameters['redirect_uri']);
          expect(
            pkceChallenge(form['code_verifier']!),
            login!.queryParameters['code_challenge'],
          );
          return http.Response(
            '{"access_token":"initial","refresh_token":"offline","expires_in":3600}',
            200,
          );
        }
        expect(request.url.host, 'graph.microsoft.com');
        expect(request.headers['prefer'], 'outlook.timezone="UTC"');
        final path = request.url.path;
        if (path == '/v1.0/me') {
          return http.Response(
            '{"userPrincipalName":"owner@example.test"}',
            200,
          );
        }
        if (path == '/v1.0/me/calendars') {
          if (request.url.queryParameters['page'] == '2') {
            return http.Response(
              '{"value":[{"id":"other/2","name":"Team"}]}',
              200,
            );
          }
          return http.Response('''
          {"value":[{"id":"main","name":"Personal","isDefaultCalendar":true}],
           "@odata.nextLink":"https://graph.microsoft.com/v1.0/me/calendars?page=2"}
        ''', 200);
        }
        if (path == '/v1.0/me/calendarView') {
          expect(
            request.url.queryParameters,
            containsPair('startDateTime', startsWith('2026-08-')),
          );
          expect(request.url.queryParameters, contains('endDateTime'));
          if (request.headers['authorization'] == 'Bearer initial') {
            return http.Response('Unauthorized', 401);
          }
          expect(request.headers['authorization'], 'Bearer renewed');
          return http.Response('''
          {"value":[{"id":"one","subject":"Outlook event","isAllDay":true,
            "start":{"dateTime":"2026-12-10T00:00:00.0000000","timeZone":"UTC"},
            "end":{"dateTime":"2026-12-11T00:00:00.0000000","timeZone":"UTC"}}]}
        ''', 200);
        }
        expect(request.url.pathSegments, [
          'v1.0',
          'me',
          'calendars',
          'other/2',
          'calendarView',
        ]);
        return http.Response('{"value":[]}', 200);
      });
      final sync = CalendarSync(
        prefs,
        client,
        () => [],
        now: () => _now,
        microsoftClientId: 'markbit-test-client',
      );
      addTearDown(sync.dispose);
      await sync.connectMicrosoft(
        successPage: _success,
        failedPage: _failure,
        openBrowser: (uri) async {
          login = uri;
          expect(uri.path, '/common/oauth2/v2.0/authorize');
          expect(uri.queryParameters['scope'], microsoftCalendarScopes);
          expect(uri.queryParameters['code_challenge_method'], 'S256');
          expect(uri.queryParameters['response_type'], 'code');
          final redirect = Uri.parse(uri.queryParameters['redirect_uri']!);
          expect(redirect.host, 'localhost');
          expect(redirect.path, '/');
          final wrong = await callback.get(
            redirect.replace(
              queryParameters: {'state': 'wrong', 'code': 'ignored'},
            ),
          );
          expect(wrong.statusCode, 400);
          final received = await callback.get(
            redirect.replace(
              queryParameters: {
                'state': uri.queryParameters['state']!,
                'code': 'accepted',
              },
            ),
          );
          expect(received.statusCode, 200);
          return true;
        },
      );
      const kind = CalendarAccountKind.outlook;
      expect(sync.errors, isEmpty);
      expect(sync.accountFor(kind)!.label, 'owner@example.test');
      expect(sync.accountFor(kind)!.calendars.map((cal) => cal.name), [
        'Personal',
        'Team',
      ]);
      expect(refreshes, 1);
      expect(sync.events.single.start, DateTime(2026, 12, 10));
      expect(sync.events.single.allDay, isTrue);
      expect(
        prefs.getString('calendar_integrations_v1'),
        isNot(contains('rotated')),
      );
      final reopened = CalendarSync(prefs, client, () => [], now: () => _now);
      addTearDown(reopened.dispose);
      expect(reopened.events.single.title, 'Outlook event');
      await sync.setAccountCalendarVisible(kind, 'main', false);
      expect(sync.events, isEmpty);
      await sync.disconnectAccount(kind);
      expect(sync.accountFor(kind), isNull);
      expect(
        await const FlutterSecureStorage().read(
          key: 'calendar_account_outlook_v1',
        ),
        isNull,
      );
    },
  );

  test(
    'CalDAV discovers principal, home and VEVENT collections and reads REPORT',
    () async {
      final requests = <String>[];
      final client = MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        expect(
          request.headers['authorization'],
          'Basic ${base64Encode(utf8.encode('alice:test-pass'))}',
        );
        switch (request.url.path) {
          case '/.well-known/caldav':
            return http.Response('', 301, headers: {'location': '/dav/'});
          case '/dav/':
            expect(request.body, contains('current-user-principal'));
            return _dav(
              '<d:current-user-principal><d:href>/users/alice/</d:href></d:current-user-principal>',
            );
          case '/users/alice/':
            return _dav(
              '<cal:calendar-home-set><d:href>/calendars/alice/</d:href></cal:calendar-home-set>',
            );
          case '/calendars/alice/':
            expect(request.headers['depth'], '1');
            return http.Response(
              _multi('''
            ${_prop('/calendars/alice/', '<d:resourcetype><d:collection/></d:resourcetype>')}
            ${_prop('/calendars/alice/work%20week/', '''
              <d:displayname>Work &amp; school</d:displayname>
              <d:resourcetype><d:collection/><cal:calendar/></d:resourcetype>
              <cal:supported-calendar-component-set><cal:comp name="VEVENT"/></cal:supported-calendar-component-set>
              <apple:calendar-color>#112233FF</apple:calendar-color>
            ''')}
            ${_prop('/tasks/', '''
              <d:resourcetype><cal:calendar/></d:resourcetype>
              <cal:supported-calendar-component-set><cal:comp name="VTODO"/></cal:supported-calendar-component-set>
            ''')}
            ${_prop('/failed/', '<d:resourcetype><cal:calendar/></d:resourcetype>', '404 Not Found')}
          '''),
              207,
            );
          case '/calendars/alice/work%20week/':
            expect(request.method, 'REPORT');
            expect(request.body, contains('start="20261208T000000Z"'));
            return _dav('''
<cal:calendar-data><![CDATA[BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:one
DTSTART:20261210T100000Z
DTEND:20261210T110000Z
SUMMARY:CalDAV event
END:VEVENT
END:VCALENDAR
]]></cal:calendar-data>''');
        }
        throw StateError(request.url.toString());
      });
      final api = CalDavApi(
        client,
        Uri.https('calendar.example.test', '/'),
        'alice',
        'test-pass',
      );
      final calendars = await api.calendars();
      expect(calendars.single.name, 'Work & school');
      expect(calendars.single.color, 0xff112233);
      final events = await api.events(
        calendars.single,
        CalendarRange(_now, _now.add(const Duration(days: 5))),
      );
      expect(events.single.title, 'CalDAV event');
      expect(events.single.source, 'Work & school');
      expect(requests, [
        'PROPFIND /.well-known/caldav',
        'PROPFIND /dav/',
        'PROPFIND /users/alice/',
        'PROPFIND /calendars/alice/',
        'REPORT /calendars/alice/work%20week/',
      ]);
    },
  );

  test(
    'CalDAV REPORT applies a change to this and future meetings even when the anchor is outside the view',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'REPORT');
        return _dav('''<cal:calendar-data><![CDATA[BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:weekly
RECURRENCE-ID;RANGE=THISANDFUTURE:20261202T100000Z
DTSTART:20261202T140000Z
DURATION:PT90M
END:VEVENT
BEGIN:VEVENT
UID:weekly
DTSTART:20261125T100000Z
RRULE:FREQ=WEEKLY;COUNT=4
SUMMARY:Team
END:VEVENT
END:VCALENDAR
]]></cal:calendar-data>''');
      });
      final api = CalDavApi(
        client,
        Uri.https('calendar.example.test', '/'),
        'alice',
        'test-pass',
      );
      final events = await api.events(
        const AccountCalendar(
          'https://calendar.example.test/cal/',
          'Office',
          0,
        ),
        CalendarRange(_now, DateTime.utc(2026, 12, 20)),
      );
      expect(events.map((e) => e.start.toUtc()), [
        DateTime.utc(2026, 12, 9, 14),
        DateTime.utc(2026, 12, 16, 14),
      ]);
      expect(events.last.end.toUtc(), DateTime.utc(2026, 12, 16, 15, 30));
      expect(events.last.title, 'Team');
    },
  );

  test(
    'CalDAV never forwards credentials to another origin during discovery',
    () async {
      final api = CalDavApi(
        MockClient((request) async {
          expect(request.url.host, 'first.example.test');
          return http.Response(
            '',
            307,
            headers: {'location': 'https://other.example.test/'},
          );
        }),
        Uri.https('first.example.test', '/'),
        'alice',
        'test-pass',
      );
      await expectLater(
        api.calendars(),
        throwsA(isA<CalendarConnectionException>()),
      );
    },
  );

  test(
    'Google requests calendar write access only for a push authorization',
    () {
      Uri authorize(bool push) => googleAuthorizationUrl(
        clientId: 'markbit',
        redirect: Uri.parse('http://127.0.0.1:4090/oauth2/callback'),
        state: 'state',
        verifier: 'verifier',
        pushTasks: push,
      );
      expect(authorize(false).queryParameters['scope']!.split(' '), [
        'openid',
        'email',
        'https://www.googleapis.com/auth/calendar.readonly',
      ]);
      expect(
        authorize(true).queryParameters['scope']!.split(' '),
        contains(googleEventsScope),
      );
    },
  );

  test(
    'Google only replaces the read token after the same account grants task access',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final callback = HttpOverrides.runWithHttpOverrides(
        () => IOClient(HttpClient()),
        _RealLoopback(),
      );
      addTearDown(callback.close);
      final posted = <String>[];
      final credentials = MockClient((request) async {
        if (request.url.host == 'oauth2.googleapis.com') {
          final code = request.bodyFields['code']!;
          return http.Response(
            jsonEncode({
              'access_token': code,
              'refresh_token': 'refresh-$code',
              'expires_in': 3600,
              'scope': code == 'read'
                  ? googleCalendarScope
                  : '$googleCalendarScope $googleEventsScope',
            }),
            200,
          );
        }
        final auth = request.headers['authorization'];
        if (request.url.host == 'openidconnect.googleapis.com') {
          final wrong = auth == 'Bearer other';
          return http.Response(
            jsonEncode({
              'sub': wrong ? 'other-id' : 'same-id',
              'email': wrong ? 'other@example.test' : 'name@example.test',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/calendarList')) {
          return http.Response(
            '{"items":[{"id":"destination","accessRole":"owner"}]}',
            200,
          );
        }
        if (request.method == 'POST') {
          posted.add(auth!);
          return http.Response('', 204);
        }
        return http.Response('{"items":[]}', 200);
      });
      final sync = CalendarSync(
        prefs,
        credentials,
        () => [TaskCalendarEvent('task:one', 'Task one', _now, allDay: true)],
        now: () => _now,
      );
      addTearDown(sync.dispose);

      Future<bool> Function(Uri) browser(String code) => (uri) async {
        final readOnly = code == 'read';
        expect(
          uri.queryParameters['scope']!.contains(googleEventsScope),
          !readOnly,
        );
        expect(
          uri.queryParameters['login_hint'],
          readOnly ? isNull : 'name@example.test',
        );
        final redirect = Uri.parse(uri.queryParameters['redirect_uri']!);
        expect(redirect.host, '127.0.0.1');
        final received = await callback.get(
          redirect.replace(
            queryParameters: {
              'state': uri.queryParameters['state']!,
              'code': code,
            },
          ),
        );
        expect(received.statusCode, 200);
        return true;
      };

      await sync.connect(
        'desktop-id',
        '',
        successPage: _success,
        failedPage: _failure,
        openBrowser: browser('read'),
      );
      expect(sync.account, 'name@example.test');
      expect(sync.googleCanPush, isFalse);
      expect(posted, isEmpty);

      await sync.setPushTarget('destination', openBrowser: browser('other'));
      expect(sync.pushTarget, isNull);
      expect(sync.googleCanPush, isFalse);
      expect(
        sync.errors[CalendarSync.googleError],
        contains('already connected'),
      );
      expect(posted, isEmpty);

      await sync.setPushTarget('destination', openBrowser: browser('write'));
      expect(sync.errors, isEmpty);
      expect(sync.googleCanPush, isTrue);
      expect(sync.pushTarget, 'destination');
      expect(posted, ['Bearer write']);
    },
  );
}

String _multi(String responses) => '''
<d:multistatus xmlns:d="DAV:" xmlns:cal="urn:ietf:params:xml:ns:caldav"
 xmlns:apple="http://apple.com/ns/ical/">$responses</d:multistatus>''';

String _prop(String path, String properties, [String status = '200 OK']) =>
    '<d:response><d:href>$path</d:href><d:propstat><d:prop>$properties</d:prop>'
    '<d:status>HTTP/1.1 $status</d:status></d:propstat></d:response>';

http.Response _dav(String properties) =>
    http.Response(_multi(_prop('/', properties)), 207);
