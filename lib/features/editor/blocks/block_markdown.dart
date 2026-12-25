part of 'block_model.dart';

final _inlinePunctuation = RegExp(r'[*_~=\x60\[<\\&\n@:]');
final _escapes = RegExp(
  r'[\\\x60*_{}\[\]<>#~=&|$]|(?<=^|\n)[+!-]|(?<=^\d{1,9})[.)]',
);
final _ticks = RegExp(r'\x60+');
final _lines = RegExp(r'\r\n|\r|\n');
final _fence = RegExp(r'^ {0,3}(\x60{3,}|~{3,})[ \t]*(.*)$');
final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+|$)');
final _setext = RegExp(r'^ {0,3}(=+|-+)[ \t]*$');
final _list = RegExp(r'^([ \t]*)([-*+]|\d{1,9}[.)])(?:[ \t]+|$)');
final _todo = RegExp(r'^\[([ xX])\](?:[ \t]+|$)');
final _quote = RegExp(r'^ {0,3}>[ \t]?');
final _rule = RegExp(
  r'^ {0,3}(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,})$',
);
final _definition = RegExp(r'^ {0,3}\[([^\]]+)\]:');
final _html = RegExp(r'^ {0,3}<(?:!--|[!?]|/?[a-zA-Z][\w-]*(?:[\s/>]|$))');
final _richTag = RegExp(r'^\s*<(?:strong|em|del|code|mark|br)\s*/?>');
final _table = RegExp(r'^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$');
final _indent = RegExp(r'^(?:(?:  )+|\t+)');
const _emptyParagraph = '&nbsp;';
final _rawFence = RegExp(
  r'^(?:math|latex|mermaid|markbit(?:[-_:].*)?)$',
  caseSensitive: false,
);

md.Document inlineDocument({Map<String, int> footnotes = const {}}) =>
    md.Document(
      encodeHtml: false,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: [
        _WikiSyntax(),
        if (footnotes.isNotEmpty) _FootnoteSyntax(footnotes),
        InlineRunBoundarySyntax(),
        SoftLineBreakSyntax(),
        FormattedInlineSyntax(),
        ColoredTextSyntax(),
        HighlightSyntax(),
      ],
    );

class _WikiSyntax extends md.InlineSyntax {
  _WikiSyntax() : super(r'\[\[([^\[\]\n|]+)(?:\|([^\[\]\n]+))?\]\]');
  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(
      md.Element.text('wiki', match[2] ?? match[1]!)
        ..attributes['target'] = match[1]!,
    );
    return true;
  }
}

const _footnoteDigits = '⁰¹²³⁴⁵⁶⁷⁸⁹';

String footnoteLabel(int number) =>
    '$number'.codeUnits.map((digit) => _footnoteDigits[digit - 48]).join();

class _FootnoteSyntax extends md.InlineSyntax {
  _FootnoteSyntax(this.numbers)
    : super(r'\[\^(' + numbers.keys.map(RegExp.escape).join('|') + r')\]');

  final Map<String, int> numbers;

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final id = match[1]!;
    final superscript = footnoteLabel(numbers[id]!);
    parser.addNode(
      md.Element.text('footnote', superscript)..attributes['target'] = id,
    );
    return true;
  }
}

RichText parseInline(String source, [md.Document? document]) {
  if (!_inlinePunctuation.hasMatch(source)) return RichText(source);
  final text = StringBuffer();
  final marks = <Mark>[];
  void visit(md.Node node) {
    if (node is! md.Element) {
      text.write(node.textContent);
      return;
    }
    if (node.tag == 'br') {
      text.write('\n');
      return;
    }
    if (node.tag == 'img') {
      text.write(node.attributes['alt'] ?? '');
      return;
    }
    final start = text.length;
    node.children?.forEach(visit);
    final type = switch (node.tag) {
      'strong' => MarkType.bold,
      'em' => MarkType.italic,
      'del' => MarkType.strike,
      'code' => MarkType.code,
      'markbit-mark' => MarkType.highlight,
      'a' || 'wiki' || 'footnote' => MarkType.link,
      _ => null,
    };
    if (type != null) {
      marks.add(
        Mark(
          start,
          text.length,
          type,
          href: node.attributes['href'],
          wiki: node.tag == 'wiki' ? node.attributes['target'] : null,
          footnote: node.tag == 'footnote' ? node.attributes['target'] : null,
        ),
      );
    }
    if (node.tag == 'markbit-color') {
      for (final (key, type) in [
        ('color', MarkType.color),
        ('font-size', MarkType.fontSize),
        ('font-family', MarkType.fontFamily),
      ]) {
        if (node.attributes[key] case final value?) {
          marks.add(Mark(start, text.length, type, color: value));
        }
      }
    }
  }

  (document ?? inlineDocument()).parseInline(source).forEach(visit);
  return RichText(text.toString(), marks);
}

