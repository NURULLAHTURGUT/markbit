import '../../../data/models/note.dart';
import '../../../data/note_attachment_service.dart';
import '../../dialogs/dialogs.dart';
import '../../dialogs/task_meta.dart';
import 'dart:collection';
import 'dart:typed_data';
import 'image_gallery.dart';
import '../../../data/note_images.dart';
import '../../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import '../../../core/util/external_links.dart';

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../domain/markdown_callout.dart';
import '../../../domain/markdown_extras.dart';
import '../../../domain/markdown_utils.dart';
import '../../../domain/note_tasks.dart' show TaskMeta;
import 'callout_view.dart';
import 'code_block_view.dart';
import '../../../domain/visual_block.dart';
import '../../../domain/ai/ai_visuals.dart';
import 'visual_block_view.dart';
import '../../../domain/colored_text.dart';
import '../../../domain/mermaid.dart';
import 'markdown_extras_view.dart';
import 'mermaid_view.dart';
import '../../../core/widgets/kit/pressable.dart';
import '../../../core/widgets/kit/toggles.dart';
import 'note_image_view.dart';

export 'note_image_view.dart' show ImageLayout;

MarkdownStyleSheet markdownStyleSheet(
  BuildContext context, {
  double fontSize = 15,
}) {
  final p = context.palette;
  final theme = Theme.of(context);
  final body = TextStyle(color: p.text, fontSize: fontSize, height: 1.65);
  TextStyle heading(double size) => TextStyle(
    color: p.synHeading,
    fontSize: size * fontSize / 15,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );

  return MarkdownStyleSheet.fromTheme(theme).copyWith(
    p: body,
    pPadding: const EdgeInsets.only(bottom: 2),
    a: TextStyle(
      color: p.accent,
      decoration: TextDecoration.underline,
      decorationColor: p.accent.withValues(alpha: 0.5),
    ),
    h1: heading(28),
    h2: heading(22).copyWith(fontWeight: const FontWeight(650)),
    h3: heading(18).copyWith(fontWeight: FontWeight.w600),
    h4: heading(16.5),
    h5: heading(15),
    h6: heading(14).copyWith(color: p.textMuted),
    h1Padding: const EdgeInsets.only(top: Sp.lg, bottom: Sp.xs),
    h2Padding: const EdgeInsets.only(top: Sp.lg, bottom: Sp.xs),
    h3Padding: const EdgeInsets.only(top: Sp.md),
    strong: TextStyle(color: p.text, fontWeight: FontWeight.w700),
    em: TextStyle(color: p.text, fontStyle: FontStyle.italic),
    del: TextStyle(color: p.textMuted, decoration: TextDecoration.lineThrough),
    code: AppTheme.mono(
      size: 13 * fontSize / 15,
      color: p.synString,
      height: 1.5,
    ).copyWith(backgroundColor: p.codeBg),
    codeblockPadding: const EdgeInsets.all(Sp.md),
    codeblockDecoration: BoxDecoration(
      color: p.codeBg,
      borderRadius: BorderRadius.circular(Rad.md),
    ),
    blockquote: body.copyWith(color: p.textMuted),
    blockquotePadding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.md, Sp.sm),
    blockquoteDecoration: BoxDecoration(
      color: p.accent.withValues(alpha: 0.06),
      border: Border(left: BorderSide(color: p.accent, width: 3)),
      borderRadius: const BorderRadius.horizontal(
        right: Radius.circular(Rad.sm),
      ),
    ),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: p.border, width: 1.5)),
    ),
    tableHead: body.copyWith(fontWeight: FontWeight.w700),
    tableBody: body,
    tableBorder: TableBorder.all(
      color: p.border,
      width: 1,
      borderRadius: BorderRadius.circular(Rad.sm),
    ),
    tableCellsPadding: const EdgeInsets.symmetric(
      horizontal: Sp.md,
      vertical: Sp.sm,
    ),
    tableHeadAlign: TextAlign.left,
    listBullet: body.copyWith(color: p.textMuted),
    listIndent: 24,
    listBulletPadding: const EdgeInsets.only(right: 6),
    blockSpacing: 12,
    checkbox: body.copyWith(color: p.accent),
  );
}

