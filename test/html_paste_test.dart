import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/data/html_paste.dart';

void main() {
  test('web HTML keeps headings, lists, links and emphasis', () {
    const html =
        '<h2>Plan</h2><p>Read <a href="https://a.dev">the docs</a> and '
        '<strong>ship</strong> <em>soon</em>.</p>'
        '<ul><li>One</li><li>Two</li></ul>';
    expect(
      clipboardHtmlToMarkdown(html),
      '## Plan\n\n'
      'Read [the docs](https://a.dev) and **ship** *soon*.\n'
      '- One\n- Two',
    );
  });

  test('the Windows clipboard header and fragment markers are removed', () {
    const raw =
        'Version:0.9\r\nStartHTML:00000097\r\nEndHTML:00000200\r\n'
        '<html><body><!--StartFragment--><b>Bold</b> text'
        '<!--EndFragment--></body></html>\x00';
    expect(clipboardHtmlToMarkdown(raw), '**Bold** text');
  });

  test('Google Docs wrapper does not make everything bold', () {
    const html =
        '<b style="font-weight:normal;" id="docs-internal-guid-1">'
        '<p><span>Plain</span> <a href="https://x.dev">link</a></p></b>';
    expect(clipboardHtmlToMarkdown(html), 'Plain [link](https://x.dev)');
  });

  test('HTML without structure pastes as plain text', () {
    const code = '<div><span style="color:red">final</span> x = 1;</div>';
    expect(clipboardHtmlToMarkdown(code), isNull);
    expect(clipboardHtmlToMarkdown('no markup'), isNull);
  });

  test('embedded image data and empty links are dropped', () {
    const html =
        '<p><img src="data:image/png;base64,AAAA"><a>anchor</a> '
        '<img src="https://x.dev/a.png"></p>';
    expect(clipboardHtmlToMarkdown(html), 'anchor ![](https://x.dev/a.png)');
  });
}