final _inlineEscapes = RegExp(r'\[\[\]\]|' + _escapes.pattern);
String _escape(String text) => text
    .replaceAllMapped(_inlineEscapes, (match) {
      final value = match[0]!;
      return value == '[[]]' ? value : '\\$value';
    })
    .replaceAll('\n', '<br>');

String serializeInline(RichText rich, {bool escapeText = true}) {
  if (rich.marks.isEmpty) return escapeText ? _escape(rich.text) : rich.text;
  final cuts = <int>{0, rich.text.length};
  for (final mark in rich.marks) {
    cuts.addAll([mark.start, mark.end]);
  }
  final edges = cuts.toList()..sort();
  final result = StringBuffer();
  final stack = <(Mark, StringBuffer)>[];
  void close() {
    final (mark, content) = stack.removeLast();
    final text = content.toString();
    final padded = text.replaceAllMapped(
      RegExp(r'^\s+|\s+$'),
      (match) => match[0]!.codeUnits.map((unit) => '&#$unit;').join(),
    );
    final formatted = switch (mark.type) {
      MarkType.bold => '**$padded**',
      MarkType.italic => '*$padded*',
      MarkType.strike => '~~$padded~~',
      MarkType.highlight => '==$padded==',
      MarkType.code => _codeSpan(text),
      MarkType.link when mark.wiki != null =>
        '[[${mark.wiki}${text == _escape(mark.wiki!) ? '' : '|${rich.text.substring(mark.start, mark.end)}'}]]',
      MarkType.link when mark.footnote != null => '[^${mark.footnote}]',
      MarkType.link => _writeLink(text, mark.href ?? ''),
      MarkType.color => styledText(text, {'color': '#${mark.color}'}),
      MarkType.fontSize => styledText(text, {'font-size': '${mark.color}pt'}),
      MarkType.fontFamily => styledText(text, {'font-family': mark.color!}),
    };
    (stack.lastOrNull?.$2 ?? result).write(formatted);
  }

  for (var i = 0; i < edges.length - 1; i++) {
    final start = edges[i];
    final end = edges[i + 1];
    final active =
        rich.marks.where((m) => m.start <= start && m.end >= end).toList()
          ..sort((a, b) {
            final byStart = a.start.compareTo(b.start);
            if (byStart != 0) return byStart;
            final byEnd = b.end.compareTo(a.end);
            return byEnd != 0 ? byEnd : a.type.index.compareTo(b.type.index);
          });
    final code = active.indexWhere((m) => m.type == MarkType.code);
    if (code >= 0) active.removeRange(code + 1, active.length);
    var common = 0;
    while (common < stack.length &&
        common < active.length &&
        identical(stack[common].$1, active[common])) {
      common++;
    }
    while (stack.length > common) {
      close();
    }
    for (final mark in active.skip(common)) {
      stack.add((mark, StringBuffer()));
    }
    final segment = rich.text.substring(start, end);
    (stack.lastOrNull?.$2 ?? result).write(
      stack.lastOrNull?.$1.type == MarkType.code || !escapeText
          ? segment
          : _escape(segment),
    );
  }
  while (stack.isNotEmpty) {
    close();
  }
  final markdown = result.toString();
  if (!escapeText) return markdown;
  final footnotes = <String, int>{};
  for (final mark in rich.marks) {
    final id = mark.footnote;
    if (id == null) continue;
    final label = rich.text.substring(mark.start, mark.end);
    final digits = label
        .split('')
        .map((digit) => _footnoteDigits.indexOf(digit));
    footnotes[id] = int.tryParse(digits.join()) ?? 1;
  }
  bool restoresMarks(String candidate) {
    final parsed = parseInline(
      candidate,
      footnotes.isEmpty ? null : inlineDocument(footnotes: footnotes),
    );
    return parsed.text == rich.text &&
        parsed.marks.length == rich.marks.length &&
        rich.marks.every(
          (mark) => parsed.marks.any(
            (other) =>
                mark.start == other.start &&
                mark.end == other.end &&
                mark.sameStyle(other),
          ),
        );
  }

  if (!rich.text.contains('\n') && restoresMarks(markdown)) return markdown;
  final runs = _markdownRuns(rich, edges);
  final joined = runs.join();
  return restoresMarks(joined) ? joined : runs.join(inlineRunBoundary);
}