typedef MarkdownImageAction =
    void Function(
      String uri,
      String? title,
      int line,
      int occurrence,
      ImageLayout? layout,
    );

/// Shared Preview and Live Markdown rendering. Line numbers are document-relative.
class MarkdownRenderer {
  MarkdownRenderer({
    this.noteId,
    this.images = const {},
    this.imageColumnWidth,
    this.attachments = const {},
    required this.resolveNoteId,
    required this.onOpenNote,
    required this.onCreateNote,
    required this.onRun,
    this.onEditVisual,
    this.onToggleTask,
    this.onTaskMeta,
    this.onCodeLanguage,
    this.onEditImage,
    this.onSelectImage,
    this.onResizeImage,
    this.onImageResizeActivity,
    this.imageSelectionChanges,
    this.isImageSelected,
    this.footnoteNumbers = const {},
    this.onFootnote,
    Map<String, Uint8List>? imageBytes,
  }) : _imageBytes = imageBytes ?? {};

  final String? noteId;
  final Map<String, String> images;
  final double? imageColumnWidth;
  final Map<String, NoteAttachment> attachments;
  final String? Function(String title) resolveNoteId;
  final ValueChanged<String> onOpenNote;
  final ValueChanged<String> onCreateNote;
  final void Function(String? language, String code) onRun;
  final ValueChanged<CodeSegment>? onEditVisual;
  final void Function(int line, bool checked)? onToggleTask;

  /// A new date, priority or repeat rule for the task on [line].
  final void Function(TaskMeta meta, int? line)? onTaskMeta;
  final void Function(CodeSegment, String)? onCodeLanguage;
  final MarkdownImageAction? onEditImage;
  final VoidCallback? onSelectImage;
  final void Function(String uri, String alt, ImageOptions options)?
  onResizeImage;
  final ValueChanged<bool>? onImageResizeActivity;
  final Listenable? imageSelectionChanges;
  final bool Function()? isImageSelected;
  final Map<String, int> footnoteNumbers;
  final VoidCallback? onFootnote;
  final Map<String, Uint8List> _imageBytes;
  Uint8List _bytes(Uri uri) {
    final key = uri.toString();
    final cached = _imageBytes[key];
    if (cached != null) return cached;
    if (_imageBytes.length >= 32) _imageBytes.remove(_imageBytes.keys.first);
    return _imageBytes[key] = uri.data!.contentAsBytes();
  }

  Future<void> onTapLink(
    BuildContext context,
    String text,
    String? href,
    String title,
  ) async {
    if (href == null) return;
    final uri = Uri.tryParse(href);
    if (uri == null) return;
    if (uri.scheme == 'markbit') {
      if (uri.host == 'attachment' && uri.pathSegments.isNotEmpty) {
        final file = attachments[uri.pathSegments.first];
        if (file != null) {
          try {
            await NoteAttachmentService.open(file);
          } catch (e) {
            if (context.mounted) {
              showToast(
                context,
                context.tr(
                  e is FormatException
                      ? e.message
                      : 'Could not open this attachment.',
                ),
              );
            }
          }
        }
      } else if (uri.host == 'note' && uri.pathSegments.isNotEmpty) {
        onOpenNote(uri.pathSegments.first);
      } else if (uri.host == 'create' && uri.pathSegments.isNotEmpty) {
        onCreateNote(Uri.decodeComponent(uri.pathSegments.first));
      }
      return;
    }
    // Only web and mail links leave the app; a note can not open files or
    // custom protocol handlers.
    await openExternalLink(href);
  }

