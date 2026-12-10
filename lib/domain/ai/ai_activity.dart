/// One stretch of the model's visible reasoning in a reply, timed from the
/// start of the turn so the activity log can show it in order with tool
/// calls ("Thought for 4s").
class AiThought {
  const AiThought({required this.text, required this.startMs, this.endMs});

  final String text;
  final int startMs;

  /// Null while the model is still reasoning.
  final int? endMs;

  bool get open => endMs == null;

  int durationMs(int nowMs) => (endMs ?? nowMs) - startMs;

  AiThought append(String more) => AiThought(
    text: text.length > _maxLength ? text : text + more,
    startMs: startMs,
    endMs: endMs,
  );

  AiThought close(int atMs) =>
      AiThought(text: text, startMs: startMs, endMs: endMs ?? atMs);

  static const _maxLength = 40000;

  Map<String, dynamic> toJson() => {
    'text': text,
    'start': startMs,
    if (endMs != null) 'end': endMs,
  };

  static AiThought? fromJson(Object? json) {
    if (json is! Map) return null;
    final text = json['text'], start = json['start'], end = json['end'];
    if (text is! String || start is! int) return null;
    return AiThought(
      text: text,
      startMs: start,
      // A thought saved mid-stream is closed where it stopped.
      endMs: end is int ? end : start,
    );
  }
}