List<String> _markdownRuns(RichText rich, List<int> edges) => [
  for (var i = 0; i < edges.length - 1; i++)
    _markdownRun(rich, edges[i], edges[i + 1]),
];

String _markdownRun(RichText rich, int start, int end) {
  final segment = rich.text.substring(start, end);
  final active = rich.marks.where((m) => m.start <= start && m.end >= end);
  final types = active.map((m) => m.type).toSet();
  final characters = segment.runes.toList();
  // An entity starts and ends with punctuation. This preserves delimiter
  // flanking even when a run starts with whitespace or ends mid-word.
  String literal(int index) {
    final rune = characters[index];
    return index == 0 ||
            index == characters.length - 1 ||
            rune == 0x3d ||
            rune == 0x60 ||
            rune == 0x0a
        ? '&#$rune;'
        : _escape(String.fromCharCode(rune));
  }

  var content = types.contains(MarkType.code)
      ? _codeSpan(segment)
      : List.generate(characters.length, literal).join();
  if (types.contains(MarkType.italic)) {
    content = types.contains(MarkType.bold) ? '_${content}_' : '*$content*';
  }
  if (types.contains(MarkType.bold)) content = '**$content**';
  if (types.contains(MarkType.strike)) content = '~~$content~~';
  if (types.contains(MarkType.highlight)) content = '==$content==';
  content = styledText(content, {
    for (final mark in active)
      if (mark.type == MarkType.color)
        'color': '#${mark.color}'
      else if (mark.type == MarkType.fontSize)
        'font-size': '${mark.color}pt'
      else if (mark.type == MarkType.fontFamily)
        'font-family': mark.color!,
  });
  final link = active.where((mark) => mark.type == MarkType.link).lastOrNull;
  return switch (link) {
    Mark(footnote: final String id) => '[^$id]',
    Mark(wiki: final String target) =>
      '[[$target${segment == target ? '' : '|$segment'}]]',
    Mark(href: final String url) => _writeLink(content, url),
    _ => content,
  };
}

String _writeLink(String label, String url) => RegExp(r'[\s<>()]').hasMatch(url)
    ? '[$label](<${url.replaceAll('>', '%3E')}>)'
    : '[$label]($url)';

String _codeSpan(String text) {
  final width = _ticks
      .allMatches(text)
      .fold(
        1,
        (width, match) =>
            match[0]!.length >= width ? match[0]!.length + 1 : width,
      );
  final fence = '\x60' * width;
  final pad =
      text.startsWith('\x60') ||
          text.endsWith('\x60') ||
          (text.startsWith(' ') && text.endsWith(' ') && text.trim().isNotEmpty)
      ? ' '
      : '';
  return '$fence$pad$text$pad$fence';
}

