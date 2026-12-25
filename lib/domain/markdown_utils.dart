import '../core/l10n/app_strings.dart';
import '../data/models/note.dart';
import 'package:markdown/markdown.dart' as md;

class Heading {
  const Heading(this.level, this.text, this.line);
  final int level;
  final String text;

  /// Zero-based line index in the source.
  final int line;
}

class TaskProgress {
  const TaskProgress(this.done, this.total);
  final int done;
  final int total;
  bool get isEmpty => total == 0;
  double get fraction => total == 0 ? 0 : done / total;
}

sealed class BodySegment {
  const BodySegment(this.startLine, this.endLine);

  /// First line (zero-based) covered by the segment.
  final int startLine;

  /// Last line (zero-based, inclusive) covered by the segment.
  final int endLine;
}

class TextSegment extends BodySegment {
  const TextSegment(this.text, super.startLine, super.endLine);
  final String text;
}

class CodeSegment extends BodySegment {
  const CodeSegment(this.info, this.code, super.startLine, super.endLine);

  /// Raw info string of the fence (first word), e.g. `dart`.
  final String info;
  final String code;
}

final RegExp _openFence = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*([^\s`]*)');
final RegExp _heading = RegExp(r'^ {0,3}(#{1,6})\s+(.+?)\s*#*\s*$');
final RegExp _task = RegExp(r'^\s*(?:[-*+]|\d+[.)])\s+\[([ xX])\]');
final RegExp _wiki = RegExp(r'\[\[([^\[\]\n|]+?)(?:\|([^\[\]\n]*))?\]\]');

/// Splits a markdown body into prose and top-level fenced code blocks.
List<BodySegment> splitSegments(String body) {
  final lines = body.split('\n');
  final out = <BodySegment>[];
  final prose = <String>[];
  var proseStart = 0;

  void flushProse(int endLine) {
    if (prose.isEmpty) return;
    out.add(TextSegment(prose.join('\n'), proseStart, endLine));
    prose.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final open = _openFence.firstMatch(lines[i]);
    if (open == null) {
      if (prose.isEmpty) proseStart = i;
      prose.add(lines[i]);
      i++;
      continue;
    }
    flushProse(i - 1);
    final fence = open.group(1)!;
    final info = open.group(2) ?? '';
    final codeLines = <String>[];
    var j = i + 1;
    var closed = false;
    while (j < lines.length) {
      final t = lines[j].trimLeft();
      if (t.startsWith(fence[0] * fence.length) &&
          t.replaceAll(fence[0], '').trim().isEmpty) {
        closed = true;
        break;
      }
      codeLines.add(lines[j]);
      j++;
    }
    final end = closed ? j : lines.length - 1;
    out.add(CodeSegment(info, codeLines.join('\n'), i, end));
    i = end + 1;
  }
  flushProse(lines.length - 1);
  return out;
}

/// Table separators that are not backslash-escaped.
Iterable<int> tablePipeOffsets(String row) sync* {
  for (var i = 0; i < row.length; i++) {
    if (row[i] == '\\') {
      i++;
    } else if (row[i] == '|') {
      yield i;
    }
  }
}

/// Raw cell text with surrounding layout whitespace removed.
List<String> splitTableRow(String row) {
  final text = row.trim();
  final cells = <String>[];
  var start = 0;
  for (final pipe in tablePipeOffsets(text)) {
    if (pipe > 0) cells.add(text.substring(start, pipe).trim());
    start = pipe + 1;
  }
  if (start == 0 || start < text.length) {
    cells.add(text.substring(start).trim());
  }
  return cells.isEmpty ? [''] : cells;
}

/// Headings outside of fenced code.
List<Heading> extractHeadings(String body) {
  final out = <Heading>[];
  // Reuse the fence parser so nested examples inside four-backtick fences
  // cannot accidentally become navigation targets.
  for (final segment in splitSegments(body).whereType<TextSegment>()) {
    final lines = segment.text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final match = _heading.firstMatch(lines[i]);
      if (match != null) {
        out.add(Heading(match[1]!.length, match[2]!, segment.startLine + i));
        continue;
      }
      if (i == 0 ||
          !RegExp(r'^ {0,3}(=+|-+)\s*$').hasMatch(lines[i]) ||
          lines[i - 1].trim().isEmpty) {
        continue;
      }
      var start = i - 1;
      while (start > 0 &&
          lines[start - 1].trim().isNotEmpty &&
          !_heading.hasMatch(lines[start - 1])) {
        start--;
      }
      final nodes = md.Document().parseLines(lines.sublist(start, i + 1));
      if (nodes.length == 1 && nodes.single is md.Element) {
        final element = nodes.single as md.Element;
        if (element.tag == 'h1' || element.tag == 'h2') {
          out.add(
            Heading(
              element.tag == 'h1' ? 1 : 2,
              element.textContent,
              segment.startLine + start,
            ),
          );
        }
      }
    }
  }
  return out;
}

TaskProgress taskProgress(String body) {
  var done = 0;
  var total = 0;
  String? fence;
  for (final line in body.split('\n')) {
    final open = _openFence.firstMatch(line);
    if (fence == null && open != null) {
      fence = open.group(1)![0];
      continue;
    }
    if (fence != null) {
      if (line.trimLeft().startsWith(fence * 3)) fence = null;
      continue;
    }
    final m = _task.firstMatch(line);
    if (m != null) {
      total++;
      if (m.group(1) != ' ') done++;
    }
  }
  return TaskProgress(done, total);
}

final _inlineLink = RegExp(r'!?\[([^\]\n]*)\]\([^\n)]*\)');
final _hiddenComment = RegExp(r'<!--.*?-->');

/// Present labels, never the internal note or task metadata in card excerpts.
String excerptLine(String raw) {
  var line = raw.replaceAll(_hiddenComment, '');
  if (line.contains('[[')) {
    line = line.replaceAllMapped(
      _wiki,
      (m) => m[2]?.trim().isNotEmpty == true
          ? m[2]!.trim()
          : m[1]!.startsWith('id:')
          ? ''
          : m[1]!.trim(),
    );
  }
  return line.replaceAllMapped(_inlineLink, (m) => m[1]!).trim();
}

final _headingMark = RegExp(r'^#{1,6}\s+');
final _listMark = RegExp(r'^(?:[-*+]|\d+[.)])\s+(\[[ xX]\](?:\s+|$))?');
final _rule = RegExp(r'^(?:-{3,}|\*{3,}|_{3,}|[|:\s-]+)$');

/// `> [!note] Title` starts a callout; the type is not part of the text.
final _calloutMark = RegExp(r'^>\s*\[![a-zA-Z]+\][+-]?\s*');

/// The visible text of one line, without its block and inline marks.
String _plainLine(String line) => line
    .replaceFirst(_headingMark, '')
    .replaceFirst(_calloutMark, '')
    .replaceFirst(RegExp(r'^>\s?'), '')
    .replaceFirst(_listMark, '')
    .replaceAll(RegExp(r'[*_`~]'), '')
    .trim();

/// The first line of [body] that says something; '' when none does. Stands
/// in for the title of a note without one.
String firstTextLine(String body, {int max = 80}) {
  String? fence;
  for (final raw in body.split('\n')) {
    final open = _openFence.firstMatch(raw);
    if (fence == null && open != null) {
      fence = open.group(1)![0];
      continue;
    }
    if (fence != null) {
      if (raw.trimLeft().startsWith(fence * 3)) fence = null;
      continue;
    }
    final line = excerptLine(raw);
    if (line.isEmpty || _rule.hasMatch(line)) continue;
    final text = _plainLine(line);
    if (text.isEmpty) continue;
    return text.length > max ? '${text.substring(0, max).trimRight()}…' : text;
  }
  return '';
}

final _sentenceEnd = RegExp(r'[.!?:;…。！？：]$');

/// A few words of what a note says, for cards and lists.
///
/// Running text wins: headings and tasks only appear in notes that have
/// nothing else ([headings] false leaves headings out even then). List items
/// are kept apart by a dot. A first line that repeats [title] is skipped.
String makeSnippet(
  String body, {
  int max = 160,
  String? title,
  bool headings = true,
}) {
  final buf = StringBuffer();
  final tasks = <String>[], outline = <String>[];
  var afterItem = false, first = true;
  var last = '';
  String? fence;
  String? firstCode;
  for (final raw in body.split('\n')) {
    final open = _openFence.firstMatch(raw);
    if (fence == null && open != null) {
      fence = open.group(1)![0];
      continue;
    }
    if (fence != null) {
      if (raw.trimLeft().startsWith(fence * 3)) {
        fence = null;
      } else if (firstCode == null && raw.trim().isNotEmpty) {
        firstCode = raw.trim();
      }
      continue;
    }
    // Task dates and other HTML comments are not part of the text.
    final line = excerptLine(raw);
    if (line.isEmpty || _rule.hasMatch(line)) continue;
    final text = _plainLine(line);
    if (text.isEmpty) continue;
    final repeatsTitle = first && text == title;
    first = false;
    if (repeatsTitle) continue;
    if (_headingMark.hasMatch(line)) {
      outline.add(text);
      continue;
    }
    final item = _listMark.firstMatch(line);
    if (item?[1] != null) {
      tasks.add(text);
      continue;
    }
    if (buf.isNotEmpty) {
      final apart = (item != null || afterItem) && !_sentenceEnd.hasMatch(last);
      buf.write(apart ? ' · ' : ' ');
    }
    afterItem = item != null;
    buf.write(text);
    last = text;
    if (buf.length >= max) break;
  }
  final s = buf.isNotEmpty
      ? buf.toString()
      : tasks.isNotEmpty
      ? tasks.join(' · ')
      : headings && outline.isNotEmpty
      ? outline.join(' · ')
      : firstCode ?? '';
  return s.length > max ? s.substring(0, max) : s;
}

/// Runs of non-whitespace in [text] (the same as counting `\S+` matches),
/// without allocating a match per word: the status bar calls this on every
/// keystroke.
int wordCount(String text) {
  var count = 0;
  var inWord = false;
  for (var i = 0; i < text.length; i++) {
    final space = _isRegExpSpace(text.codeUnitAt(i));
    if (!space && !inWord) count++;
    inWord = !space;
  }
  return count;
}

/// The characters JavaScript-style `\s` matches.
bool _isRegExpSpace(int c) =>
    (c >= 0x09 && c <= 0x0D) ||
    c == 0x20 ||
    c == 0xA0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200A) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202F ||
    c == 0x205F ||
    c == 0x3000 ||
    c == 0xFEFF;

