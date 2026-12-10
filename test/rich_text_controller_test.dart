import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/features/editor/blocks/block_model.dart';
import 'package:markbit/features/editor/blocks/rich_text_controller.dart';

void main() {
  void enter(RichTextController controller, String text, {int? caret}) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    );
  }

  for (final (source, label, type) in [
    ('**bold**', 'bold', MarkType.bold),
    ('*italic*', 'italic', MarkType.italic),
    ('_i_', 'i', MarkType.italic),
    ('\x60code\x60', 'code', MarkType.code),
    ('~~strike~~', 'strike', MarkType.strike),
    ('==h==', 'h', MarkType.highlight),
    ('[text](https://example.org)', 'text', MarkType.link),
  ]) {
    test('autoformats $source and provides the literal undo value', () {
      final undoValues = <RichText>[];
      final controller = RichTextController(
        RichText(''),
        onEdit: (_, _, {literal, typing = false}) {
          if (literal != null) undoValues.add(literal);
        },
      );
      addTearDown(controller.dispose);
      for (final char in source.split('')) {
        enter(controller, controller.text + char);
      }
      expect(controller.text, label);
      expect(controller.marks.single.type, type);

      expect(undoValues.single.text, source);
    });
  }

  test('pending marks extend at end and toggling selection splits a mark', () {
    final c = RichTextController(RichText('alpha'));
    addTearDown(c.dispose);
    c.selection = const TextSelection.collapsed(offset: 5);
    c.toggleMark(MarkType.bold);
    enter(c, 'alphabet');
    expect(c.marks.single.start, 5);
    expect(c.marks.single.end, 8);
    c.selection = const TextSelection(baseOffset: 6, extentOffset: 7);
    c.toggleMark(MarkType.bold);
    expect(c.marks.map((m) => (m.start, m.end)), [(5, 6), (7, 8)]);
    c.selection = const TextSelection.collapsed(offset: 8);
    enter(c, 'alphabets');
    expect(c.marks.last.end, 9);
  });

  test('typing at the end of a code or link span leaves the span', () {
    final c = RichTextController(
      RichText('url', [
        const Mark(0, 3, MarkType.link, href: 'https://example.org'),
        const Mark(0, 3, MarkType.code),
      ]),
    );
    addTearDown(c.dispose);
    c.selection = const TextSelection.collapsed(offset: 3);
    enter(c, 'url!');
    expect(c.marks.map((mark) => mark.end), [3, 3]);
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    enter(c, '!', caret: 0);
    expect(c.marks, isEmpty);
  });

  test('does not autoformat composing text until the IME commits it', () {
    final c = RichTextController(RichText(''));
    addTearDown(c.dispose);
    c.value = const TextEditingValue(
      text: '**字**',
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 0, end: 5),
    );
    expect(c.text, '**字**');
    c.value = c.value.copyWith(composing: TextRange.empty);
    expect(c.text, '字');
    expect(c.marks.single.type, MarkType.bold);
  });
}