  List<md.InlineSyntax> inlineSyntaxes() => [
    _TaskMetaSyntax(),
    MathInlineSyntax(),
    if (footnoteNumbers.isNotEmpty) FootnoteRefSyntax(footnoteNumbers),
    FormattedInlineSyntax(),
    InlineRunBoundarySyntax(),
    SoftLineBreakSyntax(),
    ColoredTextSyntax(),
    HighlightSyntax(),
  ];
  Map<String, MarkdownElementBuilder> inlineBuilders() => {
    'markbit-math': MathInlineBuilder(),
    'markbit-fnref': FootnoteRefBuilder((_) => onFootnote?.call()),
    'markbit-task': _TaskMetaBuilder(onTaskMeta),
    'markbit-mark': _ColoredTextBuilder(),
    'markbit-color': _ColoredTextBuilder(),
  };

  Widget prose(
    BuildContext context,
    TextSegment segment,
    MarkdownStyleSheet sheet,
  ) => Builder(builder: (context) => _prose(context, segment, sheet));

  Widget _prose(
    BuildContext context,
    TextSegment segment,
    MarkdownStyleSheet sheet,
  ) {
    final prepared = _proseCache[segment] ??= _prepareProse(segment);
    if (prepared.callouts.isEmpty) return _markdown(context, segment, sheet);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: sheet.blockSpacing ?? Sp.sm,
      children: [
        for (final callout in prepared.callouts) ...[
          if (callout.before case final before?)
            _markdown(context, before, sheet),
          CalloutView(
            key: ValueKey(callout.line),
            header: callout.header,
            body: callout.body.isEmpty
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final part in callout.body)
                        buildSegment(context, part, sheet),
                    ],
                  ),
          ),
        ],
        if (prepared.trailing case final trailing?)
          _markdown(context, trailing, sheet),
      ],
    );
  }

  Widget _markdown(
    BuildContext context,
    TextSegment segment,
    MarkdownStyleSheet sheet,
  ) {
    final prepared = _inlineCache[segment] ??= _prepareInline(segment);
    final taskItems = _TaskListBuilder(prepared.taskLines);
    final imageOccurrences = <String, int>{};
    Widget buildImage(
      Uri uri,
      String? title,
      String? alt, {
      bool gallery = false,
    }) {
      final original = uri.toString();
      final occurrenceKey = "$original\n$title";
      final occurrence = imageOccurrences[occurrenceKey] ?? 0;
      imageOccurrences[occurrenceKey] = occurrence + 1;
      void edit(ImageLayout? layout) => onEditImage?.call(
        original,
        title,
        segment.startLine,
        occurrence,
        layout,
      );
      Widget fallback(String label) =>
          onSelectImage == null && onEditImage == null
          ? Text(label)
          : AppPressable(
              onTap: onSelectImage ?? () => edit(null),
              onDoubleTap: onSelectImage != null && onEditImage != null
                  ? () => edit(null)
                  : null,
              builder: (context, _) => Text(label),
            );
      final resolved = uri.scheme == 'attachment' ? images[uri.path] : original;
      final ImageProvider provider;
      try {
        final source = Uri.parse(resolved ?? '');
        provider = switch (source.scheme) {
          'data' => MemoryImage(_bytes(source)),
          'https' || 'http' => NetworkImage(source.toString()),
          _ => throw const FormatException(),
        };
      } on FormatException {
        return fallback(alt ?? original);
      }
      Widget view() => NoteImageView(
        provider: provider,
        decodeColumnWidth: gallery ? null : imageColumnWidth,
        options: ImageOptions.parse(title, alt: alt ?? ''),
        alt: alt,
        selected: isImageSelected?.call() ?? false,
        onSelect: onSelectImage,
        onEdit: onEditImage == null ? null : edit,
        onResize: onResizeImage == null
            ? null
            : (options) => onResizeImage!(original, alt ?? '', options),
        onResizeActivity: onImageResizeActivity,
      );
      return switch (imageSelectionChanges) {
        final changes? => ListenableBuilder(
          listenable: changes,
          builder: (_, _) => view(),
        ),
        null => view(),
      };
    }

    return MarkdownBody(
      data: prepared.hasWikiLinks
          ? linkifyWikiLinks(segment.text, resolveNoteId)
          : segment.text,
      styleSheet: sheet,
      softLineBreak: true,
      extensionSet: md.ExtensionSet.gitHubFlavored,
      inlineSyntaxes: inlineSyntaxes(),
      blockSyntaxes: [ImageGallerySyntax(), ColoredTextBlockSyntax()],
      builders: {
        'ul': taskItems,
        'ol': taskItems,
        'markbit-gallery': ImageGalleryBuilder(
          (uri, title, alt) => buildImage(uri, title, alt, gallery: true),
        ),
        ...inlineBuilders(),
      },
      onTapLink: (text, href, title) => onTapLink(context, text, href, title),
      imageBuilder: buildImage,

      checkboxBuilder: (value) {
        final line = taskItems.nextLine();
        final style = sheet.p!;
        // As tall as a line of text and without a baseline of its own, so a
        // ticked and an open box sit on the middle of the first line.
        return IgnoreBaseline(
          child: SizedBox(
            height: MediaQuery.textScalerOf(
              context,
            ).scale(style.fontSize! * style.height!),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox.square(
                dimension: Density.icon,
                child: _PreviewTaskCheckbox(
                  checked: value,
                  onChanged: onToggleTask == null || line == null
                      ? null
                      : (checked) => onToggleTask!(line, checked),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget buildSegment(
    BuildContext context,
    BodySegment seg,
    MarkdownStyleSheet sheet,
  ) => switch (seg) {
    TextSegment() => prose(context, seg, sheet),
    CodeSegment(:final info, :final code)
        when info.toLowerCase() == 'math' || info.toLowerCase() == 'latex' =>
      MathBlockView(tex: code),
    CodeSegment(:final info, :final code)
        when info.toLowerCase() == 'mermaid' &&
            aiVisual(info, code) == null &&
            MermaidDiagram.parse(code) != null =>
      MermaidView(diagram: MermaidDiagram.parse(code)!, source: code),
    CodeSegment(:final info, :final code) =>
      aiVisual(info, code) != null || info == VisualBlock.fence
          ? VisualBlockView(
              source: aiVisual(info, code)?.json ?? code,
              onEdit: onEditVisual == null || info != VisualBlock.fence
                  ? null
                  : () => onEditVisual!(seg),
            )
          : CodeBlockView(
              info: info,
              code: code,
              onRun: onRun,
              onLanguage: onCodeLanguage == null
                  ? null
                  : (language) => onCodeLanguage!(seg, language),
              noteId: noteId,
              fontSize: sheet.code?.fontSize ?? Fs.small,
            ),
  };
}

typedef _PreparedProse = ({
  List<_PreparedCallout> callouts,
  TextSegment? trailing,
});
typedef _PreparedInline = ({List<int> taskLines, bool hasWikiLinks});

final _proseCache = Expando<_PreparedProse>();
final _inlineCache = Expando<_PreparedInline>();

class _PreparedCallout {
  const _PreparedCallout(this.line, this.header, this.before, this.body);

  final int line;
  final CalloutHeader header;
  final TextSegment? before;
  final List<BodySegment> body;
}

_PreparedProse _prepareProse(TextSegment segment) {
  if (!segment.text.contains('>')) return (callouts: const [], trailing: null);
  final lines = segment.text.split('\n');
  final callouts = <_PreparedCallout>[];
  var start = 0;
  TextSegment? proseUntil(int end) {
    final text = lines.sublist(start, end).join('\n');
    return text.trim().isEmpty
        ? null
        : TextSegment(
            text,
            segment.startLine + start,
            segment.startLine + end - 1,
          );
  }

  for (var i = 0; i < lines.length; i++) {
    final prefix = calloutQuotePrefix.firstMatch(lines[i]);
    if (prefix == null) continue;
    final header = CalloutHeader.parse(lines[i].substring(prefix.end));
    if (header == null) continue;
    final before = proseUntil(i);
    final headingLine = segment.startLine + i;
    final body = <String>[];
    while (i + 1 < lines.length) {
      final next = calloutQuotePrefix.firstMatch(lines[i + 1]);
      if (next == null) break;
      body.add(lines[++i].substring(next.end));
    }
    final inner = prepareMarkdown(body.join('\n')).body;
    final offset = headingLine + 1;
    callouts.add(
      _PreparedCallout(headingLine, header, before, [
        if (inner.trim().isNotEmpty)
          for (final part in splitSegments(inner))
            switch (part) {
              TextSegment() => TextSegment(
                part.text,
                offset + part.startLine,
                offset + part.endLine,
              ),
              CodeSegment() => CodeSegment(
                part.info,
                part.code,
                offset + part.startLine,
                offset + part.endLine,
              ),
            },
      ]),
    );
    start = i + 1;
  }
  return (
    callouts: callouts,
    trailing: callouts.isEmpty ? null : proseUntil(lines.length),
  );
}

_PreparedInline _prepareInline(TextSegment segment) {
  final text = segment.text;
  // A task marker must contain an opening bracket.
  final lines = text.contains('[') ? text.split('\n') : const <String>[];
  return (
    taskLines: [
      for (var i = 0; i < lines.length; i++)
        if (_taskItemLine.hasMatch(lines[i])) segment.startLine + i,
    ],
    hasWikiLinks: text.contains('[['),
  );
}

class _PreviewTaskCheckbox extends StatelessWidget {
  const _PreviewTaskCheckbox({required this.checked, required this.onChanged});

  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final box = AppCheckbox(
      value: checked,
      onChanged: (value) => onChanged?.call(value ?? false),
    );
    // Read only text keeps the full colour: the box is content there.
    return onChanged == null
        ? IgnorePointer(child: ExcludeFocus(child: box))
        : box;
  }
}

/// Style checked items in the parsed list without replacing Markdown's inline
/// rendering. The Markdown widget visits nested bullets before their parents.
class _TaskListBuilder extends MarkdownElementBuilder {
  _TaskListBuilder(this.sourceLines);

  final List<int> sourceLines;
  final _visited = <md.Element>{};
  final _bulletLines = Queue<int?>();
  int _nextTask = 0;

  int? nextLine() => _bulletLines.isEmpty ? null : _bulletLines.removeFirst();

  bool _isCheckbox(md.Node? node) =>
      node is md.Element && node.attributes['type'] == 'checkbox';

  @override
  void visitElementBefore(md.Element element) => _visit(element);

  void _visit(md.Element element) {
    if (!_visited.add(element)) return;
    final nodes = element.children;
    if (nodes == null) return;
    md.Element? checkbox;
    if (element.tag == 'li') {
      final first = nodes.firstOrNull;
      if (_isCheckbox(first)) {
        checkbox = first as md.Element;
      } else if (first is md.Element && first.tag == 'p') {
        final inline = first.children!.firstOrNull;
        if (_isCheckbox(inline)) {
          checkbox = first.children!.removeAt(0) as md.Element;
          nodes.insert(0, checkbox);
        }
      }
    }

    final line = checkbox != null && _nextTask < sourceLines.length
        ? sourceLines[_nextTask++]
        : null;
    for (final node in nodes.whereType<md.Element>()) {
      _visit(node);
    }
    if (checkbox == null) return;
    _bulletLines.add(line);
    if (line != null) nodes.forEach(_markLine(line));
    if (!checkbox.attributes.containsKey('checked')) return;

    // Tight lists have bare inline nodes, while loose lists have paragraphs.
    var end = 1;
    while (end < nodes.length) {
      final node = nodes[end];
      if (node is md.Element && _blockTags.contains(node.tag)) break;
      end++;
    }
    for (var i = 1; i < end; i++) {
      nodes[i] = _strikeText(nodes[i]);
    }
    for (final paragraph in nodes.whereType<md.Element>().where(
      (e) => e.tag == 'p',
    )) {
      final content = paragraph.children!;
      for (var i = 0; i < content.length; i++) {
        content[i] = _strikeText(content[i]);
      }
    }
  }

  /// Tells the chips of a task which source line they belong to.
  void Function(md.Node) _markLine(int line) {
    void mark(md.Node node) {
      if (node is! md.Element || node.tag == 'ul' || node.tag == 'ol') return;
      if (node.tag == 'markbit-task') {
        node.attributes['line'] = '$line';
      } else {
        node.children?.forEach(mark);
      }
    }

    return mark;
  }

  // Style text within inline elements so emphasis, code and links keep their
  // formatting and actions while taking on the completion strike.
  md.Node _strikeText(md.Node node) {
    if (node is md.Text) return md.Element('del', [node]);
    if (node case md.Element(tag: 'markbit-task')) {
      return node..attributes['done'] = 'true';
    }
    if (node case md.Element(children: final children?)) {
      for (var i = 0; i < children.length; i++) {
        children[i] = _strikeText(children[i]);
      }
    }
    return node;
  }

  static const _blockTags = {
    'ul',
    'ol',
    'p',
    'blockquote',
    'pre',
    'hr',
    'table',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'markbit-color',
    'markbit-gallery',
  };
}

/// The hidden task comment, shown as date and priority chips.
class _TaskMetaSyntax extends md.InlineSyntax {
  _TaskMetaSyntax() : super(r'[ \t]*<!-- task:[\w-]+(?: [a-z]+:[^ ]+)* -->');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    parser.addNode(
      md.Element('markbit-task', [md.Text('')])
        ..attributes['comment'] = match[0]!,
    );
    return true;
  }
}

class _TaskMetaBuilder extends MarkdownElementBuilder {
  _TaskMetaBuilder(this.onChanged);

  final void Function(TaskMeta meta, int? line)? onChanged;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final meta = TaskMeta.parse(element.attributes['comment'] ?? '');
    if (meta == null || meta.isEmpty) return const SizedBox.shrink();
    final line = int.tryParse(element.attributes['line'] ?? '');
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SelectionContainer.disabled(
              child: Padding(
                padding: const EdgeInsets.only(left: Sp.sm),
                child: TaskMetaChips(
                  meta: meta,
                  done: element.attributes['done'] == 'true',
                  onChanged: onChanged == null
                      ? null
                      : (meta) => onChanged!(meta, line),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ColoredTextBuilder extends MarkdownElementBuilder {
  @override
  Widget visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    TextStyle applyStyles(TextStyle style, md.Element e) {
      final hex = e.attributes['color'];
      final size = double.tryParse(e.attributes['font-size'] ?? '');
      if (e.tag == 'markbit-mark') {
        final dark = Theme.of(context).brightness == Brightness.dark;
        style = style.copyWith(
          backgroundColor: dark
              ? const Color(0x66A16207)
              : const Color(0x80FDE68A),
        );
      }
      return style.copyWith(
        color: hex == null ? null : Color(int.parse('FF$hex', radix: 16)),
        fontSize: size == null ? null : size * 4 / 3,
        fontFamily: e.attributes['font-family'],
      );
    }

    final base = applyStyles(
      parentStyle ?? Theme.of(context).textTheme.bodyMedium!,
      element,
    );
    final spans = <TextSpan>[];
    void inline(md.Node node, TextStyle style) {
      if (node is md.Text) {
        spans.add(TextSpan(text: node.text, style: style));
        return;
      }
      final e = node as md.Element;
      final next = applyStyles(style, e).copyWith(
        fontWeight: e.tag == 'strong' ? FontWeight.bold : style.fontWeight,
        fontStyle: e.tag == 'em' ? FontStyle.italic : style.fontStyle,
        decoration: e.tag == 'del'
            ? TextDecoration.lineThrough
            : style.decoration,
      );
      for (final child in e.children ?? <md.Node>[]) {
        inline(child, next);
      }
    }

    for (final child in element.children ?? <md.Node>[]) {
      inline(child, base);
    }
    return Text.rich(TextSpan(children: spans));
  }
}

/// A checklist item line, also inside block quotes.
final _taskItemLine = RegExp(
  r'^\s*(?:>\s*)*(?:[-*+]|\d+[.)])\s+\[[ xX]\](?:[ \t]|$)',
);
