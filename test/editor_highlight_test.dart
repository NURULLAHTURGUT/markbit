import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/domain/colored_text.dart';
import 'package:markbit/features/editor/highlight/highlighter.dart';

void main() {
  test('==highlight== needs marks that hug the text', () {
    expect(
      highlightPattern.firstMatch('a ==ekran tasarla be==n')?[1],
      'ekran tasarla be',
    );
    expect(highlightPattern.hasMatch('a == b == c'), isFalse);
    expect(highlightPattern.hasMatch('x ==== y'), isFalse);
  });

  test('editor source styles highlight and strikethrough', () {
    final tokens = tokenizeMarkdown('one ==two== ~~three~~');
    expect(tokens.map((t) => t.tok), containsAll([Tok.mark, Tok.strike]));
    final mark = tokens.firstWhere((t) => t.tok == Tok.mark);
    expect('one ==two== ~~three~~'.substring(mark.start, mark.end), '==two==');
  });
}
