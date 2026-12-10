import '../../core/l10n/app_strings.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'ai_attachment.dart';
import 'ai_model.dart';

enum ChatRole { system, user, assistant, tool }

class ChatMessage {
  const ChatMessage(
    this.role,
    this.content, {
    this.attachments = const [],
    this.toolCalls = const [],
    this.toolCallId,
    this.reasoningDetails = const [],
  });
  final ChatRole role;
  final String content;
  final List<AiAttachment> attachments;
  final List<AiToolCall> toolCalls;
  final String? toolCallId;
  final List<Map<String, dynamic>> reasoningDetails;

  Map<String, dynamic> toJson() => {
    'role': role.name,
    'content': attachments.isEmpty
        ? (toolCalls.isNotEmpty && content.isEmpty ? null : content)
        : [
            {'type': 'text', 'text': content},
            for (final file in attachments) file.contentPart,
          ],
    if (toolCalls.isNotEmpty)
      'tool_calls': toolCalls.map((call) => call.toJson()).toList(),
    if (toolCallId != null) 'tool_call_id': toolCallId,
    if (reasoningDetails.isNotEmpty) 'reasoning_details': reasoningDetails,
  };
}

class AiToolCall {
  const AiToolCall(this.id, this.name, this.arguments);
  final String id;
  final String name;
  final String arguments;

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': 'function',
    'function': {'name': name, 'arguments': arguments},
  };
}

class AiToolDefinition {
  const AiToolDefinition(this.name, this.description, this.parameters);
  final String name;
  final String description;
  final Map<String, dynamic> parameters;

  Map<String, dynamic> toJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

sealed class AiChatEvent {
  const AiChatEvent();
}

class AiTextDelta extends AiChatEvent {
  const AiTextDelta(this.text);
  final String text;
}

class AiToolCalls extends AiChatEvent {
  const AiToolCalls(this.calls, {this.reasoningDetails = const []});
  final List<AiToolCall> calls;
  final List<Map<String, dynamic>> reasoningDetails;
}

class _ToolDelta {
  String? id;
  final name = StringBuffer();
  final arguments = StringBuffer();
}

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Local servers that respond with an empty model list are still available.
Future<List<AiModel>?> detectLocalAi(AiClient client) async {
  try {
    return await client.models().timeout(const Duration(seconds: 4));
  } on Exception {
    return null;
  } on TypeError {
    return null;
  }
}

/// Minimal streaming client for any OpenAI-compatible
/// `/chat/completions` endpoint (OpenAI, OpenRouter, Groq, Ollama,
/// LM Studio, llama.cpp server...).
class AiClient {
  AiClient({
    required this.baseUrl,
    required this.model,
    this.apiKey = '',
    this.idleTimeout = const Duration(minutes: 3),
    this.connectionTimeout = const Duration(minutes: 2),
    http.Client Function()? createClient,
  }) : _createClient = createClient ?? http.Client.new;

  final String baseUrl;
  final String model;
  final String apiKey;
  final Duration idleTimeout;
  final Duration connectionTimeout;
  int maxOutputTokens = 16384;
  final http.Client Function() _createClient;
  String? reasoningEffort;

  /// Receives the model's reasoning text as it streams (OpenRouter
  /// `reasoning`, DeepSeek-style `reasoning_content`), for the activity log.
  void Function(String text)? onReasoning;
  http.Client? _activeClient;
  static final _modelsWithoutTools = <(String, String)>{};

  void close() {
    _activeClient?.close();
    _activeClient = null;
  }

  bool get isConfigured => baseUrl.trim().isNotEmpty && model.trim().isNotEmpty;

  /// Refuses to send the API key over plain HTTP to another machine, where
  /// anyone on the network could read it. A local server on this computer
  /// and keyless endpoints (a LAN model server) are unaffected.
  void _requireSecureKey() {
    if (apiKey.isEmpty) return;
    final url = Uri.tryParse(baseUrl.trim());
    if (url == null) return;
    final local =
        url.scheme == 'http' &&
        const {'localhost', '127.0.0.1', '::1'}.contains(url.host);
    if (url.scheme == 'https' || local) return;
    throw AiException(
      trs('An API key is only sent over HTTPS. Use an https:// address.'),
    );
  }

