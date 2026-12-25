import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/persistence_coordinator.dart';
import '../../application/providers.dart';
import '../../application/heading_bookmarks.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/widgets/resize_handle.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../ai/ai_panel.dart';
import '../dialogs/dialogs.dart' show showToast, promptText;
import '../graph/graph_view.dart';
import '../dialogs/searchable_picker.dart';
import '../dialogs/note_preview.dart';
import '../editor/share_dialog.dart';
import 'canvas_ai.dart';
import 'canvas_controller.dart';
import 'canvas_editor.dart';
import 'canvas_model.dart';

part 'canvas_links.dart';

/// Whether an open canvas shows nothing but its board. It ends by itself
/// when the canvas closes, together with everything that listens to it.
final canvasFocusProvider = NotifierProvider.autoDispose
    .family<CanvasFocusNotifier, bool, String>(CanvasFocusNotifier.new);

class CanvasFocusNotifier extends Notifier<bool> {
  CanvasFocusNotifier(this.noteId);
  final String noteId;

  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final _canvasSession = Provider.autoDispose.family<CanvasController, String>((
  ref,
  id,
) {
  var saved = ref.read(noteProvider(id))?.body ?? '';
  final controller = CanvasController(
    CanvasDocument.tryDecode(saved) ?? CanvasDocument(),
  );
  final coordinator = ref.read(persistenceProvider);
  final library = ref.read(libraryProvider.notifier);
  final open = ref.read(openNoteProvider);
  final keepAlive = open.tabs.contains(id) || open.secondaryId == id
      ? ref.keepAlive()
      : null;
  Timer? timer;
  void flush() {
    if (timer == null) return;
    timer?.cancel();
    timer = null;
    final body = controller.documentForStorage.encode();
    if (!ref.mounted) return;
    if (saved != body) {
      saved = body;
      library.updateContent(id, body: body);
    }
    ref.read(unsavedNotesProvider.notifier).mark(id, false);
  }

  controller.onEdit = () {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 260), flush);
    ref.read(unsavedNotesProvider.notifier).mark(id, true);
  };
  coordinator.registerEditor(controller, () {
    controller.flushInline?.call();
    flush();
  });
  ref.listen(openNoteProvider, (before, next) {
    if (!next.tabs.contains(id) && next.secondaryId != id) {
      // Closing a tab can occur during another provider update.
      scheduleMicrotask(() {
        flush();
        keepAlive?.close();
      });
    }
  });
  ref.listen(noteProvider(id).select((n) => n?.body), (_, body) {
    if (body == null || body == saved) return;
    final decoded = CanvasDocument.tryDecode(body);
    saved = body;
    if (timer == null && decoded != null) {
      controller.replaceFromStorage(decoded);
    }
  });
  ref.listen(noteReloadProvider.select((values) => values[id]), (_, _) {
    timer?.cancel();
    timer = null;
    saved = ref.read(noteProvider(id))?.body ?? '';
    final decoded = CanvasDocument.tryDecode(saved);
    if (decoded != null) controller.replaceFromStorage(decoded);
    ref.read(unsavedNotesProvider.notifier).mark(id, false);
  });
  ref.onDispose(() {
    timer?.cancel();
    coordinator.unregisterEditor(controller);
    controller.dispose();
  });
  return controller;
});

class CanvasNote extends ConsumerStatefulWidget {
  const CanvasNote({
    super.key,
    required this.noteId,
    this.mobile = false,
    this.atWindowEdge = false,
  });
  final String noteId;
  final bool mobile, atWindowEdge;

  @override
  ConsumerState<CanvasNote> createState() => _CanvasNoteState();
}

