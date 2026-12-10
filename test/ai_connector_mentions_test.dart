// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/ai_notifier.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/data/mcp/mcp_client.dart';
import 'package:markbit/data/mcp/mcp_connectors.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/domain/ai/ai_client.dart';
import 'package:markbit/features/ai/ai_panel.dart';
import 'package:markbit/features/ai/composer_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _monday = McpServer(
  'monday',
  'monday.com',
  'https://mcp.monday.example/mcp',
  brand: 'monday',
);
const _linear = McpServer(
  'linear',
  'Linear',
  'https://mcp.linear.example/mcp',
  brand: 'linear',
);
const _boards = McpTool('list_boards', 'List boards', {'type': 'object'}, true);
const _issues = McpTool('list_issues', 'List issues', {'type': 'object'}, true);

class _MemoryStore implements McpStore {
  McpSettings saved = const McpSettings(
    connections: {
      'monday': McpConnection(_monday, [_boards]),
      'linear': McpConnection(_linear, [_issues]),
    },
  );

  @override
  Future<McpSettings> read() async => saved;

  @override
  Future<void> write(McpSettings settings) async => saved = settings;
}

/// Answers at once and records what each request offered.
class _Model extends AiClient {
  _Model() : super(baseUrl: 'https://model.example/v1', model: 'test');
  final tools = <List<AiToolDefinition>>[];
  final messages = <List<ChatMessage>>[];

  @override
  Stream<AiChatEvent> streamWithTools(
    List<ChatMessage> messages, {
    required List<AiToolDefinition> tools,
    Object toolChoice = 'auto',
  }) async* {
    this.tools.add(tools);
    this.messages.add(List.of(messages));
    yield const AiTextDelta('Done');
  }

  @override
  Stream<String> streamChat(List<ChatMessage> messages) async* {
    this.messages.add(List.of(messages));
    yield 'Done';
  }
}

Future<_Model> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(700, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final model = _Model();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      aiModelsProvider.overrideWith((ref) async => []),
      mcpStoreProvider.overrideWithValue(_MemoryStore()),
      initialLibraryProvider.overrideWithValue(
        const LibrarySnapshot(
          notes: [],
          notebooks: [Notebook(id: 'inbox', name: 'Inbox', isInbox: true)],
          tags: [],
          templates: [],
          isFresh: false,
        ),
      ),
      aiClientFactoryProvider.overrideWithValue((_, _) => model),
    ],
  );
  addTearDown(container.dispose);
  await container.read(mcpProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.build(Palettes.dark),
        localizationsDelegates: const [AppStrings.delegate],
        home: Scaffold(
          body: AiPanel(
            noteId: 'note',
            noteContext: () => '',
            onInsert: (_) {},
            onClose: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return model;
}

/// Which connectors' tools a request offered, by server name.
Set<String> _servers(List<AiToolDefinition> tools) => {
  for (final t in tools)
    if (t.description.startsWith('monday.com'))
      'monday.com'
    else if (t.description.startsWith('Linear'))
      'Linear',
};

Future<void> _send(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Send'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('the toolbar shows connected services and adds one as @', (
    tester,
  ) async {
    final model = await _pump(tester);
    final badge = find.byKey(const ValueKey('ai-connectors'));
    expect(badge, findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('ai-input')),
      'Show my boards',
    );
    await tester.tap(badge);
    await tester.pumpAndSettle();
    expect(find.text('Linear'), findsOneWidget);
    expect(find.text('Manage connectors'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-connector-monday')));
    await tester.pumpAndSettle();

    final chip = find.descendant(
      of: find.byKey(const ValueKey('ai-input')),
      matching: find.byType(TokenChip),
    );
    expect(chip, findsOneWidget);
    expect(tester.widget<TokenChip>(chip).token.connector, isTrue);

    await _send(tester);
    // Only the mentioned connector's tools are offered, with a hint.
    expect(_servers(model.tools.single), {'monday.com'});
    expect(
      model.messages.single.any(
        (m) =>
            m.role == ChatRole.system &&
            m.content.contains('selected these connectors: monday.com'),
      ),
      isTrue,
    );
  });

  testWidgets('@ suggests connectors before notes', (tester) async {
    final model = await _pump(tester);
    await tester.enterText(find.byKey(const ValueKey('ai-input')), '@lin');
    await tester.pump();
    expect(find.text('Connectors and notes'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final chip = tester.widget<TokenChip>(
      find.descendant(
        of: find.byKey(const ValueKey('ai-input')),
        matching: find.byType(TokenChip),
      ),
    );
    expect(chip.token.label, 'Linear');

    await _send(tester);
    expect(_servers(model.tools.single), {'Linear'});
  });

  testWidgets('a typed @name counts; no mention offers every connector', (
    tester,
  ) async {
    final model = await _pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('ai-input')),
      'Ask @monday.com about boards',
    );
    await tester.pump();
    await _send(tester);
    expect(_servers(model.tools.last), {'monday.com'});

    await tester.enterText(
      find.byKey(const ValueKey('ai-input')),
      'Anything new?',
    );
    await tester.pump();
    await _send(tester);
    expect(_servers(model.tools.last), {'monday.com', 'Linear'});
  });
}