  Future<List<AiModel>> models() async {
    _requireSecureKey();
    final client = _createClient();
    try {
      final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final anthropic = Uri.tryParse(base)?.host == 'api.anthropic.com';
      final response = await client
          .get(
            Uri.parse('$base/models'),
            headers: {
              if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
              if (anthropic) 'anthropic-version': '2023-06-01',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw AiException(_describeError(response.statusCode, response.body));
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      return (json['data'] as List)
          .map(
            (m) =>
                AiModel.fromJson(Map<String, dynamic>.from(m as Map), baseUrl),
          )
          .toList();
    } finally {
      client.close();
    }
  }

  /// A small authenticated request for providers with a public model catalog.
  Future<void> verifyChat() async {
    _requireSecureKey();
    final client = _createClient();
    try {
      final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final response = await client
          .post(
            Uri.parse('$base/chat/completions'),
            headers: {
              'Content-Type': 'application/json',
              if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': model,
              'stream': false,
              'max_tokens': 16,
              'messages': [
                const ChatMessage(ChatRole.user, 'Reply with OK').toJson(),
              ],
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw AiException(_describeError(response.statusCode, response.body));
      }
      final json = jsonDecode(response.body);
      final choices = json is Map ? json['choices'] : null;
      if (choices is! List || choices.isEmpty) {
        throw AiException(trs('The AI server returned an invalid response.'));
      }
    } finally {
      client.close();
    }
  }

  Stream<String> streamChat(List<ChatMessage> messages) => _stream(
    messages,
    const [],
    null,
  ).map((event) => (event as AiTextDelta).text);

  Stream<AiChatEvent> streamWithTools(
    List<ChatMessage> messages, {
    required List<AiToolDefinition> tools,
    Object toolChoice = 'auto',
  }) async* {
    final key = (baseUrl.trim().replaceAll(RegExp(r'/+$'), ''), model);
    final offered = _modelsWithoutTools.contains(key)
        ? const <AiToolDefinition>[]
        : tools;
    try {
      await for (final event in _stream(messages, offered, toolChoice)) {
        yield event;
      }
    } on _ToolsRejected catch (error) {
      if (messages.any((message) => message.role == ChatRole.tool)) {
        throw AiException(error.message);
      }
      // A plain 400 can also be caused by the prompt. Cache only if the same
      // request succeeds with the tool fields removed.
      yield* _stream(messages, const [], null);
      if (_modelsWithoutTools.length >= 256) {
        _modelsWithoutTools.remove(_modelsWithoutTools.first);
      }
      _modelsWithoutTools.add(key);
    }
  }

  Stream<AiChatEvent> _stream(
    List<ChatMessage> messages,
    List<AiToolDefinition> tools,
    Object? toolChoice,
  ) async* {
    if (!isConfigured) {
      throw AiException(
        trs('Set the API base URL and model in Settings first.'),
      );
    }
    _requireSecureKey();
    final client = _createClient();
    _activeClient = client;
    try {
      final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
      final request = http.Request('POST', Uri.parse('$base/chat/completions'))
        ..headers['Content-Type'] = 'application/json'
        ..headers['Accept'] = 'text/event-stream';
      if (apiKey.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $apiKey';
      }
      request.body = jsonEncode({
        'model': model,
        'stream': true,
        if (Uri.tryParse(baseUrl)?.host == 'openrouter.ai')
          'max_tokens': maxOutputTokens,
        'messages': messages.map((m) => m.toJson()).toList(),
        if (tools.isNotEmpty) ...{
          'tools': tools.map((tool) => tool.toJson()).toList(),
          'tool_choice': toolChoice,
        },
        if (reasoningEffort != null)
          if (Uri.tryParse(baseUrl)?.host == 'openrouter.ai')
            'reasoning': {'effort': reasoningEffort}
          else
            'reasoning_effort': reasoningEffort,
      });

      final response = await client.send(request).timeout(connectionTimeout);

      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString().timeout(idleTimeout);
        final message = _describeError(response.statusCode, body);
        if (response.statusCode == 400 && tools.isNotEmpty) {
          throw _ToolsRejected(message);
        }
        throw AiException(message);
      }

      var hadText = false;
      var hadReasoning = false;
      var done = false;
      String? finishReason;
      final toolDeltas = <int, _ToolDelta>{};
      final reasoningDetails = <int, Map<String, dynamic>>{};
      String? readContent(dynamic content) {
        if (content is String) return content;
        if (content is List) {
          return content
              .whereType<Map>()
              .map((part) => part['text'])
              .whereType<String>()
              .join();
        }
        return null;
      }

      String? frame(Map<String, dynamic> json) {
        if (json['error'] != null) {
          final error = json['error'];
          final detail = error is Map
              ? error['message']?.toString()
              : error.toString();
          throw AiException(
            trs('AI provider error: {detail}', {
              'detail': detail ?? trs('Unknown error'),
            }),
          );
        }
        final choices = json['choices'];
        if (choices is! List || choices.isEmpty || choices.first is! Map) {
          return null;
        }
        final choice = choices.first as Map;
        if (choice['finish_reason'] is String) {
          finishReason = choice['finish_reason'] as String;
        }
        final delta = choice['delta'] ?? choice['message'];
        if (delta is! Map) return null;
        if (delta['tool_calls'] case final List calls when tools.isNotEmpty) {
          for (final (position, value) in calls.indexed) {
            if (value is! Map) continue;
            final index = value['index'] as int? ?? position;
            if (index < 0 || index >= 64) {
              throw AiException('The model returned too many tool calls.');
            }
            final call = toolDeltas.putIfAbsent(index, _ToolDelta.new);
            if (value['id'] case final String id) call.id = id;
            if (value['function'] case final Map function) {
              if (function['name'] case final String name) {
                call.name.write(name);
              }
              if (function['arguments'] case final String args) {
                call.arguments.write(args);
              }
              if (call.name.length > 256 || call.arguments.length > 65536) {
                throw AiException('The model returned an oversized tool call.');
              }
            }
          }
        }
        if (delta['reasoning_details'] case final List details
            when tools.isNotEmpty) {
          for (final (position, value) in details.indexed) {
            if (value is! Map<String, dynamic>) continue;
            final index = value['index'] as int? ?? position;
            final entry = reasoningDetails.putIfAbsent(index, () => {});
            for (final field in value.entries) {
              entry[field.key] = switch ((
                field.key,
                entry[field.key],
                field.value,
              )) {
                (
                  'text' || 'summary' || 'data',
                  final String before,
                  final String after,
                ) =>
                  before + after,
                _ => field.value,
              };
            }
          }
        }
        hadReasoning =
            hadReasoning ||
            delta['reasoning'] != null ||
            delta['reasoning_details'] != null;
        final thought = switch (delta) {
          {'reasoning': final String text} => text,
          {'reasoning_content': final String text} => text,
          {'reasoning_details': final List details} =>
            details
                .whereType<Map>()
                .map((d) => d['text'] ?? d['summary'])
                .whereType<String>()
                .join(),
          _ => '',
        };
        if (thought.isNotEmpty) onReasoning?.call(thought);
        final content =
            readContent(delta['content']) ?? readContent(delta['refusal']);
        if (content != null && content.isNotEmpty) hadText = true;
        return content;
      }

      final type = response.headers['content-type'] ?? '';
      if (type.contains('application/json')) {
        final body = await response.stream.bytesToString().timeout(idleTimeout);
        final json = jsonDecode(body);
        if (json is! Map<String, dynamic>) {
          throw AiException(trs('The AI server returned an invalid response.'));
        }
        final content = frame(json);
        if (content != null && content.isNotEmpty) yield AiTextDelta(content);
        done = true;
      } else {
        final lines = response.stream
            .timeout(idleTimeout)
            .transform(utf8.decoder)
            .transform(const LineSplitter());
        final dataLines = <String>[];
        String? consume() {
          final data = dataLines.join('\n').trim();
          dataLines.clear();
          if (data.isEmpty) return null;
          if (data == '[DONE]') {
            done = true;
            return null;
          }
          try {
            final json = jsonDecode(data);
            return json is Map<String, dynamic> ? frame(json) : null;
          } on FormatException {
            return null;
          }
        }

        await for (final line in lines) {
          if (line.isEmpty) {
            final content = consume();
            if (content != null && content.isNotEmpty) {
              yield AiTextDelta(content);
            }
            if (done) break;
          } else if (line.startsWith('data:')) {
            dataLines.add(line.substring(5).trimLeft());
          }
        }
        if (!done && dataLines.isNotEmpty) {
          final content = consume();
          if (content != null && content.isNotEmpty) yield AiTextDelta(content);
        }
      }
      if (finishReason == 'length') {
        throw AiException(
          trs(
            hadText
                ? 'The response reached the token limit and is incomplete. Retry with a shorter request or lower reasoning effort.'
                : 'The model used its response budget before producing text. Retry with lower reasoning effort or another model.',
          ),
        );
      }
      if (finishReason == 'content_filter') {
        throw AiException(
          trs(
            'The provider filtered the response. Try rephrasing your request.',
          ),
        );
      }
      if (toolDeltas.isNotEmpty && (done || finishReason != null)) {
        final calls = <AiToolCall>[];
        final ids = <String>{};
        for (final index in toolDeltas.keys.toList()..sort()) {
          final call = toolDeltas[index]!;
          final id = call.id;
          if (id == null || id.isEmpty || !ids.add(id) || call.name.isEmpty) {
            throw AiException('The model returned an invalid tool call.');
          }
          calls.add(
            AiToolCall(id, call.name.toString(), call.arguments.toString()),
          );
        }
        yield AiToolCalls(
          calls,
          reasoningDetails: reasoningDetails.values.toList(),
        );
        return;
      }
      if (finishReason == 'tool_calls' || finishReason == 'function_call') {
        throw AiException(
          trs(
            'The model requested an unsupported tool instead of replying. Try another model.',
          ),
        );
      }
      if (!done && finishReason == null) {
        throw AiException(
          trs(
            'The AI connection ended before the response completed. Retry this request.',
          ),
        );
      }
      if (!hadText) {
        throw AiException(
          trs(
            hadReasoning
                ? 'The model finished reasoning without producing a text answer. Retry this request or use lower reasoning effort.'
                : 'The model finished without a text response. Try again or choose another model or effort.',
          ),
        );
      }
    } on TimeoutException {
      throw AiException(trs('The AI server did not respond in time.'));
    } on http.ClientException catch (e) {
      throw AiException(trs('Network error: {error}', {'error': e.message}));
    } finally {
      client.close();
      if (identical(_activeClient, client)) _activeClient = null;
    }
  }

  String _describeError(int status, String body) {
    String? detail;
    try {
      final j = jsonDecode(body);
      detail =
          (j['error'] is Map
                  ? j['error']['message']
                  : j['error'] ?? j['message'])
              ?.toString();
    } catch (_) {}
    final hint = switch (status) {
      401 || 403 => trs('Check your API key.'),
      404 => trs('Check the base URL and model name.'),
      429 => trs('Rate limit or quota exceeded.'),
      _ => '',
    };
    return trs('AI request failed (HTTP {status}). {detail} {hint}', {
      'status': status,
      'detail': detail ?? '',
      'hint': hint,
    }).trim();
  }
}

class _ToolsRejected implements Exception {
  const _ToolsRejected(this.message);
  final String message;
}