class _CanvasNoteState extends ConsumerState<CanvasNote> {
  /// The assistant's width while its edge is being dragged; layout only.
  final _dragWidth = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _dragWidth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final noteId = widget.noteId;
    final note = ref.watch(noteProvider(noteId));
    if (note == null) return const SizedBox.shrink();
    if (note.decodedCanvas == null) {
      return Center(
        child: Text(context.tr('This canvas version cannot be opened.')),
      );
    }
    final controller = ref.watch(_canvasSession(note.id));
    ref.listen(canvasFocusProvider(note.id), (_, _) {});
    final notes = ref.watch(libraryProvider.select((library) => library.notes));
    CanvasNoteCardContent? resolveCard(String id) {
      final target = notes[id];
      if (target == null || target.trashed || id == noteId) return null;
      return (
        title: target.displayTitle,
        snippet: target.isLocked
            ? context.tr('Locked')
            : target.kind == NoteKind.canvas
            ? context.tr('Canvas · {n} items', {
                'n': target.canvas?.nodes.length ?? 0,
              })
            : NoteDigest.of(target).snippet,
      );
    }

    CanvasNoteCardContent? resolveSection(String id, String key) {
      final target = notes[id];
      final full = resolveCard(id);
      if (target == null || full == null || target.isLocked) return full;
      final section = noteHeadings(target)[key];
      if (section == null) {
        return (title: full.title, snippet: context.tr('Heading not found'));
      }
      return (
        title: section.heading.text,
        snippet: makeSnippet(sectionBody(section)),
      );
    }

    Future<String?> pickHeading(CanvasNode node) async {
      final target = ref.read(libraryProvider).notes[node.noteId];
      if (target == null || target.trashed || target.isLocked) {
        showToast(
          context,
          context.tr(target?.isLocked == true ? 'Locked' : 'Note not found'),
        );
        return null;
      }
      final sections = noteHeadings(target);
      if (sections.isEmpty && node.heading.isEmpty) {
        showToast(context, context.tr('Heading not found'));
        return null;
      }
      return showSearchablePicker(
        context,
        title: context.tr('Show section'),
        selected: node.heading,
        options: [
          PickerOption('', target.displayTitle, icon: LucideIcons.fileText),
          for (final h in sections.values)
            PickerOption(
              h.key,
              '${h.heading.text} · ${h.heading.line + 1}',
              icon: LucideIcons.heading,
            ),
        ],
      );
    }

    void openNote(String id, [String? key, bool beside = false]) {
      ref.read(persistenceProvider).flushEditors();
      final target = ref.read(noteProvider(id));
      if (target == null || target.trashed || id == noteId) {
        showToast(context, context.tr('Note not found'));
        return;
      }
      final heading = key == null ? null : noteHeadings(target)[key];
      if (heading != null) {
        final end = target.body.indexOf('\n', heading.start);
        ref
            .read(libraryProvider.notifier)
            .queueReveal(id, heading.start, end < 0 ? target.body.length : end);
      }
      final tabs = ref.read(openNoteProvider.notifier);
      if (beside) {
        tabs.openSideBySide(id);
      } else {
        tabs.open(id);
      }
    }

