import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markbit/application/ai_notifier.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/data/mcp/mcp_client.dart';
import 'package:markbit/data/mcp/mcp_connectors.dart';
import 'package:markbit/domain/ai/ai_client.dart';
import 'package:markbit/domain/ai/ai_tool_run.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = McpServer('fixture', 'Fixture', 'https://fixture.example/mcp');
const _read = McpTool('lookup', 'Find items', {'type': 'object'}, true);
const _write = McpTool('update', 'Update items', {'type': 'object'}, false);

class _MemoryStore implements McpStore {
  McpSettings saved = const McpSettings(
    connections: {
      'fixture': McpConnection(_server, [_read, _write]),
    },
  );

  @override
  Future<McpSettings> read() async => saved;

  @override
  Future<void> write(McpSettings settings) async {
    saved = settings;
  }
}

class _Connector extends McpController {
  final calls = <String>[];
  bool hold = false;
  bool cancelled = false;

  @override
  Future<Map<String, dynamic>> call(
    McpConnection owner,
    McpTool tool,
    Map<String, dynamic> arguments,
    McpOperation operation,
  ) async {
    operation.check();
    expect(owner.server.id, _server.id);
    expect(arguments, {'query': 'example'});
    calls.add(tool.name);
    if (hold) {
      final done = Completer<void>();
      operation.attach(() {
        cancelled = true;
        done.complete();
      });
      await done.future;
      operation.check();
    }
    return {
      'content': [
        {'type': 'text', 'text': 'fixture result'},
      ],
    };
  }
}

class _Model extends AiClient {
  _Model() : super(baseUrl: 'https://fixture-model.example/v1', model: 'test');
  final messagesByRequest = <List<ChatMessage>>[];
  final choices = <Object>[];
  bool continueCalling = false;

  @override
  Stream<AiChatEvent> streamWithTools(
    List<ChatMessage> messages, {
    required List<AiToolDefinition> tools,
    Object toolChoice = 'auto',
  }) async* {
    messagesByRequest.add(List.of(messages));
    choices.add(toolChoice);
    if (!continueCalling && messages.last.role == ChatRole.tool) {
      yield const AiTextDelta('Final reply');
      return;
    }
    final prompt = messages
        .lastWhere((message) => message.role == ChatRole.user)
        .content;
    final name = prompt.startsWith('Read') ? 'lookup' : 'update';
    final definition = tools.singleWhere(
      (tool) => tool.description.startsWith('Fixture · $name'),
    );
    yield AiToolCalls([
      AiToolCall('call-fixture', definition.name, '{"query":"example"}'),
    ]);
  }
}

Future<AiState> _until(
  ProviderContainer container,
  bool Function(AiState) accepts,
) async {
  final arrived = Completer<AiState>();
  final subscription = container.listen(aiProvider('note'), (_, next) {
    if (!arrived.isCompleted && accepts(next)) arrived.complete(next);
  }, fireImmediately: true);
  try {
    return await arrived.future.timeout(const Duration(seconds: 3));
  } finally {
    subscription.close();
  }
}

