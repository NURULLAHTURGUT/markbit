import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/features/editor/blocks/block_model.dart';

void main() {
  test('untouched notes preserve source, separators and line endings', () {
    final fixtures = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.md'));
    final seed = File('lib/data/seed.dart').readAsStringSync();
    final notes = RegExp("body: (?:r)?'''([\\s\\S]*?)'''").allMatches(seed);
    final samples = [
      '',
      ' \r\n\n  ',
      '---\r\nname: Example\r\n---\r\n\r\n# Title ##\r\n\n+ first\r\n  - [X] a\r\n> b\r\n',
      'Heading\n===\n\n[x][ref]\n\n[ref]: https://example.org\n\n[^1]: Note\n',
      '\$\$\nx^2\n\$\$\n\n| A | B |\n| :- | -: |\n| *x* | a\\|b |\n',
      '\x60\x60\x60dart\nvoid main() {}\n\x60\x60\x60',
      for (final file in fixtures) file.readAsStringSync(),
      for (final note in notes) note[1]!,
    ];
    for (final source in samples) {
      expect(serializeBlocks(parseBlocks(source)), source);
    }
  });

  test('parses individual items, marks and reference links', () {
    final blocks = parseBlocks(
      'Setext\n======\n\n- **bold**\n  - [X] [name][id]\n\n[id]: https://example.org',
    );
    expect(blocks.map((b) => b.type), [
      BlockType.heading1,
      BlockType.bulleted,
      BlockType.todo,
      BlockType.raw,
    ]);
    expect(blocks[1].text.text, 'bold');
    expect(blocks[1].text.marks.single.type, MarkType.bold);
    expect(blocks[2].checked, isTrue);
    expect(blocks[2].indent, 1);
    expect(blocks[2].text.text, 'name');
    expect(blocks[2].text.marks.single.href, 'https://example.org');
    expect(
      serializeBlock(blocks[2].copy()),
      '  - [x] [name](https://example.org)',
    );
  });

  test('dirty blocks serialize numbering, escapes, marks and breaks', () {
    final value = RichText('a * b\n# c == x', [
      const Mark(0, 1, MarkType.highlight),
    ]);
    final list = [
      Block(type: BlockType.numbered, text: value),
      Block(type: BlockType.numbered, text: RichText('second')),
      Block(
        type: BlockType.code,
        language: 'dart',
        text: RichText('a\x60\x60\x60'),
      ),
    ];
    final markdown = serializeBlocks(list);
    expect(markdown, contains('\n2. second\n\n'));
    expect(markdown, contains('\x60\x60\x60\x60dart'));
    final parsed = parseBlocks(markdown);
    expect(parsed.map((b) => b.text.text), list.map((b) => b.text.text));
    expect(parsed.first.text.marks.single.type, MarkType.highlight);
  });

  test('edited inline text keeps crossing ranges and styled whitespace', () {
    final value = RichText('a bcd ', [
      const Mark(0, 4, MarkType.bold),
      const Mark(2, 6, MarkType.italic),
    ]);
    final restored = parseInline(serializeInline(value));
    expect(restored.text, value.text);
    expect(
      restored.marks.map((mark) => (mark.start, mark.end, mark.type)),
      value.marks.map((mark) => (mark.start, mark.end, mark.type)),
    );
  });

  test('HTML and headings retain their type and source when edited', () {
    const source =
        '<section>\r\n  <p>Text</p>\r\n</section>\r\n\r\n'
        '#### Fourth ##\r\n##### Fifth\r\n###### Sixth';
    final blocks = parseBlocks(source);
    expect(blocks.map((b) => b.type), [
      BlockType.html,
      BlockType.heading4,
      BlockType.heading5,
      BlockType.heading6,
    ]);
    expect(blocks.first.text.text, '<section>\n  <p>Text</p>\n</section>');
    expect(serializeBlocks(blocks), source);
    for (final block in blocks) {
      final edited = block.copy(text: block.text.append(RichText(' changed')));
      final restored = parseBlocks(serializeBlock(edited)).single;
      expect(restored.type, block.type);
      expect(restored.text.text, edited.text.text);
    }
  });

  test(
    'intentional empty paragraphs survive while blank separators stay gaps',
    () {
      final source = serializeBlocks([
        Block(text: RichText('Before')),
        Block(),
        Block(),
        Block(text: RichText('After')),
        Block(),
      ]);
      expect(source, 'Before\n\n&nbsp;\n\n&nbsp;\n\nAfter\n\n&nbsp;');
      final restored = parseBlocks(source);
      expect(restored.map((b) => b.text.text), ['Before', '', '', 'After', '']);
      expect(serializeBlocks(restored), source);
      expect(
        parseBlocks('Before\n&nbsp;\n&nbsp;\nAfter').map((b) => b.text.text),
        ['Before', '', '', 'After'],
      );
      expect(parseBlocks('Before\n \n\nAfter').map((b) => b.text.text), [
        'Before',
        'After',
      ]);
    },
  );

  test('random crossing inline marks round-trip without HTML tags', () {
    final random = Random(81937);
    const alphabet = 'abc xyz!?*_`=~[]0&\n';
    for (var trial = 0; trial < 3000; trial++) {
      final text = List.generate(
        5 + random.nextInt(25),
        (_) => alphabet[random.nextInt(alphabet.length)],
      ).join();
      final marks = <Mark>[];
      for (final type in MarkType.values.take(6)) {
        if (random.nextInt(4) == 0) continue;
        final start = random.nextInt(text.length);
        final end = start + 1 + random.nextInt(text.length - start);
        marks.add(
          Mark(
            start,
            end,
            type,
            href: type == MarkType.link ? 'https://example.org/a_(b)' : null,
          ),
        );
      }
      final rich = RichText(text, marks);
      final markdown = serializeInline(rich);
      expect(
        markdown,
        isNot(matches(RegExp(r'</?[a-zA-Z][a-zA-Z0-9]*(?=[\s/>])'))),
      );
      final restored = parseInline(markdown);
      expect(restored.text, rich.text, reason: 'trial $trial: $markdown');
      expect(
        restored.marks.map((m) => (m.start, m.end, m.type, m.href)),
        unorderedEquals(
          rich.marks.map((m) => (m.start, m.end, m.type, m.href)),
        ),
        reason: 'trial $trial: $markdown',
      );
    }
  });

  test('footnote references display numbers and keep their labels on edit', () {
    final blocks = parseBlocks('Text[^id].\n\n[^id]: The footnote.');
    final prose = blocks.first;
    expect(prose.text.text, 'Text¹.');
    expect(prose.text.marks.single.footnote, 'id');
    expect(blocks.last.type, BlockType.raw);
    final edited = prose.copy(text: prose.text.append(RichText(' More')));
    expect(serializeBlock(edited), 'Text[^id]. More');
  });
}
