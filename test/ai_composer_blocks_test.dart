// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/features/ai/agent_blocks.dart';
import 'package:markbit/features/ai/composer_widgets.dart';

void main() {
  group('TokenTextController', () {
    test('a token is one character and spells out in plain text', () {
      final c = TokenTextController()..text = 'Explain @Fi';
      c.insertToken(const AiToken.note('n1', 'Fibonacci'), 8, 11);
      expect(c.text, 'Explain ${TokenTextController.mark} ');
      expect(c.tokens.single.id, 'n1');
      expect(c.plainText, 'Explain @Fibonacci ');
    });

    test('deleting the placeholder removes the whole token', () {
      final c = TokenTextController()..text = '/';
      c.insertToken(const AiToken.command('Summarize it.', 'Summarize'), 0, 1);
      // Replacing the whole text (mark included) drops the token.
      c.text = 'Hello ${TokenTextController.mark} world';
      expect(c.tokens, isEmpty);
      c
        ..text = ''
        ..insertToken(const AiToken.command('S.', 'Summarize'), 0, 0);
      // Typing in front of the chip keeps it.
      c.text = 'Hi ${TokenTextController.mark} ';
      expect(c.tokens, hasLength(1));
      // Backspacing over the chip deletes the token.
      c.text = 'Hi  ';
      expect(c.tokens, isEmpty);
    });

    test('pasted placeholders without a token are stripped', () {
      final c = TokenTextController();
      c.value = TextEditingValue(
        text: 'a${TokenTextController.mark}b',
        selection: const TextSelection.collapsed(offset: 3),
      );
      expect(c.text, 'ab');
      expect(c.selection.baseOffset, 2);
    });
  });

  group('activeTrigger', () {
    TextEditingValue at(String text) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );

    test('finds @ mentions after a space', () {
      final t = activeTrigger(at('look at @fib'))!;
      expect(t.char, '@');
      expect(t.query, 'fib');
      expect(t.start, 8);
    });

    test('only offers / commands at the start of the prompt', () {
      expect(activeTrigger(at('/sum'))?.char, '/');
      expect(activeTrigger(at('see /sum')), isNull);
    });

    test('ignores e-mail addresses', () {
      expect(activeTrigger(at('mail me@x')), isNull);
    });
  });

  group('AiQuestion.parse', () {
    test('reads questions, options and the Other row', () {
      final q = AiQuestion.parse(
        '{"questions":[{"id":"a","question":"Pick one?","select":"multiple",'
        '"options":[{"value":"x","label":"X","description":"d"},'
        '{"label":"Y"}],"other":true}]}',
      );
      expect(q, hasLength(1));
      expect(q.single.multiple, isTrue);
      expect(q.single.other, isTrue);
      expect(q.single.options.map((o) => o.value), ['x', 'Y']);
    });

    test('invalid or partial JSON yields no questions', () {
      expect(AiQuestion.parse('{"questions":[{"question":'), isEmpty);
      expect(AiQuestion.parse('not json'), isEmpty);
    });
  });

  test('answerSources collects unique cited links', () {
    final s = answerSources(
      'See [A](https://a.com/x) and [B](https://b.org) and [A](https://a.com/x).',
    );
    expect(s.map((e) => e.domain), ['a.com', 'b.org']);
  });

  test('AiAgentProgress parses step states', () {
    final steps = AiAgentProgress.parse('- [x] one\n- [~] two\n- [ ] three');
    expect(steps.map((s) => s.$1), [
      AiStepState.done,
      AiStepState.running,
      AiStepState.pending,
    ]);
  });
}
