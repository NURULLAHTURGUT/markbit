import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/data/html_export.dart';
import 'package:markbit/data/html_sanitizer.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markdown/markdown.dart' as md;

void main() {
  group('HtmlSanitizer', () {
    test('leaves Markdown output byte for byte unchanged', () {
      final html = md.markdownToHtml(
        '# Title\n\n- [x] done\n- [ ] todo\n\n'
        '![a](data:image/png;base64,AAA "t")\n\n'
        '[link](https://a.b?x=1&y=2) [mail](mailto:a@b.c) [sec](#part)\n\n'
        '| a | b |\n|---|:-:|\n| 1 | 2 |\n\n'
        '```dart\nfinal a = b < c && d > e;\n```\n\n'
        '> quote with `code` and **bold** ~~gone~~\n',
        extensionSet: md.ExtensionSet.gitHubFlavored,
      );
      expect(HtmlSanitizer.clean(html), html);
    });

    test('drops active elements together with their content', () {
      final out = HtmlSanitizer.clean(
        '<p>a</p><script>alert(1)</script><SCRIPT src=x></SCRIPT>'
        '<iframe src="https://e.x">x</iframe><style>*{}</style>'
        '<svg onload=alert(1)><circle/></svg><object data=x></object>b',
      );
      expect(out, '<p>a</p>b');
    });

    test('strips event handlers and dangerous links', () {
      expect(
        HtmlSanitizer.clean('<img src="x.png" onerror="alert(1)">'),
        '<img src="x.png">',
      );
      expect(
        HtmlSanitizer.clean('<a href="javascript:alert(1)">x</a>'),
        '<a>x</a>',
      );
      expect(
        HtmlSanitizer.clean('<a href="jav&#x61;script&colon;alert(1)">x</a>'),
        '<a>x</a>',
      );
      expect(
        HtmlSanitizer.clean('<a href=" java\tscript:alert(1)">x</a>'),
        '<a>x</a>',
      );
      expect(
        HtmlSanitizer.clean('<img src="data:text/html;base64,PHNjcmlwdD4=">'),
        '<img>',
      );
      expect(
        HtmlSanitizer.clean(
          '<a href="file:///C:/Windows/system32/calc.exe">x</a>',
        ),
        '<a>x</a>',
      );
      expect(
        HtmlSanitizer.clean(
          '<span style="background:url(javascript:x)">s</span>',
        ),
        '<span>s</span>',
      );
    });

    test('keeps safe formatting, colours and task checkboxes', () {
      const safe =
          '<span style="color:#e11d48">red</span> <mark>hi</mark> '
          '<details open><summary>s</summary>b</details> '
          '<input type="checkbox" checked="true"></input> <u>u</u>';
      expect(HtmlSanitizer.clean(safe), safe);
      expect(HtmlSanitizer.clean('<input type="text" value="x">'), '');
      expect(HtmlSanitizer.clean('<form action=x><b>b</b></form>'), '<b>b</b>');
    });

    test('a stray or broken tag can not start markup', () {
      expect(
        HtmlSanitizer.clean('a < b <img src=x onerror=alert(1)//'),
        'a &lt; b &lt;img src=x onerror=alert(1)//',
      );
      expect(HtmlSanitizer.clean('<!-- hidden --><p>x</p>'), '<p>x</p>');
    });
  });

  test('exported pages carry no script from the note', () {
    final note = Note(
      id: 'n1',
      title: 'Exported',
      body:
          'Hello <img src=x onerror="alert(1)"> world\n\n'
          '<script>steal()</script>\n\n[x](javascript:alert(2))',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final page = HtmlExport.page(note);
    expect(page, isNot(contains('onerror')));
    expect(page, isNot(contains('steal()')));
    expect(page, isNot(contains('javascript:')));
    expect(page, contains('Hello'));
  });
}
