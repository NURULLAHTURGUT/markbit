import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:markbit/application/calendar_sync.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/widgets/kit/button.dart';
import 'package:markbit/data/integrations/google_oauth.dart';
import 'package:markbit/data/integrations/openrouter_oauth.dart';
import 'package:markbit/domain/ai/ai_client.dart';
import 'package:markbit/features/settings/settings_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

void main() {
  test(
    'OpenRouter authorizes on loopback with state and exchanges with S256',
    () async {
      final callbackClient = HttpOverrides.runWithHttpOverrides(
        () => IOClient(HttpClient()),
        _LoopbackHttpOverrides(),
      );
      addTearDown(callbackClient.close);
      late Uri authUrl;
      final oauth = OpenRouterOAuth(
        MockClient((request) async {
          expect(request.method, 'POST');
          expect(
            request.url,
            Uri.parse('https://openrouter.ai/api/v1/auth/keys'),
          );
          expect(request.headers['content-type'], contains('application/json'));
          final json = jsonDecode(request.body) as Map<String, dynamic>;
          expect(json['code'], 'authorization-code');
          expect(json['code_challenge_method'], 'S256');
          expect(
            pkceChallenge(json['code_verifier'] as String),
            authUrl.queryParameters['code_challenge'],
          );
          return http.Response('{"key":"test-openrouter-key"}', 200);
        }),
      );

      final key = await oauth.authorize(
        (url) async {
          authUrl = url;
          expect(url.origin, 'https://openrouter.ai');
          expect(url.path, '/auth');
          expect(url.queryParameters['code_challenge_method'], 'S256');
          expect(
            url.queryParameters['code_challenge'],
            matches(r'^[\w-]{43}$'),
          );
          final callback = Uri.parse(url.queryParameters['callback_url']!);
          expect(callback.host, 'localhost');
          expect(callback.path, '/callback');
          final wrong = await callbackClient.get(
            callback.replace(
              queryParameters: {'code': 'wrong-code', 'state': 'wrong-state'},
            ),
          );
          expect(wrong.statusCode, 400);
          final accepted = await callbackClient.get(
            callback.replace(
              queryParameters: {
                'code': 'authorization-code',
                'state': url.queryParameters['state'],
              },
            ),
          );
          expect(accepted.statusCode, 200);
          return true;
        },
        successPage: 'Success',
        failedPage: 'Invalid callback',
      );

      expect(key, 'test-openrouter-key');
    },
  );

  test(
    'local detection handles running, empty, and unavailable model endpoints',
    () async {
      Future<List<String>?> detect(String body, int status) async {
        final models = await detectLocalAi(
          AiClient(
            baseUrl: 'http://localhost:11434/v1',
            model: '',
            createClient: () => MockClient((request) async {
              expect(request.method, 'GET');
              expect(
                request.url,
                Uri.parse('http://localhost:11434/v1/models'),
              );
              return http.Response(body, status);
            }),
          ),
        );
        return models?.map((model) => model.id).toList();
      }

      expect(await detect('{"data":[{"id":"local-model"}]}', 200), [
        'local-model',
      ]);
      expect(await detect('{"data":[]}', 200), isEmpty);
      expect(await detect('unavailable', 503), isNull);
      expect(await detect('{"unrelated":"service"}', 200), isNull);
    },
  );

  test(
    'public model catalogs require a separate authenticated chat check',
    () async {
      final client = AiClient(
        baseUrl: 'https://ollama.com/v1',
        apiKey: 'invalid-test-key',
        model: 'gpt-oss:20b',
        createClient: () => MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response('{"data":[{"id":"gpt-oss:20b"}]}', 200);
          }
          expect(request.method, 'POST');
          expect(request.url.path, '/v1/chat/completions');
          expect(request.headers['authorization'], 'Bearer invalid-test-key');
          final body = jsonDecode(request.body) as Map;
          expect(body['model'], 'gpt-oss:20b');
          expect(body['max_tokens'], 16);
          return http.Response('{"error":{"message":"Invalid API key"}}', 401);
        }),
      );
      expect((await client.models()).single.id, 'gpt-oss:20b');
      await expectLater(client.verifyChat(), throwsA(isA<AiException>()));
    },
  );

  Future<void> settings(
    WidgetTester tester,
    int tab, {
    double width = 1100,
    bool clients = false,
  }) async {
    tester.view.physicalSize = Size(width, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          if (clients) ...[
            googleDesktopCredentialsProvider.overrideWithValue(
              const GoogleCredentials('markbit-test-client', ''),
            ),
            microsoftDesktopClientIdProvider.overrideWithValue(
              'markbit-test-client',
            ),
          ],
        ],
        child: MaterialApp(
          theme: AppTheme.build(Palettes.dark),
          home: Scaffold(body: SettingsView(initialTab: tab)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'connection search filters by title and description and honors category',
    (tester) async {
      await settings(tester, 6);
      final search = find.byKey(const ValueKey('connection-search'));
      final google = find.byKey(const ValueKey('connection-Google Calendar'));
      final outlook = find.byKey(const ValueKey('connection-Outlook Calendar'));
      expect(google, findsOneWidget);
      expect(outlook, findsOneWidget);

      await tester.enterText(search, 'read-only');
      await tester.pumpAndSettle();
      expect(find.text('Any calendar (iCal / ICS feed)'), findsOneWidget);
      expect(google, findsNothing);
      expect(outlook, findsNothing);

      await tester.enterText(search, 'oUtLoOk');
      await tester.pumpAndSettle();
      expect(outlook, findsOneWidget);
      expect(google, findsNothing);

      await tester.enterText(search, '');
      await tester.tap(find.byKey(const ValueKey('connection-category')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Import'),
      );
      await tester.pumpAndSettle();
      expect(outlook, findsNothing);
      expect(find.text('Notion'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Notion search opens separate filtered import and AI catalogs', (
    t,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await settings(t, 0);
    await t.enterText(find.byKey(const ValueKey('settings-search')), 'Notion');
    await t.pumpAndSettle();
    expect(find.text('Integrations'), findsOneWidget);
    expect(find.text('Connectors'), findsOneWidget);
    await t.tap(find.text('Integrations'));
    await t.pumpAndSettle();
    expect(find.text('Notion'), findsWidgets);
    expect(find.text('Obsidian'), findsNothing);
    await t.tap(find.text('Connectors').first);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('connection-Notion')), findsOneWidget);
    expect(find.byKey(const ValueKey('connection-Linear')), findsNothing);
  });

  testWidgets('Google card opens detail and exposes a working feed form', (
    tester,
  ) async {
    await settings(tester, 6);
    await tester.tap(find.byKey(const ValueKey('connection-Google Calendar')));
    await tester.pumpAndSettle();
    expect(find.text('0 of 2 methods connected'), findsOneWidget);
    // The feed is the way to connect for now, so it comes first.
    expect(find.text('Calendar feed URL'), findsOneWidget);
    await tester.tap(find.text('Add feed'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid calendar feed URL.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (card, method, notice) in [
    (
      'Google Calendar',
      'Your account',
      'Google sign-in is coming soon. Until then, add your calendar with its secret iCal address.',
    ),
    (
      'Outlook Calendar',
      'Your Microsoft account',
      'Microsoft sign-in is coming soon. Until then, add a published ICS link.',
    ),
  ]) {
    testWidgets('$card says that account sign-in is coming soon', (
      tester,
    ) async {
      await settings(tester, 6);
      final entry = find.byKey(ValueKey('connection-$card'));
      expect(
        find.descendant(of: entry, matching: find.text('Sign-in coming soon')),
        findsOneWidget,
      );
      await tester.tap(entry);
      await tester.pumpAndSettle();
      final account = find.byKey(ValueKey('connection-method-$method'));
      expect(
        find.descendant(of: account, matching: find.text('Coming soon')),
        findsOneWidget,
      );
      await tester.tap(account);
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);
      final button = tester.widget<AppButton>(
        find.widgetWithText(AppButton, 'Coming soon'),
      );
      expect(button.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$card offers sign-in in a build with a client', (
      tester,
    ) async {
      await settings(tester, 6, clients: true);
      expect(find.text('Sign-in coming soon'), findsNothing);
      await tester.tap(find.byKey(ValueKey('connection-$card')));
      await tester.pumpAndSettle();
      expect(find.text('Coming soon'), findsNothing);
      final label = card == 'Google Calendar'
          ? 'Connect your Google Calendar account'
          : 'Connect your Microsoft account';
      final button = tester.widget<AppButton>(
        find.widgetWithText(AppButton, label),
      );
      expect(button.onPressed, isNotNull);
    });
  }

  testWidgets(
    'your own Google client still works while sign-in is on its way',
    (tester) async {
      await settings(tester, 6);
      await tester.tap(
        find.byKey(const ValueKey('connection-Google Calendar')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('connection-method-Your account')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use your own OAuth client'));
      await tester.pumpAndSettle();
      expect(find.text('OAuth client ID'), findsOneWidget);
      final connect = tester.widget<AppButton>(
        find.widgetWithText(AppButton, 'Connect with your OAuth client'),
      );
      expect(connect.onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'catalogue combines type and category filters and expands groups',
    (tester) async {
      await settings(tester, 6);
      final search = find.byKey(const ValueKey('connection-search'));
      final type = find.byKey(const ValueKey('connection-type'));
      final category = find.byKey(const ValueKey('connection-category'));
      final more = find.byKey(
        const ValueKey('connection-more-Calendars & meetings'),
      );

      expect(find.text('Calendar file (.ics)'), findsNothing);
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Calendar file (.ics)'), findsOneWidget);

      await tester.ensureVisible(type);
      await tester.tap(type);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Feed'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Any calendar (iCal / ICS feed)'), findsOneWidget);
      expect(find.text('CalDAV'), findsNothing);
      expect(find.text('Calendar file (.ics)'), findsNothing);

      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Import'),
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching connections.'), findsOneWidget);

      await tester.tap(type);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'All types'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(search, 'import vault');
      await tester.pumpAndSettle();
      expect(find.text('Obsidian'), findsOneWidget);
      expect(find.text('Evernote'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('connection cards and methods fit in compact settings', (
    tester,
  ) async {
    await settings(tester, 6, width: 375);
    await tester.tap(find.byKey(const ValueKey('connection-Google Calendar')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('connection-method-Secret iCal address')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add feed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
