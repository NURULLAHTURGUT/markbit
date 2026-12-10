import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:markbit/application/ai_notifier.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/domain/ai/ai_activity.dart';
import 'package:markbit/domain/ai/ai_client.dart';
import 'package:markbit/domain/ai/ai_note_edit.dart';
import 'package:markbit/features/ai/ai_edit_card.dart';
import 'package:markbit/features/ai/ai_panel.dart';
import 'package:markbit/features/ai/model_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reasons first, then answers, like a reasoning model on OpenRouter.
class _ThinkingClient extends AiClient {
  _ThinkingClient(this.answer) : super(baseUrl: 'http://test', model: 'test');
  final String answer;
  final gate = Completer<void>();

  @override
  Stream<String> streamChat(List<ChatMessage> messages) async* {
    onReasoning?.call('Looking at the note.\n');
    onReasoning?.call('Planning five tasks.');
    await gate.future;
    yield answer;
  }

  @override
  void close() {}
}

const _tasks = '- [ ] One\n- [ ] Two';
String _proposal() =>
    'Done.\n```markbit-edit\n${jsonEncode({'operation': 'append', 'content': _tasks, 'summary': 'Add two tasks.'})}\n```';

void main() {
  test(
    'the client reports reasoning deltas separately from the answer',
    () async {
      final sse = [
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'reasoning': 'Thinking about it'},
            },
          ],
        })}',
        '',
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': 'Hello'},
              'finish_reason': 'stop',
            },
          ],
        })}',
        '',
        'data: [DONE]',
        '',
      ].join('\n');
      final client = AiClient(
        baseUrl: 'https://openrouter.ai/api/v1',
        model: 'm',
        apiKey: 'k',
        createClient: () => MockClient.streaming(
          (request, body) async => http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          ),
        ),
      );
      final thoughts = <String>[];
      client.onReasoning = thoughts.add;
      final text = await client.streamChat(const [
        ChatMessage(ChatRole.user, 'hi'),
      ]).join();
      expect(text, 'Hello');
      expect(thoughts, ['Thinking about it']);
    },
  );

  test('thoughts round-trip with their timing', () {
    const item = AiChatItem(
      role: ChatRole.assistant,
      text: 'Answer',
      thoughts: [AiThought(text: 'Plan', startMs: 10, endMs: 2010)],
      workedMs: 4000,
    );
    final back = AiChatItem.fromJson(item.toJson());
    expect(back.thoughts.single.text, 'Plan');
    expect(back.thoughts.single.durationMs(0), 2000);
    expect(back.workedMs, 4000);
  });

  test('model vendors come from the ID organisation, then the name', () {
    expect(ModelVendor.of('meta-llama/llama-3.3-70b').id, 'meta');
    expect(ModelVendor.of('nvidia/llama-3.1-nemotron-70b').id, 'nvidia');
    expect(ModelVendor.of('openai/gpt-4o').id, 'openai');
    expect(ModelVendor.of('anthropic/claude-sonnet').id, 'anthropic');
    expect(ModelVendor.of('z-ai/glm-4.6').id, 'zhipu');
    expect(ModelVendor.of('acme/muse-ember', 'Meta: Muse Ember').id, 'meta');
    expect(ModelVendor.of('acme/unknown').id, 'other');
    expect(ModelVendor.of('meta-llama/llama-3').brand, isNotNull);
  });

  test('patch diffs keep unchanged lines as context', () {
    final diff = lineDiff('## Tasks\n- [ ]', '## Tasks\n- [ ] One\n- [ ] Two');
    expect(diff.first.kind, DiffKind.context);
    expect(diff.where((l) => l.kind == DiffKind.removed).single.text, '- [ ]');
    expect(diff.where((l) => l.kind == DiffKind.added), hasLength(2));
  });

  group('panel', () {
    late ProviderContainer container;
    late List<_ThinkingClient> clients;
    String answer = 'The answer.';

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      clients = [];
      container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          aiModelsProvider.overrideWith((ref) async => []),
          aiClientFactoryProvider.overrideWithValue((_, _) {
            final c = _ThinkingClient(answer);
            clients.add(c);
            return c;
          }),
        ],
      );
    });
    tearDown(() => container.dispose());

    Future<void> pumpPanel(
      WidgetTester tester, {
      required String Function() body,
      required bool Function(String, String) apply,
    }) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.build(Palettes.dark),
            home: Scaffold(
              body: Align(
                alignment: Alignment.centerRight,
                child: AiPanel(
                  noteId: 'note',
                  noteContext: body,
                  noteBody: body,
                  onInsert: (_) {},
                  onClose: () {},
                  onApplyEdit: apply,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the work log streams reasoning, then folds to a summary', (
      tester,
    ) async {
      answer = 'The answer.';
      await pumpPanel(tester, body: () => 'Note', apply: (_, _) => true);
      await tester.enterText(find.byKey(const ValueKey('ai-input')), 'Hi');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump(const Duration(milliseconds: 100));
      // Live: the reasoning text shows under "Thinking".
      expect(find.byKey(const ValueKey('ai-work-log')), findsOneWidget);
      expect(find.textContaining('Planning five tasks.'), findsOneWidget);

      clients.single.gate.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      final item = container.read(aiProvider('note')).items.last;
      expect(item.thoughts.single.text, contains('Planning five tasks.'));
      expect(item.thoughts.single.open, isFalse);
      expect(item.workedMs, isNotNull);
      // Done: one quiet line that opens the timeline.
      expect(find.textContaining('Thought for'), findsOneWidget);
      expect(find.textContaining('Planning five tasks.'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ai-work-log')));
      await tester.pumpAndSettle();
      // Pure reasoning opens as one passage, not a nested "Thought" row.
      expect(find.textContaining('Thought for'), findsOneWidget);
      expect(find.text('Thought'), findsNothing);
      expect(
        find.textContaining('Planning five tasks.', findRichText: true),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('full access writes the edit without asking and can undo it', (
      tester,
    ) async {
      answer = _proposal();
      var body = 'Original';
      await pumpPanel(
        tester,
        body: () => body,
        apply: (expected, updated) {
          expect(expected, body);
          body = updated;
          return true;
        },
      );
      await tester.tap(find.byKey(const ValueKey('ai-permission')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-permission-full')));
      await tester.pumpAndSettle();
      expect(find.text('Full access'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('ai-input')), 'Tasks');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump(const Duration(milliseconds: 50));
      clients.single.gate.complete();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(body, 'Original\n\n$_tasks');
      expect(
        container.read(aiProvider('note')).items.last.edit!.status,
        AiEditStatus.applied,
      );
      expect(find.text('Note updated'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('ai-edit-undo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-edit-undo')));
      await tester.pumpAndSettle();
      expect(body, 'Original');
      expect(find.text('Change undone'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
