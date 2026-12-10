import 'dart:convert';
import 'package:markbit/application/ai_notifier.dart';
import 'package:markbit/domain/ai/ai_client.dart';
import 'package:markbit/domain/ai/ai_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markbit/features/settings/connections/ai_provider_detail.dart';
import 'package:markbit/features/settings/connections/connection_detail_dialog.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/repository/settings_store.dart';
import 'package:markbit/features/settings/settings_dialog.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReplyClient extends AiClient {
  _ReplyClient() : super(baseUrl: 'http://test', model: 'test');
  @override
  Stream<String> streamChat(List<ChatMessage> messages) =>
      Stream.value('Reply');
  @override
  void close() {}
}

class _CatalogClient extends AiClient {
  _CatalogClient(String baseUrl, String key)
    : super(baseUrl: baseUrl, apiKey: key, model: '');

  @override
  Future<List<AiModel>> models() async {
    if (apiKey == 'invalid-key') throw AiException('Rejected invalid-key');
    return [
      AiModel(
        id: baseUrl.contains('openrouter') ? 'router/model' : 'openai-model',
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const router = 'https://openrouter.ai/api/v1';
  const openai = 'https://api.openai.com/v1';
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });
  test(
    'legacy key moves only to its configured provider and stays out of preferences',
    () async {
      final store = SettingsStore(prefs);
      await store.save(const AppSettings(aiBaseUrl: router));
      await prefs.setString('secret_ai_api_key', 'router-secret');
      await store.initialize();
      expect(store.aiApiKeyFor(router), 'router-secret');
      expect(store.aiApiKeyFor(openai), isEmpty);
      expect(prefs.containsKey('secret_ai_api_key'), isFalse);
      expect(
        await const FlutterSecureStorage().read(key: 'secret_ai_api_key'),
        isNull,
      );
      expect(
        prefs.getKeys().any((k) => '${prefs.get(k)}'.contains('router-secret')),
        isFalse,
      );
    },
  );
  test(
    'independent keys survive restart, rapid writes, deletion and normalized URLs',
    () async {
      final store = SettingsStore(prefs);
      await store.initialize();
      await Future.wait([
        store.setAiApiKey('router-secret', baseUrl: router),
        store.setAiApiKey('openai-secret', baseUrl: openai),
      ]);
      final loaded = SettingsStore(prefs);
      await loaded.initialize();
      expect(loaded.aiApiKeyFor('$router/'), 'router-secret');
      expect(loaded.aiApiKeyFor('https://API.OPENAI.COM/v1'), 'openai-secret');
      expect(loaded.aiApiKeyFor('https://another.host/v1'), isEmpty);
      await loaded.setAiApiKey('', baseUrl: router);
      final again = SettingsStore(prefs);
      await again.initialize();
      expect(again.aiApiKeyFor(router), isEmpty);
      expect(again.aiApiKeyFor(openai), 'openai-secret');
      expect(
        jsonDecode(
          (await const FlutterSecureStorage().read(key: 'secret_ai_keys_v2'))!,
        ).length,
        1,
      );
    },
  );
  test('conversation models are scoped to the selected provider', () {
    final chat = AiConversation(
      id: 'chat',
      title: 'Chat',
      model: 'router/model',
      modelEndpoint: router,
    );
    expect(
      chat.effectiveModel(
        const AppSettings(aiBaseUrl: router, aiModel: 'default'),
      ),
      'router/model',
    );
    expect(
      chat.effectiveModel(
        const AppSettings(aiBaseUrl: openai, aiModel: 'openai-model'),
      ),
      'openai-model',
    );
    expect(AiConversation.fromJson(chat.toJson()).modelEndpoint, router);
  });
  test(
    'requests send only the selected provider credential and model',
    () async {
      final store = SettingsStore(prefs);
      await store.initialize();
      await store.setAiApiKey('router-key', baseUrl: router);
      await store.setAiApiKey('openai-key', baseUrl: openai);
      await store.save(
        const AppSettings(aiBaseUrl: router, aiModel: 'router-default'),
      );
      final calls = <(String, String, String)>[];
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          settingsStoreProvider.overrideWithValue(store),
          aiClientFactoryProvider.overrideWithValue((s, key) {
            calls.add((s.aiBaseUrl, s.aiModel, key));
            return _ReplyClient();
          }),
        ],
      );
      final listener = container.listen(aiProvider('note'), (_, _) {});
      addTearDown(listener.close);
      addTearDown(container.dispose);
      final ai = container.read(aiProvider('note').notifier);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      ai.configure(model: 'router-selected');
      ai.send('Hello');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      container
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(aiBaseUrl: openai, aiModel: 'openai-model'),
          );
      ai.send('Hello again');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls, [
        (router, 'router-selected', 'router-key'),
        (openai, 'openai-model', 'openai-key'),
      ]);
    },
  );
  testWidgets(
    'settings validate provider switches and preserve independent keys and models',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = SettingsStore(prefs);
      await store.initialize();
      await store.save(
        const AppSettings(aiBaseUrl: router, aiModel: 'router/model'),
      );
      await store.setAiApiKey('router-secret', baseUrl: router);
      await store.setAiApiKey('openai-secret', baseUrl: openai);
      await store.setAiModelFor(openai, 'openai-model');
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          settingsStoreProvider.overrideWithValue(store),
          aiModelsProvider.overrideWith((ref) async => []),
          aiClientFactoryProvider.overrideWithValue(
            (settings, key) => _CatalogClient(settings.aiBaseUrl, key),
          ),
          openRouterHttpClientProvider.overrideWithValue(
            () => MockClient((request) async {
              expect(request.url.path, '/api/v1/key');
              expect(request.headers['authorization'], 'Bearer router-secret');
              return http.Response('{"data":{}}', 200);
            }),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.build(Palettes.light),
            home: const Scaffold(body: SettingsView(initialTab: 2)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final detail = find.byType(ConnectionDetailDialog);
      final keyField = find.byKey(const ValueKey('provider-api-key'));
      String savedInput() =>
          tester.widget<TextFormField>(keyField).controller!.text;
      Future<void> open(String provider) async {
        final card = find.byKey(ValueKey('connection-$provider'));
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();
      }

      Future<void> connect() async {
        final button = find.descendant(
          of: detail,
          matching: find.text('Connect'),
        );
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      Future<void> close() async {
        await tester.tap(
          find.descendant(of: detail, matching: find.byTooltip('Close')),
        );
        await tester.pumpAndSettle();
      }

      await open('OpenAI');
      expect(savedInput(), 'openai-secret');
      expect(container.read(settingsProvider).aiBaseUrl, router);
      await tester.enterText(keyField, 'invalid-key');
      await connect();
      expect(find.text('Rejected ••••'), findsOneWidget);
      expect(container.read(settingsProvider).aiBaseUrl, router);
      expect(store.aiApiKeyFor(openai), 'openai-secret');

      await tester.enterText(keyField, 'new-openai-secret');
      await connect();
      expect(find.text('Provider connected.'), findsOneWidget);
      expect(container.read(settingsProvider).aiBaseUrl, openai);
      expect(container.read(settingsProvider).aiModel, 'openai-model');
      await close();

      await open('OpenRouter');
      expect(savedInput(), 'router-secret');
      await connect();
      expect(container.read(settingsProvider).aiBaseUrl, router);
      expect(container.read(settingsProvider).aiModel, 'router/model');
      expect(store.aiApiKeyFor(openai), 'new-openai-secret');
      await close();

      await open('DeepSeek');
      expect(savedInput(), isEmpty);
      expect(container.read(settingsProvider).aiBaseUrl, router);
      expect(tester.takeException(), isNull);
    },
  );
}
