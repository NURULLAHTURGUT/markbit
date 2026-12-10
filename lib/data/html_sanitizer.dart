/// Makes note HTML safe to open in a browser.
///
/// Notes may contain raw HTML, which Markdown passes through unchanged. An
/// exported page must not run any of it, so this keeps an allow-list of
/// formatting tags and attributes, drops active elements (`script`,
/// `iframe`, `svg`, forms, …) together with their content, strips event
/// handlers and only keeps links to the web, mail, page anchors, relative
/// files and embedded raster images. Markup that is already safe, such as
/// everything Markdown itself generates, comes out byte for byte the same.
abstract final class HtmlSanitizer {
  static const _allowedTags = {
    'a',
    'abbr',
    'b',
    'bdi',
    'bdo',
    'blockquote',
    'br',
    'caption',
    'center',
    'cite',
    'code',
    'col',
    'colgroup',
    'dd',
    'del',
    'details',
    'dfn',
    'div',
    'dl',
    'dt',
    'em',
    'figcaption',
    'figure',
    'font',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'hr',
    'i',
    'img',
    'input',
    'ins',
    'kbd',
    'li',
    'mark',
    'ol',
    'p',
    'pre',
    'q',
    'rp',
    'rt',
    'ruby',
    's',
    'samp',
    'section',
    'small',
    'span',
    'strike',
    'strong',
    'sub',
    'summary',
    'sup',
    'table',
    'tbody',
    'td',
    'tfoot',
    'th',
    'thead',
    'time',
    'tr',
    'tt',
    'u',
    'ul',
    'var',
    'wbr',
  };

  /// Removed together with everything inside them.
  static const _droppedWithContent = {
    'script',
    'style',
    'iframe',
    'frame',
    'frameset',
    'object',
    'embed',
    'applet',
    'noscript',
    'noembed',
    'noframes',
    'template',
    'textarea',
    'title',
    'xmp',
    'plaintext',
    'svg',
    'math',
    'select',
    'head',
  };

  static const _allowedAttributes = {
    'align',
    'alt',
    'checked',
    'cite',
    'class',
    'color',
    'colspan',
    'datetime',
    'dir',
    'disabled',
    'height',
    'href',
    'id',
    'lang',
    'open',
    'reversed',
    'rowspan',
    'span',
    'src',
    'start',
    'style',
    'title',
    'type',
    'valign',
    'value',
    'width',
  };

  static const _urlAttributes = {'href', 'src', 'cite'};

  static final _token = RegExp(
    r'<!--[\s\S]*?(?:-->|$)'
    r'|<![^>]*>|<\?[^>]*>'
    r'''|<(/?)([A-Za-z][A-Za-z0-9-]*)((?:\s+[^\s"'>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?)*)\s*(/?)>''',
  );
  static final _attribute = RegExp(
    r'''([^\s"'>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?''',
  );

  static String clean(String html) {
    final out = StringBuffer();
    var at = 0;
    while (at < html.length) {
      final m = _token.allMatches(html, at).firstOrNull;
      if (m == null) {
        out.write(_text(html.substring(at)));
        break;
      }
      out.write(_text(html.substring(at, m.start)));
      final end = m.end;
      final name = m[2]?.toLowerCase();
      if (name == null) {
        // Comment, doctype or processing instruction.
        at = end;
        continue;
      }
      final closing = m[1] == '/';
      if (_droppedWithContent.contains(name)) {
        at = closing ? end : _skipPast(html, end, name);
        continue;
      }
      if (!_allowedTags.contains(name)) {
        // Unknown tag: its text stays, the tag goes.
        at = end;
        continue;
      }
      out.write(closing ? '</$name>' : _openTag(m[0]!, name, m[3]!, m[4]!));
      at = end;
    }
    return out.toString();
  }

  /// Text between tags: a stray `<` can never start markup.
  static String _text(String text) => text.replaceAll('<', '&lt;');

  /// Index just past the `</name>` that closes a dropped element.
  static int _skipPast(String html, int from, String name) {
    final close = RegExp('</$name\\s*>', caseSensitive: false);
    return close.allMatches(html, from).firstOrNull?.end ?? html.length;
  }

  static String _openTag(
    String original,
    String name,
    String attributes,
    String selfClosing,
  ) {
    final kept = <String>[];
    var changed = false;
    var checkbox = false;
    for (final a in _attribute.allMatches(attributes)) {
      final attr = a[1]!.toLowerCase();
      final value = a[2] ?? a[3] ?? a[4];
      if (attr == 'type' && value?.toLowerCase() == 'checkbox') checkbox = true;
      final allowed =
          _allowedAttributes.contains(attr) &&
          (!_urlAttributes.contains(attr) || _safeUrl(value ?? '', attr)) &&
          (attr != 'style' || _safeStyle(value ?? ''));
      if (allowed) {
        kept.add(
          value == null ? attr : '$attr="${value.replaceAll('"', '&quot;')}"',
        );
      } else {
        changed = true;
      }
    }
    // The only input a note may carry is a task checkbox.
    if (name == 'input' && !checkbox) return '';
    if (!changed) return original;
    final tail = selfClosing.isEmpty ? '>' : ' />';
    return kept.isEmpty ? '<$name$tail' : '<$name ${kept.join(' ')}$tail';
  }

  static bool _safeUrl(String value, String attribute) {
    final plain = _decodeEntities(
      value,
    ).replaceAll(RegExp(r'[\x00-\x20\x7f]'), '').toLowerCase();
    final scheme = RegExp(r'^([a-z][a-z0-9+.\-]*):').firstMatch(plain)?[1];
    if (scheme == null) return true; // Relative path or #anchor.
    if (scheme == 'http' || scheme == 'https') return true;
    if (scheme == 'mailto') return attribute == 'href';
    return attribute == 'src' &&
        RegExp(r'^data:image/(png|jpe?g|gif|webp|bmp|avif);').hasMatch(plain);
  }

  static bool _safeStyle(String value) {
    final plain = _decodeEntities(value).toLowerCase();
    return !RegExp(
      r'expression\s*\(|javascript:|vbscript:|behavior\s*:|-moz-binding|@import|url\s*\(',
    ).hasMatch(plain.replaceAll(RegExp(r'\\|/\*.*?\*/', dotAll: true), ''));
  }

  static String _decodeEntities(String s) => s
      .replaceAllMapped(
        RegExp(r'&#x([0-9a-f]+);?', caseSensitive: false),
        (m) => _char(int.tryParse(m[1]!, radix: 16)),
      )
      .replaceAllMapped(
        RegExp(r'&#([0-9]+);?'),
        (m) => _char(int.tryParse(m[1]!)),
      )
      .replaceAll(RegExp(r'&colon;', caseSensitive: false), ':')
      .replaceAll(RegExp(r'&(tab|newline);', caseSensitive: false), '')
      .replaceAll(RegExp(r'&amp;', caseSensitive: false), '&');

  static String _char(int? code) =>
      code == null || code > 0x10FFFF ? '' : String.fromCharCode(code);
}