List<Block> parseBlocks(String markdown) {
  final lines = <String>[];
  final starts = <int>[];
  var offset = 0;
  for (final ending in _lines.allMatches(markdown)) {
    starts.add(offset);
    lines.add(markdown.substring(offset, ending.start));
    offset = ending.end;
  }
  starts.add(offset);
  lines.add(markdown.substring(offset));

  final document = inlineDocument(
    footnotes: markdown.contains('[^')
        ? prepareMarkdown(lines.join('\n')).numbers
        : const {},
  );
  final slices = <({int first, int stop, BlockType type, String? language})>[];
  bool isImage(String line) {
    if (!line.trimLeft().startsWith('![')) return false;
    final nodes = document.parseInline(line.trim());
    return nodes.length == 1 &&
        nodes.single is md.Element &&
        (nodes.single as md.Element).tag == 'img';
  }

  bool tableAt(int index) =>
      index + 1 < lines.length &&
      lines[index].contains('|') &&
      _table.hasMatch(lines[index + 1]);
  bool special(int index) {
    final line = lines[index];
    return _heading.hasMatch(line) ||
        _fence.hasMatch(line) ||
        _quote.hasMatch(line) ||
        _list.hasMatch(line) ||
        _rule.hasMatch(line) ||
        _definition.hasMatch(line) ||
        _isHtml(line) ||
        line.trim() == _emptyParagraph ||
        line.trim() == r'$$' ||
        isImage(line) ||
        tableAt(index);
  }

  var index = 0;
  while (index < lines.length) {
    final first = index++;
    final line = lines[first];
    if (line.trim().isEmpty) continue;
    var type = BlockType.paragraph;
    String? language;
    final frontMatterEnd =
        first == 0 &&
            line == '---' &&
            lines.elementAtOrNull(1)?.contains(':') == true
        ? lines.indexWhere(
            (line) => line.trimRight() == '---' || line.trimRight() == '...',
            1,
          )
        : -1;
    if (line.trim() == _emptyParagraph) {
      // A spacer is a paragraph of its own, even beside other text.
    } else if (frontMatterEnd > 0) {
      index = frontMatterEnd + 1;
      type = BlockType.raw;
    } else if (_fence.firstMatch(line) case final fence?) {
      final marker = fence[1]!;
      language = fence[2]!.trim();
      final close = _closingFence(marker);
      while (index < lines.length && !close.hasMatch(lines[index])) {
        index++;
      }
      if (index < lines.length) index++;
      type = _rawFence.hasMatch(language.split(RegExp(r'\s+')).first)
          ? BlockType.raw
          : BlockType.code;
    } else if (line.trim() == r'$$') {
      while (index < lines.length && lines[index].trim() != r'$$') {
        index++;
      }
      if (index < lines.length) index++;
      type = BlockType.raw;
    } else if (_definition.firstMatch(line) case final definition?) {
      if (definition[1]!.startsWith('^')) {
        while (index < lines.length &&
            (_indent.hasMatch(lines[index]) ||
                (lines[index].trim().isEmpty &&
                    index + 1 < lines.length &&
                    _indent.hasMatch(lines[index + 1])))) {
          index++;
        }
      } else {
        while (index < lines.length &&
            lines[index].trim().isNotEmpty &&
            !special(index) &&
            _indent.hasMatch(lines[index])) {
          index++;
        }
        document.parseLines(lines.sublist(first, index));
      }
      type = BlockType.raw;
    } else if (_isHtml(line)) {
      final tag = RegExp(r'^\s*<([a-zA-Z][\w-]*)\b').firstMatch(line)?[1];
      final close = line.contains('<!--')
          ? '-->'
          : tag == null
          ? null
          : '</$tag>';
      final explicitlyClosed =
          close != null &&
          (!line.toLowerCase().contains(close.toLowerCase())) &&
          lines
              .skip(index)
              .any((line) => line.toLowerCase().contains(close.toLowerCase()));
      if (explicitlyClosed) {
        while (index < lines.length &&
            !lines[index++].toLowerCase().contains(close.toLowerCase())) {}
      } else if (close == null ||
          !line.toLowerCase().contains(close.toLowerCase())) {
        while (index < lines.length && lines[index].trim().isNotEmpty) {
          index++;
        }
      }
      type = BlockType.html;
    } else if (_heading.firstMatch(line) case final heading?) {
      type = BlockType.values[heading[1]!.length];
    } else if (_rule.hasMatch(line)) {
      type = BlockType.divider;
    } else if (_list.firstMatch(line) case final item?) {
      final content = line.substring(item.end);
      type = _todo.hasMatch(content)
          ? BlockType.todo
          : item[2]!.length > 1
          ? BlockType.numbered
          : BlockType.bulleted;
      while (index < lines.length &&
          lines[index].trim().isNotEmpty &&
          !special(index)) {
        index++;
      }
    } else if (_quote.hasMatch(line)) {
      type = BlockType.quote;
      final callout =
          CalloutHeader.parse(line.replaceFirst(_quote, '')) != null;
      while (index < lines.length &&
          lines[index].trim().isNotEmpty &&
          (_quote.hasMatch(lines[index]) || !callout && !special(index))) {
        index++;
      }
    } else if (tableAt(first)) {
      index++;
      while (index < lines.length &&
          lines[index].trim().isNotEmpty &&
          lines[index].contains('|') &&
          !specialExceptTable(lines[index])) {
        index++;
      }
      type = splitTableRow(line).every(isImage)
          ? BlockType.raw
          : BlockType.table;
    } else if (isImage(line)) {
      type = BlockType.image;
    } else {
      while (index < lines.length && lines[index].trim().isNotEmpty) {
        if (_setext.firstMatch(lines[index]) case final underline?) {
          type = underline[1]!.startsWith('=')
              ? BlockType.heading1
              : BlockType.heading2;
          index++;
          break;
        }
        if (special(index)) break;
        index++;
      }
    }
    slices.add((first: first, stop: index, type: type, language: language));
  }

  if (slices.isEmpty) return [Block(source: '', gap: markdown, dirty: false)];
  var previous = 0;
  return [
    for (final (position, slice) in slices.indexed)
      (() {
        final start = starts[slice.first];
        final end = starts[slice.stop - 1] + lines[slice.stop - 1].length;
        final source = markdown.substring(start, end);
        final gap = markdown.substring(previous, start);
        previous = end;
        return _readBlock(
          slice.type,
          lines.sublist(slice.first, slice.stop),
          document,
          source: source,
          gap: gap,
          trailing: position == slices.length - 1
              ? markdown.substring(end)
              : '',
          language: slice.language ?? '',
        );
      })(),
  ];
}

