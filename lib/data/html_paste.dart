import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

import 'importers.dart' show xhtmlToMarkdown;

/// Tags whose presence makes copied HTML worth converting. HTML made only
/// of `div`, `span` and `br` (code editors, terminals) pastes as plain text.
const _structure = {
  'a', 'b', 'strong', 'i', 'em', 's', 'del', 'strike', 'code', 'pre', //
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'ul', 'ol', 'li', 'blockquote',
  'table', 'hr', 'img',
};

const _dropped = {
  'script',
  'style',
  'head',
  'meta',
  'title',
  'link',
  'noscript',
  'template',
};

/// Markdown for HTML copied from a web page or document, keeping headings,
/// lists, links, emphasis, quotes, code and tables. Returns null when the
/// HTML has no such structure, so the plain text is pasted instead.
///
/// Accepts the Windows clipboard format too, whose header and
/// `<!--StartFragment-->` markers surround the copied HTML.
String? clipboardHtmlToMarkdown(String raw) {
  var source = raw.replaceAll('\x00', '');
  const startMark = '<!--StartFragment-->';
  final start = source.indexOf(startMark);
  final end = source.indexOf('<!--EndFragment-->');
  if (start >= 0 && end > start) {
    source = source.substring(start + startMark.length, end);
  } else {
    final first = source.indexOf('<');
    if (first < 0) return null;
    source = source.substring(first);
  }
  final fragment = html.parseFragment(source);
  if (!fragment.nodes.any(_structured)) return null;
  final root = XmlElement(XmlName.parts('div'));
  for (final node in fragment.nodes) {
    if (_toXml(node) case final converted?) root.children.add(converted);
  }
  final markdown = _tidy(xhtmlToMarkdown(root));
  return markdown.isEmpty ? null : markdown;
}

/// The converter pads emphasis with a space; outside code, folds the
/// doubled spaces this leaves and the space before punctuation.
String _tidy(String markdown) {
  var fenced = false;
  final lines = <String>[];
  for (final line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      fenced = !fenced;
      lines.add(line);
    } else if (fenced) {
      lines.add(line);
    } else {
      lines.add(
        line
            .replaceAll(RegExp(r'(?<=\S) {2,}'), ' ')
            .replaceAll(RegExp(r'(?<=[*~]) (?=[.,;:!?)])'), ''),
      );
    }
  }
  return lines.join('\n');
}

bool _structured(dom.Node node) =>
    node is dom.Element &&
        !_dropped.contains(node.localName) &&
        (_structure.contains(node.localName) && !_plainBold(node) ||
            node.nodes.any(_structured)) ||
    node is dom.DocumentFragment && node.nodes.any(_structured);

/// Google Docs wraps every copy in `<b style="font-weight:normal">`.
bool _plainBold(dom.Element element) =>
    element.localName == 'b' &&
    (element.attributes['style'] ?? '')
        .replaceAll(' ', '')
        .contains('font-weight:normal');

XmlNode? _toXml(dom.Node node) {
  if (node is dom.Text) return XmlText(node.data);
  if (node is! dom.Element) return null;
  var tag = node.localName ?? 'span';
  if (_dropped.contains(tag)) return null;
  final href = node.attributes['href'];
  final src = node.attributes['src'];
  // Embedded image data would flood the note text; links without a target
  // and the Google Docs wrapper are just text.
  if (tag == 'img' && (src == null || src.startsWith('data:'))) return null;
  if (tag == 'a' && (href == null || href.isEmpty)) tag = 'span';
  if (_plainBold(node)) tag = 'span';
  final element = XmlElement(XmlName.parts(tag), [
    if (tag == 'a') XmlAttribute(XmlName.parts('href'), href!),
    if (tag == 'img') XmlAttribute(XmlName.parts('src'), src!),
  ]);
  for (final child in node.nodes) {
    if (_toXml(child) case final converted?) element.children.add(converted);
  }
  return element;
}
