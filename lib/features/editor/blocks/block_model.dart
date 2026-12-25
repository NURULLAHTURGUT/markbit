import 'package:markdown/markdown.dart' as md;

import '../../../domain/colored_text.dart';
import '../../../domain/markdown_callout.dart';
import '../../../domain/markdown_extras.dart';
import '../../../domain/markdown_utils.dart';
import '../../../domain/note_tasks.dart' show splitTaskComment;
import '../table_commands.dart';

part 'block_markdown.dart';

enum BlockType {
  paragraph('Text'),
  heading1('Heading 1'),
  heading2('Heading 2'),
  heading3('Heading 3'),
  heading4('Heading 4'),
  heading5('Heading 5'),
  heading6('Heading 6'),
  bulleted('Bulleted list'),
  numbered('Numbered list'),
  todo('To-do list'),
  quote('Quote'),
  code('Code block'),
  html('HTML'),
  divider('Divider'),
  image('Image'),
  table('Table'),
  raw('Source');

  const BlockType(this.label);
  final String label;

  bool get isList => this == bulleted || this == numbered || this == todo;
  bool get isHeading => index >= heading1.index && index <= heading6.index;
  bool get isCodeLike => this == code || this == html;
  bool get hasText => index <= html.index;
  bool get canIndent => isList || this == paragraph;
}

enum MarkType {
  bold,
  italic,
  strike,
  code,
  highlight,
  link,
  color,
  fontSize,
  fontFamily,
}

class Mark {
  const Mark(
    this.start,
    this.end,
    this.type, {
    this.href,
    this.color,
    this.wiki,
    this.footnote,
  });

  final int start, end;
  final MarkType type;
  final String? href, color, wiki, footnote;

  Mark range(int start, int end) => Mark(
    start,
    end,
    type,
    href: href,
    color: color,
    wiki: wiki,
    footnote: footnote,
  );

  bool sameStyle(Mark other) =>
      type == other.type &&
      href == other.href &&
      color == other.color &&
      wiki == other.wiki &&
      footnote == other.footnote;
}

class RichText {
  RichText(this.text, [Iterable<Mark> marks = const []])
    : marks = List.unmodifiable(normalizeMarks(_splitCodeLines(text, marks)));

  final String text;
  final List<Mark> marks;

  RichText slice(int start, [int? end]) {
    final stop = end ?? text.length;
    return RichText(text.substring(start, stop), [
      for (final mark in marks)
        if (mark.start < stop && mark.end > start)
          mark.range(
            mark.start.clamp(start, stop) - start,
            mark.end.clamp(start, stop) - start,
          ),
    ]);
  }

  RichText append(RichText other) => RichText(text + other.text, [
    ...marks,
    for (final mark in other.marks)
      mark.range(mark.start + text.length, mark.end + text.length),
  ]);

  RichText replace(int start, int end, RichText replacement) =>
      slice(0, start).append(replacement).append(slice(end));
}

// Markdown code spans display line endings as spaces. Keep the break as text
// and resume the code mark on the next line.
Iterable<Mark> _splitCodeLines(String text, Iterable<Mark> marks) sync* {
  for (final mark in marks) {
    if (mark.type != MarkType.code) {
      yield mark;
      continue;
    }
    var start = mark.start;
    for (
      var at = text.indexOf('\n', start);
      at >= 0 && at < mark.end;
      at = text.indexOf('\n', start)
    ) {
      if (at > start) yield mark.range(start, at);
      start = at + 1;
    }
    if (start < mark.end) yield mark.range(start, mark.end);
  }
}

List<Mark> normalizeMarks(Iterable<Mark> marks) {
  final result = <Mark>[];
  final ordered = marks.where((mark) => mark.start < mark.end).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  for (final mark in ordered) {
    final index = result.lastIndexWhere((other) => other.sameStyle(mark));
    if (index != -1 && result[index].end >= mark.start) {
      final old = result[index];
      result[index] = old.range(
        old.start,
        old.end > mark.end ? old.end : mark.end,
      );
    } else {
      result.add(mark);
    }
  }
  return result;
}

class TableData {
  TableData(Iterable<Iterable<RichText>> rows, Iterable<TableAlign> aligns)
    : rows = List.unmodifiable(
        rows.map((row) => List<RichText>.unmodifiable(row)),
      ),
      aligns = List.unmodifiable(aligns);

  factory TableData.empty() => TableData(
    List.generate(2, (_) => List.generate(2, (_) => RichText(''))),
    [TableAlign.none, TableAlign.none],
  );

  final List<List<RichText>> rows;
  final List<TableAlign> aligns;
}

/// Content is immutable so history can share unchanged blocks and cells.
class Block {
  Block({
    String? id,
    this.type = BlockType.paragraph,
    this.indent = 0,
    this.checked = false,
    this.language = '',
    this.task = '',
    RichText? text,
    this.table,
    this.source,
    this.gap = '',
    this.trailing = '',
    this.dirty = true,
    this.moved = false,
  }) : id = id ?? 'block-${_nextId++}',
       text = text ?? RichText('');

  static int _nextId = 0;
  final String id;
  final BlockType type;
  final int indent;
  final bool checked;
  final String language;

  /// The `<!-- task:… -->` comment of a to-do: its date, priority and repeat
  /// rule. Kept apart from [text], so it is never shown or edited as text.
  final String task;
  final RichText text;
  final TableData? table;
  final String? source;
  final String gap, trailing;
  final bool dirty, moved;

  String? _cachedSource;
  int? _cachedNumber;

  Block copy({
    String? id,
    BlockType? type,
    int? indent,
    bool? checked,
    String? language,
    String? task,
    RichText? text,
    TableData? table,
    String? source,
    String? gap,
    String? trailing,
    bool? dirty,
    bool? moved,
  }) => Block(
    id: id ?? this.id,
    type: type ?? this.type,
    indent: indent ?? this.indent,
    checked: checked ?? this.checked,
    language: language ?? this.language,
    task: task ?? this.task,
    text: text ?? this.text,
    table: table ?? this.table,
    source: source ?? this.source,
    gap: gap ?? this.gap,
    trailing: trailing ?? this.trailing,
    dirty: dirty ?? true,
    moved: moved ?? this.moved,
  );
}