List<String> extractWikiLinks(String body) =>
    _wiki.allMatches(body).map((m) => m.group(1)!.trim()).toList();

/// Replaces `[[Title]]` with markdown links understood by the app.
/// [resolve] maps a title to a note id (or null when it doesn't exist).
String linkifyWikiLinks(String text, String? Function(String title) resolve) {
  return text.replaceAllMapped(_wiki, (m) {
    final title = m.group(1)!.trim();
    final id = resolve(title);
    final label = m.group(0)!.contains('|')
        ? m
              .group(0)!
              .substring(m.group(0)!.indexOf('|') + 1, m.group(0)!.length - 2)
        : title;
    if (id == null && title.startsWith('id:')) return label;
    return id != null
        ? '[$label](markbit://note/$id)'
        : '[$label](markbit://create/${Uri.encodeComponent(title)})';
  });
}

/// Cached, derived display data for a note (list tiles).
class NoteDigest {
  NoteDigest._(this.snippet, this.progress);
  final String snippet;
  final TaskProgress progress;

  static final Expando<NoteDigest> _cache = Expando('NoteDigest');

  static NoteDigest of(Note note) => _cache[note] ??= NoteDigest._(
    note.kind == NoteKind.canvas
        ? trs('Canvas · {n} items', {'n': note.canvas?.nodes.length ?? 0})
        : note.kind == NoteKind.code
        ? makeSnippet('```\n${note.body}\n```')
        : makeSnippet(note.body, title: note.displayTitle),
    note.kind != NoteKind.markdown
        ? const TaskProgress(0, 0)
        : taskProgress(note.body),
  );
}