    Future<({String id, String title})?> pickNote() async {
      final options = [
        for (final target in ref.read(libraryProvider).notes.values)
          if (target.id != noteId && !target.trashed)
            PickerOption(target.id, target.displayTitle),
      ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
      final id = await showSearchablePicker(
        context,
        title: context.tr('Insert note'),
        options: options,
      );
      if (!mounted || id == null) return null;
      final target = ref.read(noteProvider(id));
      return target == null || target.trashed
          ? null
          : (id: id, title: target.displayTitle);
    }

    final ai = ref.watch(noteUiProvider(note.id).select((state) => state.ai));
    final savedWidth = ref.watch(
      noteUiProvider(note.id).select((state) => state.aiWidth),
    );
    void toggleAi(bool value) =>
        ref.read(noteUiProvider(note.id).notifier).ai(value);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 740;
        final maxAi = (constraints.maxWidth - 360).clamp(320.0, 720.0);
        final aiWidth = savedWidth.clamp(320.0, maxAi);
        final editor = CanvasEditor(
          controller: controller,
          title: note.displayTitle,
          readOnly: note.trashed,
          onPickNote: pickNote,
          onGraph: () {
            ref.read(persistenceProvider).flushEditors();
            showGraphView(context, focusId: note.id);
          },
          onCreateNote: note.isLocked || note.trashed
              ? null
              : (title, body) => ref
                    .read(libraryProvider.notifier)
                    .createNote(
                      notebookId: note.notebookId,
                      title: title,
                      body: body,
                    )
                    .id,
          onOpenNote: openNote,
          onPreview: (node) => showNotePreview(
            context,
            node.noteId,
            heading: node.heading,
            onOpen: () => openNote(node.noteId, node.heading),
            onOpenBeside: () => openNote(node.noteId, node.heading, true),
          ),
          onFocusMode: (on) =>
              ref.read(canvasFocusProvider(note.id).notifier).set(on),
          onOpenHeading: openNote,
          onPickHeading: pickHeading,
          sectionContent: resolveSection,
          noteCardContent: resolveCard,
          // The assistant covers the window buttons' corner when it is open.
          atWindowEdge: widget.atWindowEdge && !(ai && wide),
          onRename: note.trashed
              ? null
              : (title) => ref
                    .read(libraryProvider.notifier)
                    .updateContent(note.id, title: title),
          onBack: widget.mobile ? () => Navigator.of(context).maybePop() : null,
          onAi: () => toggleAi(!ai),
          onShare: () => showShareDialog(
            context,
            note.copyWith(body: controller.document.encode(), lock: null),
          ),
        );
        if (!ai) return editor;
        bool draw(String answer) {
          final diagram = CanvasAiDiagram.fromMarkdown(answer);
          if (diagram == null) return false;
          controller.place(diagram.build());
          return true;
        }

        Widget panel(double width) => AiPanel(
          key: ValueKey('canvas-ai-${note.id}'),
          noteId: note.id,
          noteTitle: note.displayTitle,
          width: width,
          reserveCaption: widget.atWindowEdge,
          noteContext: () {
            final outline = controller.document
                .resolveNoteCards(
                  resolveCard,
                  context.tr('Note not found'),
                  resolveSection: resolveSection,
                )
                .outline(context.tr);
            return '${note.displayTitle}\n${outline.length > 12000 ? outline.substring(0, 12000) : outline}';
          },
          contextInstructions: note.trashed ? null : aiCanvasInstructions,
          onCanvasDiagram: note.trashed ? null : (answer) => draw(answer),
          onInsert: (text) {
            if (note.trashed || text.trim().isEmpty || draw(text)) return;
            // Prose becomes a readable text block, not raw Markdown.
            final plain = canvasPlainText(text);
            if (plain.isEmpty) return;
            controller.place(
              CanvasDocument(
                nodes: [
                  canvasNewNode(
                    CanvasKind.text,
                    Offset.zero,
                    title: plain,
                  ).copyWith(
                    style: const CanvasStyle(
                      fill: CanvasTone.none,
                      stroke: CanvasTone.none,
                      align: TextAlign.left,
                      textSize: 14,
                    ),
                  ),
                ],
              ),
            );
          },
          onClose: () => toggleAi(false),
        );
        if (!wide) return panel(constraints.maxWidth);
        final editorPane = RepaintBoundary(child: editor);
        final side = RepaintBoundary(child: panel(aiWidth));
        return ValueListenableBuilder<double?>(
          valueListenable: _dragWidth,
          builder: (context, drag, _) {
            final w = (drag ?? aiWidth).clamp(320.0, maxAi);
            return Stack(
              children: [
                Row(
                  children: [
                    Expanded(child: editorPane),
                    SizedBox(width: w, child: side),
                  ],
                ),
                Positioned(
                  right: w - 3.5,
                  top: 0,
                  bottom: 0,
                  child: ResizeHandle(
                    key: const ValueKey('canvas-ai-resize'),
                    showDivider: false,
                    onDrag: (dx) =>
                        _dragWidth.value = ((_dragWidth.value ?? aiWidth) - dx)
                            .clamp(320.0, maxAi),
                    onEnd: () {
                      final width = _dragWidth.value;
                      final ui = ref.read(noteUiProvider(note.id).notifier);
                      if (width != null) ui.aiWidth(width);
                      _dragWidth.value = null;
                      ui.persistWidth();
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
