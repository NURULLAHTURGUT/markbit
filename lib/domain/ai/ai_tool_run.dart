enum AiToolStatus { pending, running, succeeded, failed, denied, cancelled }

enum AiToolApproval { once, always, deny }

class AiToolRun {
  const AiToolRun({
    required this.id,
    required this.server,
    required this.brand,
    required this.host,
    required this.tool,
    required this.arguments,
    required this.status,
    this.readOnly = false,
    this.result,
    this.startMs = 0,
    this.endMs,
  });

  final int id;
  final bool readOnly;
  final String server;
  final String? brand;
  final String host;
  final String tool;
  final String arguments;
  final AiToolStatus status;
  final String? result;

  /// Milliseconds from the start of the turn, for the activity log.
  final int startMs;
  final int? endMs;

  bool get finished =>
      status != AiToolStatus.pending && status != AiToolStatus.running;

  AiToolRun withStatus(AiToolStatus status, {String? result, int? endMs}) =>
      AiToolRun(
        id: id,
        server: server,
        readOnly: readOnly,
        brand: brand,
        host: host,
        tool: tool,
        arguments: arguments,
        status: status,
        result: result,
        startMs: startMs,
        endMs: endMs ?? this.endMs,
      );
}
