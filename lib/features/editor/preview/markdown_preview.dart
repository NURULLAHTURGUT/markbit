import '../../../data/models/note.dart';
import '../../../core/widgets/safe_markdown_image.dart';
import '../../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'preview_contents.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../domain/markdown_utils.dart';
import '../../../domain/markdown_extras.dart';
import '../../../domain/note_tasks.dart' show TaskMeta;
import '../note_column.dart';
import 'markdown_extras_view.dart';

import 'dart:typed_data';
import 'markdown_render.dart';
import '../../../core/widgets/kit/text_menu.dart';

/// Rendered markdown. Prose is delegated to `flutter_markdown_plus`; fenced
/// code blocks are rendered by [CodeBlockView] so they can be run.
class MarkdownPreview extends StatefulWidget {
  const MarkdownPreview({
    super.key,
    required this.body,
    required this.resolveNoteId,
    required this.onOpenNote,
    required this.onCreateNote,
    required this.onRun,
    this.scrollController,
    this.noteId,
    this.onEditVisual,
    this.onToggleTask,
    this.onTaskMeta,
    this.onActiveHeading,
    this.onCodeLanguage,
    this.showContents = true,
    this.column,
    this.images = const {},
    this.attachments = const {},
    this.onEditImage,
  });

  final String? noteId;
  final String body;
  final Map<String, NoteAttachment> attachments;
  final Map<String, String> images;
  final MarkdownImageAction? onEditImage;
  final String? Function(String title) resolveNoteId;
  final void Function(String id) onOpenNote;
  final void Function(String title) onCreateNote;
  final void Function(String? language, String code) onRun;
  final AutoScrollController? scrollController;
  final ValueChanged<CodeSegment>? onEditVisual;
  final void Function(int line, bool value)? onToggleTask;
  final void Function(TaskMeta meta, int? line)? onTaskMeta;
  final ValueChanged<int?>? onActiveHeading;
  final void Function(CodeSegment, String)? onCodeLanguage;
  final bool showContents;

  /// Where the text sits in a pane of a given width; centered when null.
  final NoteColumn Function(double width)? column;

  @override
  MarkdownPreviewState createState() => MarkdownPreviewState();
}

class MarkdownPreviewState extends State<MarkdownPreview> {
  static const _contentWidth = 760.0;

