import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/features/editor/blocks/block_model.dart';

void main() {
  void check(String body) {
    final blocks = parseBlocks(body);
    final positions = <SerializedBlock>[];
    expect(serializeBlocks(blocks, positions: positions), body);
    for (final block in positions) {
      expect(body.substring(block.start, block.end), block.source);
      expect(
        '\n'.allMatches(body.substring(0, block.start)).length,
        block.line,
      );
    }
  }

  test('preserves source offsets, gaps, CRLF and mixed block kinds', () {
    const body =
        '---\r\ntitle: Note\r\n---\r\n\r\n'
        '# Heading\r\nparagraph\r\nline two\n\n'
        '- [ ] task\n  - nested\nlazy continuation\n\n  follow-up\n\n'
        '> quote\n> another line\n\n'
        '| a | b |\n| :--- | ---: |\n| c | d |\n\n'
        '````mermaid extra\n```\n\n````\n\n***\n\n![alt](image.png)\n  \n';
    check(body);
    expect(parseBlocks(body).map((block) => block.type), [
      BlockType.raw,
      BlockType.heading1,
      BlockType.paragraph,
      BlockType.todo,
      BlockType.bulleted,
      BlockType.paragraph,
      BlockType.quote,
      BlockType.table,
      BlockType.raw,
      BlockType.divider,
      BlockType.image,
    ]);
  });

  test('round-trips randomized blocks, whitespace and partial syntax', () {
    final random = Random(313);
    const lines = [
      '',
      ' ',
      '\t',
      '#',
      '# head',
      '---',
      'text 🪴',
      '- [x] done',
      '\t- nested',
      '~~~',
      '````foo',
      '```',
      '> quote',
      r'$$',
      '| a | b |',
      '| :- | -: |',
      '![pic](attachment:1)',
      r'| a\|b |',
      '<div>',
      '  continuation',
    ];
    for (var i = 0; i < 600; i++) {
      final body = StringBuffer();
      for (var j = random.nextInt(70); j > 0; j--) {
        body.write(lines[random.nextInt(lines.length)]);
        if (j > 1 || random.nextBool()) {
          body.write(random.nextBool() ? '\n' : '\r\n');
        }
      }
      check(body.toString());
    }
  });

  test('round-trips seeded Markdown and repository fixtures', () {
    final files = [
      File('lib/data/seed.dart'),
      ...Directory('test').listSync(recursive: true).whereType<File>(),
    ];
    for (final file in files) {
      if (file.path.endsWith('.md')) check(file.readAsStringSync());
      if (!file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final match in RegExp(
        "'''([\\s\\S]*?)'''|\"\"\"([\\s\\S]*?)\"\"\"",
      ).allMatches(source)) {
        check(match[1] ?? match[2]!);
      }
    }
  });
}