/// Bind links outside fenced/inline code. Existing IDs and unresolved titles stay intact.
String bindWikiLinks(String body, String? Function(String) resolve) {
  // Renaming a note runs this over the whole library; most bodies have no
  // wiki link at all and need no line or code-block scan.
  if (!body.contains('[[')) return body;
  final lines = body.split('\n');
  final codeLines = <int>{};
  for (final segment in splitSegments(body).whereType<CodeSegment>()) {
    for (var i = segment.startLine; i <= segment.endLine; i++) {
      codeLines.add(i);
    }
  }
  String bind(String text) => text.replaceAllMapped(_wiki, (m) {
    final title = m[1]!.trim();
    if (title.startsWith('id:')) return m[0]!;
    final id = resolve(title);
    if (id == null) return m[0]!;
    final label = m[0]!.contains('|')
        ? m[0]!.substring(m[0]!.indexOf('|') + 1, m[0]!.length - 2)
        : title;
    return '[[id:$id|$label]]';
  });
  for (var i = 0; i < lines.length; i++) {
    if (codeLines.contains(i)) continue;
    final line = lines[i], out = StringBuffer();
    var start = 0;
    for (final m in RegExp(r'(`+).*?\1').allMatches(line)) {
      out.write(bind(line.substring(start, m.start)));
      out.write(m[0]);
      start = m.end;
    }
    out.write(bind(line.substring(start)));
    lines[i] = out.toString();
  }
  return lines.join('\n');
}