bool _isHtml(String line) =>
    _html.hasMatch(line) &&
    !line.trimLeft().startsWith('<span style="') &&
    !_richTag.hasMatch(line);

bool _containsImage(Iterable<md.Node> nodes) =>
    nodes.whereType<md.Element>().any(
      (node) => node.tag == 'img' || _containsImage(node.children ?? const []),
    );

bool specialExceptTable(String line) =>
    _heading.hasMatch(line) ||
    _fence.hasMatch(line) ||
    _list.hasMatch(line) ||
    _isHtml(line) ||
    _quote.hasMatch(line) ||
    _definition.hasMatch(line);

RegExp _closingFence(String marker) =>
    RegExp('^ {0,3}${marker[0]}{${marker.length},}[ \t]*\$');

Block _readBlock(
  BlockType type,
  List<String> lines,
  md.Document document, {
  required String source,
  required String gap,
  required String trailing,
  required String language,
}) {
  final first = lines.first;
  var content = lines.join('\n');
  var indent = 0;
  var checked = false;
  var task = '';
  TableData? table;
  if (type == BlockType.paragraph && first.trim() == _emptyParagraph) {
    content = '';
  } else if (type.isHeading) {
    final heading = _heading.firstMatch(first);
    content = heading == null
        ? lines.take(lines.length - 1).join('\n')
        : first
              .substring(heading.end)
              .replaceFirst(RegExp(r'(?:^|[ \t]+)#+[ \t]*$'), '')
              .trimRight();
  } else if (type.isList) {
    final item = _list.firstMatch(first)!;
    indent =
        (item[1]!.replaceAll('\t', '    ').length ~/
                (type == BlockType.numbered ? 3 : 2))
            .clamp(0, 6);
    final todo = _todo.firstMatch(first.substring(item.end));
    if (todo != null) checked = todo[1]!.toLowerCase() == 'x';
    content = [
      first.substring(item.end + (todo?.end ?? 0)),
      ...lines.skip(1).map((line) => line.trimLeft()),
    ].join('\n');
    if (todo != null) (content, task) = splitTaskComment(content);
  } else if (type == BlockType.quote) {
    content = lines.map((line) => line.replaceFirst(_quote, '')).join('\n');
  } else if (type == BlockType.code) {
    final closed =
        lines.length > 1 &&
        _closingFence(_fence.firstMatch(first)![1]!).hasMatch(lines.last);
    content = lines
        .sublist(1, closed ? lines.length - 1 : lines.length)
        .join('\n');
  } else if ((type == BlockType.paragraph ? _indent.firstMatch(first) : null)
      case final leading?) {
    indent = (leading[0]!.replaceAll('\t', '    ').length ~/ 2).clamp(0, 6);
    content = lines.map((line) => line.replaceFirst(_indent, '')).join('\n');
  } else if (type == BlockType.table) {
    final parsed = MarkdownTable.fromSlice(content);
    if (parsed != null) {
      table = TableData(
        parsed.rows.map(
          (row) => row.map((cell) => parseInline(cell, document)),
        ),
        parsed.aligns,
      );
    }
  }
  if (type == BlockType.paragraph && content.contains('![')) {
    final nodes = document.parseInline(content);
    if (nodes.singleOrNull case md.Element(tag: 'img')) {
      type = BlockType.image;
    } else if (_containsImage(nodes)) {
      type = BlockType.raw;
    }
  }
  final callout =
      type == BlockType.quote &&
      CalloutHeader.parse(content.split('\n').first) != null;
  if (!callout &&
      !type.isCodeLike &&
      type.hasText &&
      inlineMath.hasMatch(content)) {
    type = BlockType.raw;
  }
  return Block(
    type: type,
    indent: indent,
    checked: checked,
    language: language,
    task: task,
    text: type.isCodeLike
        ? RichText(content)
        : type.hasText
        ? callout
              ? RichText(content)
              : parseInline(content, document)
        : null,
    table: table,
    source: source,
    gap: gap,
    trailing: trailing,
    dirty: false,
  );
}

