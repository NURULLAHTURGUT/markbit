import 'package:flutter/services.dart';

import '../../domain/colored_text.dart';
import '../../domain/markdown_extras.dart';
import '../../domain/markdown_utils.dart';

final _inlineMarks = RegExp(
  '(?<math>${inlineMath.pattern})|'
  r'''(?<wiki>\[\[[^\]\n]+\]\])|\\.|(?<span><span style="(?<style>[^"]+)">)(?<styled>.*?)</span>|(?<ticks>`+)(?<code>.+?)\k<ticks>(?!`)|(?<mark>\*{1,3}|_{1,3}|~~|==)(?=\S)(?<body>.+?)(?<=\S)\k<mark>(?![*_~=])|(?<link>!?\[)(?<label>[^\[\]]+)\](?:\([^\n]*?\))''',
);

/// Clear the selected portion of inline formatting while keeping markdown
/// delimiters around any unselected text and leaving block syntax in place.
TextEditingValue clearMarkdownFormatting(String source, TextRange range) {
  final output = StringBuffer();
  var start = -1;
  var end = -1;
  var offset = 0;
  var inMath = false;
  for (final segment in splitSegments(source)) {
    final count = segment.endLine - segment.startLine + 1;
    for (var index = 0; index < count; index++) {
      final breakAt = source.indexOf('\n', offset);
      final lineEnd = breakAt < 0 ? source.length : breakAt;
      final line = source.substring(offset, lineEnd);
      final from = (range.start - offset).clamp(0, line.length);
      final to = (range.end - offset).clamp(0, line.length);
      final mathFence = line.trim() == r'$$';
      final canFormat = segment is TextSegment && !inMath && !mathFence;
      if (segment is TextSegment && mathFence) inMath = !inMath;
      // List bullets and thematic breaks are block markers.
      final prefix = _blockPrefix.firstMatch(line)?.end ?? 0;
      final (before, selected, after) = canFormat && from < to && to > prefix
          ? _clear(line, from, to, scanFrom: prefix)
          : (
              line.substring(0, from),
              line.substring(from, to),
              line.substring(to),
            );
      if (start == -1 && range.start <= lineEnd) {
        start = output.length + before.length;
      }
      if (end == -1 && range.end <= lineEnd) {
        end = output.length + before.length + selected.length;
      }
      output.write('$before$selected$after');
      if (breakAt >= 0) output.write('\n');
      offset = lineEnd + 1;
    }
  }
  return TextEditingValue(
    text: output.toString(),
    selection: TextSelection(baseOffset: start, extentOffset: end),
  );
}

final _blockPrefix = RegExp(
  r'^(?: {0,3}>[ \t]?)*(?:[ \t]*(?:[*_~-][ \t]*){3,}$|[ \t]*(?:[-*+]|\d+[.)]|#{1,6})[ \t]+)',
);

(String, String, String) _clear(
  String source,
  int start,
  int end, {
  int scanFrom = 0,
}) {
  final before = StringBuffer();
  final selected = StringBuffer();
  final after = StringBuffer();
  void plain(int a, int b) {
    final from = start.clamp(a, b);
    final to = end.clamp(a, b);
    before.write(source.substring(a, from));
    selected.write(source.substring(from, to));
    after.write(source.substring(to, b));
  }

  var last = 0;
  for (final match in _inlineMarks.allMatches(source, scanFrom)) {
    if (match.start >= end) break;
    if (match.end <= start ||
        match[0]!.startsWith('\\') ||
        match.namedGroup('math') != null ||
        match.namedGroup('wiki') != null) {
      continue;
    }
    final span = match.namedGroup('span');
    final ticks = match.namedGroup('ticks');
    final link = match.namedGroup('link');
    final open = span ?? ticks ?? link ?? match.namedGroup('mark')!;
    final content =
        match.namedGroup('styled') ??
        match.namedGroup('code') ??
        match.namedGroup('label') ??
        match.namedGroup('body')!;
    final contentStart = match.start + open.length;
    final contentEnd = contentStart + content.length;
    if (start >= contentEnd ||
        end <= contentStart ||
        (span != null && parseTextStyle(match.namedGroup('style')!) == null)) {
      continue;
    }
    final close = source.substring(contentEnd, match.end);
    final from = (start - contentStart).clamp(0, content.length);
    final to = (end - contentStart).clamp(0, content.length);
    final (left, middle, right) = ticks != null
        ? (
            content.substring(0, from),
            content.substring(from, to),
            content.substring(to),
          )
        : _clear(content, from, to);
    plain(last, match.start);
    if (link != null) {
      // Keep the link around its label, including partially selected labels.
      (start <= match.start ? selected : before).write(open);
      before.write(left);
      selected.write(middle);
      after.write(right);
      (end >= match.end ? selected : after).write(close);
    } else {
      before.write(_keepFormatting(left, open, close, trim: ticks == null));
      selected.write(ticks == null ? middle : _escapeLiteral(middle));
      after.write(_keepFormatting(right, open, close, trim: ticks == null));
    }
    last = match.end;
  }
  plain(last, source.length);
  return (before.toString(), selected.toString(), after.toString());
}

String _keepFormatting(
  String text,
  String open,
  String close, {
  required bool trim,
}) {
  if (!trim) return text.isEmpty ? '' : '$open$text$close';
  final inner = text.trim();
  if (inner.isEmpty) return text;
  final start = text.indexOf(inner);
  return '${text.substring(0, start)}$open$inner$close${text.substring(start + inner.length)}';
}

String _escapeLiteral(String text) => text.replaceAllMapped(
  RegExp(r'[\\`*_~=<>&\[\]$|]'),
  (match) => '\\${match[0]}',
);