  final _imageBytes = <String, Uint8List>{};
  String? _segmentsFor;
  List<BodySegment> _segments = const [];
  PreparedMarkdown _prepared = const PreparedMarkdown('', []);
  List<Heading> _headings = const [];
  final _viewportKey = GlobalKey();
  final _activeHeading = ValueNotifier<int>(0);
  AutoScrollController? _ownedScroll;
  bool _scrollUpdateScheduled = false;
  AutoScrollController get _scroll =>
      widget.scrollController ?? (_ownedScroll ??= AutoScrollController());

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scheduleActiveHeading);
    _scheduleActiveHeading();
  }

  @override
  void didUpdateWidget(covariant MarkdownPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      (oldWidget.scrollController ?? _ownedScroll)?.removeListener(
        _scheduleActiveHeading,
      );
      _scroll.addListener(_scheduleActiveHeading);
    }
    if (oldWidget.body != widget.body) _scheduleActiveHeading();
  }

  @override
  void dispose() {
    _scroll.removeListener(_scheduleActiveHeading);
    _ownedScroll?.dispose();
    _activeHeading.dispose();
    super.dispose();
  }

  void _scheduleActiveHeading() {
    if (_scrollUpdateScheduled) return;
    _scrollUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollUpdateScheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      if (_headings.isEmpty) {
        widget.onActiveHeading?.call(null);
        return;
      }
      final viewport = _viewportKey.currentContext?.findRenderObject();
      if (viewport is! RenderBox || !viewport.hasSize) return;
      final top = viewport
          .localToGlobal(Offset(0, viewport.size.height / 3))
          .dy;
      var low = 0, high = segments.length;
      while (low < high) {
        final middle = (low + high) ~/ 2;
        final box = _scroll.tagMap[middle]?.context.findRenderObject();
        if (box is! RenderBox || !box.hasSize) return;
        if (box.localToGlobal(Offset.zero).dy > top) {
          high = middle;
        } else {
          low = middle + 1;
        }
      }
      final line = low == 0 ? -1 : segments[low - 1].startLine;
      var active = 0;
      for (var i = 0; i < _headings.length; i++) {
        if (_headings[i].line <= line) {
          active = i;
        } else {
          break;
        }
      }
      _activeHeading.value = active;
      widget.onActiveHeading?.call(
        line < _headings.first.line ? null : _headings[active].line,
      );
    });
  }

  Future<void> jumpToHeadingLine(int line) async {
    final index = _headings.indexWhere((heading) => heading.line == line);
    if (index >= 0) await _jumpToHeading(index);
  }

  /// Scrolls to the preview segment closest to source [line].
  Future<void> jumpToLine(int line) async {
    if (!_scroll.hasClients || _scroll.isAutoScrolling) return;
    final list = segments;
    if (list.isEmpty) return;
    var target = 0;
    for (var i = 0; i < list.length; i++) {
      if (list[i].startLine <= line) {
        target = i;
      } else {
        break;
      }
    }
    await _scroll.scrollToIndex(
      target,
      preferPosition: AutoScrollPosition.middle,
      duration: const Duration(milliseconds: 1),
    );
    if (mounted) {
      _scheduleActiveHeading();
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  Future<void> _jumpToHeading(int index) async {
    if (!_scroll.hasClients || _scroll.isAutoScrolling) return;
    final heading = _headings[index];
    final target = segments.indexWhere((s) => s.startLine == heading.line);
    if (target < 0) return;
    // Jump, don't glide: far rows are measured step by step, so an animated
    // scroll to the end of a long note crawls for seconds.
    await _scroll.scrollToIndex(
      target,
      preferPosition: AutoScrollPosition.begin,
      duration: const Duration(milliseconds: 1),
    );
    if (mounted) {
      _activeHeading.value = index;
      if (widget.showContents) {
        widget.onActiveHeading?.call(heading.line);
      } else {
        _scheduleActiveHeading();
        WidgetsBinding.instance.ensureVisualUpdate();
      }
    }
  }

  Future<void> _jumpTo(int index) async {
    if (!_scroll.hasClients || _scroll.isAutoScrolling) return;
    await _scroll.scrollToIndex(
      index,
      preferPosition: AutoScrollPosition.begin,
      duration: MediaQuery.disableAnimationsOf(context)
          ? const Duration(milliseconds: 1)
          : const Duration(milliseconds: 280),
    );
  }

  List<BodySegment> get segments {
    if (_segmentsFor != widget.body) {
      final previous = {
        for (final segment in _segments.whereType<TextSegment>())
          segment.startLine: segment,
      };
      _segments = [];
      void addText(String text, int start, int end) {
        final old = previous[start];
        _segments.add(
          old != null && old.endLine == end && old.text == text
              ? old
              : TextSegment(text, start, end),
        );
      }

      _headings = extractHeadings(widget.body);
      // Same line numbers as the source: math blocks become fences and
      // footnote definitions blank lines.
      _prepared = prepareMarkdown(widget.body);
      var headingIndex = 0;
      for (final segment in splitSegments(_prepared.body)) {
        if (segment is! TextSegment) {
          _segments.add(segment);
          continue;
        }
        final lines = segment.text.split('\n');
        final starts = [0];
        while (headingIndex < _headings.length) {
          final line = _headings[headingIndex].line;
          if (line > segment.endLine) break;
          if (line > segment.startLine) starts.add(line - segment.startLine);
          headingIndex++;
        }
        starts.add(lines.length);
        for (var j = 0; j < starts.length - 1; j++) {
          final text = lines.sublist(starts[j], starts[j + 1]).join('\n');
          var start = 0;
          var line = segment.startLine + starts[j];
          // Split large sections at paragraph boundaries for smaller render blocks.
          for (final boundary in RegExp(r'\n\s*\n(?=\S)').allMatches(text)) {
            if (boundary.end - start < 6000) continue;
            final chunk = text.substring(start, boundary.end);
            final count = '\n'.allMatches(chunk).length;
            if (chunk.trim().isNotEmpty) {
              addText(chunk, line, line + count);
            }
            start = boundary.end;
            line += count;
          }
          if (start < text.length && text.substring(start).trim().isNotEmpty) {
            addText(
              text.substring(start),
              line,
              segment.startLine + starts[j + 1] - 1,
            );
          }
        }
      }
      _segmentsFor = widget.body;
    }
    return _segments;
  }

  @override
  Widget build(BuildContext context) {
    final sheet = markdownStyleSheet(context);
    final visible = segments;
    final footnotes = _prepared.footnotes;
    final renderer = MarkdownRenderer(
      noteId: widget.noteId,
      images: widget.images,
      imageColumnWidth: _contentWidth,
      attachments: widget.attachments,
      resolveNoteId: widget.resolveNoteId,
      onOpenNote: widget.onOpenNote,
      onCreateNote: widget.onCreateNote,
      onRun: widget.onRun,
      onEditVisual: widget.onEditVisual,
      onEditImage: widget.onEditImage,
      onToggleTask: widget.onToggleTask,
      onTaskMeta: widget.onTaskMeta,
      onCodeLanguage: widget.onCodeLanguage,
      footnoteNumbers: _prepared.numbers,
      onFootnote: () => _jumpTo(visible.length),
      imageBytes: _imageBytes,
    );

    if (visible.isEmpty) {
      return Center(
        child: Text(
          context.tr('Nothing to preview yet'),
          style: TextStyle(color: context.palette.textFaint),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        _scheduleActiveHeading();
        final gutter = (constraints.maxWidth - _contentWidth) / 2;
        final column =
            widget.column?.call(constraints.maxWidth) ??
            const NoteColumn(Sp.xl, Sp.xl);
        final showContents =
            widget.showContents && _headings.isNotEmpty && gutter >= 90;
        return Stack(
          key: _viewportKey,
          children: [
            Positioned.fill(
              child: SelectionArea(
                contextMenuBuilder: selectionMenu,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: Scrollbar(
                    controller: _scroll,

                    notificationPredicate: (n) => n.depth == 0,
                    child: SingleChildScrollView(
                      key: const ValueKey('note-preview-scroll'),
                      controller: _scroll,
                      primary: false,
                      physics: const ClampingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        column.left,
                        Sp.lg,
                        column.right,
                        96,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var index = 0; index < visible.length; index++)
                            AutoScrollTag(
                              key: ValueKey(
                                '${visible[index].startLine}:$index',
                              ),
                              controller: _scroll,
                              index: index,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: _contentWidth,
                                  ),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: RepaintBoundary(
                                      child: renderer.buildSegment(
                                        context,
                                        visible[index],
                                        sheet,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (footnotes.isNotEmpty)
                            AutoScrollTag(
                              key: const ValueKey('footnotes'),
                              controller: _scroll,
                              index: visible.length,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: _contentWidth,
                                  ),
                                  child: FootnotesSection(
                                    footnotes: footnotes,
                                    buildText: (text) => MarkdownBody(
                                      data: linkifyWikiLinks(
                                        text,
                                        widget.resolveNoteId,
                                      ),
                                      styleSheet: sheet,
                                      softLineBreak: true,
                                      extensionSet:
                                          md.ExtensionSet.gitHubFlavored,
                                      // Web images as in the note; never a
                                      // file or network-share path.
                                      imageBuilder: (uri, title, alt) =>
                                          safeMarkdownImage(
                                            uri,
                                            title,
                                            alt,
                                            allowRemote: true,
                                          ),
                                      inlineSyntaxes: renderer.inlineSyntaxes(),
                                      builders: renderer.inlineBuilders(),
                                      onTapLink: (text, href, title) =>
                                          renderer.onTapLink(
                                            context,
                                            text,
                                            href,
                                            title,
                                          ),
                                    ),
                                    onBack: (f) {
                                      final at = visible.indexWhere(
                                        (s) =>
                                            s.startLine <= f.refLine &&
                                            s.endLine >= f.refLine,
                                      );
                                      if (at >= 0) _jumpTo(at);
                                    },
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showContents)
              Positioned(
                left: 16,
                top: 24,
                bottom: 24,
                width: (gutter - 32).clamp(58, 280),
                child: ValueListenableBuilder<int>(
                  valueListenable: _activeHeading,
                  builder: (context, active, _) => PreviewContents(
                    headings: _headings,
                    active: active,
                    onJump: _jumpToHeading,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