typedef SerializedBlock = ({
  Block block,
  int start,
  int end,
  int line,
  String source,
});

String serializeBlocks(List<Block> blocks, {List<SerializedBlock>? positions}) {
  final output = StringBuffer();
  final numbers = <int, int>{};
  var line = 0;
  Block? previous;
  String previousSource = '';
  for (final block in blocks) {
    if (block.type != BlockType.numbered && !block.type.isList) numbers.clear();
    numbers.removeWhere((level, _) => level > block.indent);
    if (block.type.isList && block.type != BlockType.numbered) {
      numbers.remove(block.indent);
    }
    final number = block.type == BlockType.numbered
        ? numbers.update(block.indent, (n) => n + 1, ifAbsent: () => 1)
        : 0;
    final source = serializeBlock(block, number: number);
    final gap = previous == null
        ? block.gap
        : !block.moved &&
              (!block.dirty || block.source != null) &&
              block.gap.isNotEmpty
        ? block.gap
        : source.isEmpty || previousSource.isEmpty
        ? ''
        : previous.type.isList && block.type.isList
        ? '\n'
        : '\n\n';
    output.write(gap);
    line += _lines.allMatches(gap).length;
    final start = output.length;
    output.write(source);
    positions?.add((
      block: block,
      start: start,
      end: output.length,
      line: line,
      source: source,
    ));
    line += _lines.allMatches(source).length;
    previous = block;
    previousSource = source;
  }
  if (blocks.isNotEmpty) output.write(blocks.last.trailing);
  return output.toString();
}

String serializeBlock(Block block, {int number = 1}) {
  if ((!block.dirty && !block.moved ||
          block.type == BlockType.raw ||
          block.type == BlockType.image) &&
      block.source != null) {
    return block.source!;
  }
  if (block._cachedSource != null && block._cachedNumber == number) {
    return block._cachedSource!;
  }
  final inline = block.type.hasText && !block.type.isCodeLike
      ? serializeInline(block.text)
      : '';
  final prefix = switch (block.type) {
    BlockType.heading1 => '# ',
    BlockType.heading2 => '## ',
    BlockType.heading3 => '### ',
    BlockType.heading4 => '#### ',
    BlockType.heading5 => '##### ',
    BlockType.heading6 => '###### ',
    BlockType.bulleted => '- ',
    BlockType.numbered => '$number. ',
    BlockType.todo => block.checked ? '- [x] ' : '- [ ] ',
    BlockType.quote => '> ',
    _ => '',
  };
  final result = switch (block.type) {
    BlockType.code => _codeBlock(block),
    BlockType.html => block.text.text,
    BlockType.paragraph when block.text.text.isEmpty => _emptyParagraph,
    BlockType.divider => '---',
    BlockType.quote
        when CalloutHeader.parse(block.text.text.split('\n').first) != null =>
      serializeInline(
        block.text,
        escapeText: false,
      ).split('\n').map((line) => '> $line').join('\n'),
    BlockType.table => _serializeTable(block.table ?? TableData.empty()),
    BlockType.raw || BlockType.image => block.source ?? '',
    _ =>
      '${' ' * (block.indent * (block.type == BlockType.numbered ? 3 : 2))}$prefix$inline'
          '${block.type == BlockType.todo && block.task.isNotEmpty ? ' ${block.task}' : ''}',
  };
  block._cachedNumber = number;
  return block._cachedSource = result;
}

String _codeBlock(Block block) {
  final text = block.text.text;
  final length = _ticks
      .allMatches(text)
      .fold(
        3,
        (width, match) =>
            match[0]!.length >= width ? match[0]!.length + 1 : width,
      );
  final fence = '\x60' * length;
  return '$fence${block.language}\n$text\n$fence';
}

String _serializeTable(TableData table) => MarkdownTable(
  firstLine: 0,
  lastLine: 0,
  row: 0,
  column: 0,
  rows: table.rows.map((row) => row.map(serializeInline).toList()).toList(),
  aligns: table.aligns,
).format();