void main() {
  test('decodes split OpenAI tool deltas and sends tool-aware messages', () async {
    late Map request;
    final client = AiClient(
      baseUrl: 'https://mock-for-stream.example/v1',
      model: 'split-call',
      createClient: () => MockClient((incoming) async {
        request = jsonDecode(incoming.body) as Map;
        final frames = [
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c0","function":{"name":"look","arguments":"{\\"q\\":"}},{"index":1,"id":"c1","function":{"name":"second","arguments":"{}"}}]}}]}',
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"name":"up","arguments":"\\"value\\"}"}}]},"finish_reason":"tool_calls"}]}',
          'data: [DONE]',
          '',
        ];
        return http.Response(
          frames.join('\r\n\r\n'),
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }),
    );
    final events = await client
        .streamWithTools(
          [const ChatMessage(ChatRole.user, 'Find it')],
          tools: [
            const AiToolDefinition('lookup', 'Look up', {'type': 'object'}),
          ],
        )
        .toList();
    final calls = (events.single as AiToolCalls).calls;
    expect(request['tool_choice'], 'auto');
    expect((request['tools'] as List).single, {
      'type': 'function',
      'function': {
        'name': 'lookup',
        'description': 'Look up',
        'parameters': {'type': 'object'},
      },
    });
    expect(calls.map((call) => (call.id, call.name, call.arguments)), [
      ('c0', 'lookup', '{"q":"value"}'),
      ('c1', 'second', '{}'),
    ]);
    expect(
      ChatMessage(ChatRole.assistant, '', toolCalls: calls).toJson()['content'],
      isNull,
    );
    expect(
      const ChatMessage(ChatRole.tool, 'found', toolCallId: 'c0').toJson(),
      {'role': 'tool', 'content': 'found', 'tool_call_id': 'c0'},
    );
  });

  test(
    'falls back on HTTP 400 and remembers a model that succeeds without tools',
    () async {
      final offered = <bool>[];
      AiClient model() => AiClient(
        baseUrl: 'https://mock-tools-fallback.example/v1',
        model: 'the-model-without-tools',
        createClient: () => MockClient((incoming) async {
          final body = jsonDecode(incoming.body) as Map;
          final tools = body.containsKey('tools');
          offered.add(tools);
          if (tools) {
            return http.Response(
              '{"error":{"message":"tools are not supported"}}',
              400,
            );
          }
          return http.Response(
            '{"choices":[{"message":{"content":"Text reply"}}]}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      for (var turn = 0; turn < 2; turn++) {
        final events = await model()
            .streamWithTools(
              [const ChatMessage(ChatRole.user, 'Answer')],
              tools: [
                const AiToolDefinition('lookup', 'Look up', {'type': 'object'}),
              ],
            )
            .toList();
        expect((events.single as AiTextDelta).text, 'Text reply');
      }
      expect(offered, [true, false, false]);
    },
  );

  late ProviderContainer container;
  late AiNotifier notifier;
  late _Connector connector;
  late _MemoryStore store;
  late _Model model;
  const approvalPending = AiToolStatus.pending;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    store = _MemoryStore();
    connector = _Connector();
    model = _Model();
    container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        mcpStoreProvider.overrideWithValue(store),
        mcpProvider.overrideWith(() => connector),
        aiClientFactoryProvider.overrideWithValue((_, _) => model),
      ],
    );
    final sub = container.listen(aiProvider('note'), (_, _) {});
    addTearDown(() {
      sub.close();
      container.dispose();
    });
    await container.read(mcpProvider.future);
    notifier = container.read(aiProvider('note').notifier);
  });

  test(
    'denial prevents execution and allow-once forwards the result to the model',
    () async {
      notifier.send('Write an item');
      final awaiting = await _until(
        container,
        (state) =>
            state.items.lastOrNull?.toolRuns.lastOrNull?.status ==
            approvalPending,
      );
      final id = awaiting.items.last.toolRuns.single.id;
      expect(connector.calls, isEmpty);
      notifier.decideTool(id, AiToolApproval.deny);
      var completed = await _until(container, (state) => !state.busy);
      expect(completed.items.last.toolRuns.single.status, AiToolStatus.denied);
      expect(connector.calls, isEmpty);
      expect(model.messagesByRequest.last.last.role, ChatRole.tool);
      expect(model.messagesByRequest.last.last.content, contains('denied'));

      notifier.send('Write something else');
      final next = await _until(
        container,
        (state) =>
            state.items.lastOrNull?.toolRuns.lastOrNull?.status ==
            approvalPending,
      );
      notifier.decideTool(
        next.items.last.toolRuns.single.id,
        AiToolApproval.once,
      );
      completed = await _until(container, (state) => !state.busy);
      expect(connector.calls, ['update']);
      expect(completed.items.last.text, 'Final reply');
      expect(
        completed.items.last.toolRuns.single.result,
        contains('fixture result'),
      );
      expect(model.messagesByRequest.last.last.toolCallId, 'call-fixture');
      expect(
        model.messagesByRequest.last.last.content,
        contains('fixture result'),
      );
      expect(store.saved.connections['fixture']!.always, isEmpty);
    },
  );

  test(
    'always approval is scoped to a connector tool and read-only opt-in is separate',
    () async {
      notifier.send('Write now');
      final waiting = await _until(
        container,
        (state) =>
            state.items.lastOrNull?.toolRuns.lastOrNull?.status ==
            approvalPending,
      );
      notifier.decideTool(
        waiting.items.last.toolRuns.single.id,
        AiToolApproval.always,
      );
      await _until(container, (state) => !state.busy);
      expect(store.saved.connections['fixture']!.always, {'update'});

      notifier.send('Write again');
      await _until(container, (state) => !state.busy);
      expect(connector.calls, ['update', 'update']);

      await connector.autoReadOnly(true);
      notifier.send('Read the item');
      await _until(container, (state) => !state.busy);
      expect(connector.calls, ['update', 'update', 'lookup']);
    },
  );

  test(
    'stop drops pending approval and closes a running connector operation',
    () async {
      notifier.send('Write now');
      final waiting = await _until(
        container,
        (state) =>
            state.items.lastOrNull?.toolRuns.lastOrNull?.status ==
            approvalPending,
      );
      notifier.stop();
      notifier.decideTool(
        waiting.items.last.toolRuns.single.id,
        AiToolApproval.once,
      );
      expect(
        container.read(aiProvider('note')).items.last.toolRuns.single.status,
        AiToolStatus.cancelled,
      );
      expect(connector.calls, isEmpty);

      await connector.autoReadOnly(true);
      connector.hold = true;
      notifier.send('Read now');
      await _until(
        container,
        (state) =>
            state.items.lastOrNull?.toolRuns.lastOrNull?.status ==
            AiToolStatus.running,
      );
      notifier.stop();
      expect(connector.cancelled, isTrue);
      expect(
        container.read(aiProvider('note')).items.last.toolRuns.single.status,
        AiToolStatus.cancelled,
      );
    },
  );

  test(
    'limits model requests to eight and disallows a new tool on the final pass',
    () async {
      model.continueCalling = true;
      await connector.autoReadOnly(true);
      notifier.send('Read more');
      final state = await _until(container, (state) => !state.busy);
      expect(model.choices, hasLength(8));
      expect(model.choices.last, 'none');
      expect(connector.calls, List.filled(7, 'lookup'));
      expect(state.items.last.text, contains('step limit'));
    },
  );
}
