import '../../core/theme/markbit_icons.dart';
import '../../core/widgets/segmented_control.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/window_frame.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:desktop_drop/desktop_drop.dart';
import '../../data/note_attachment_service.dart';
import 'attachment_panel.dart';
import '../../data/note_images.dart';
import '../../core/util/ids.dart';
import 'image_size_dialog.dart';
import 'note_tabs.dart';
import 'dart:async';
import 'package:scroll_to_index/scroll_to_index.dart';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/actions.dart';
import '../../application/ai_notifier.dart';
import '../../application/library_notifier.dart';
import '../../application/providers.dart';
import '../../application/persistence_coordinator.dart';
import '../../application/runner_notifier.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/platform_info.dart';
import '../../core/util/time_ago.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/resize_handle.dart';
import '../../data/note_image_service.dart';
import '../../data/pdf_export_service.dart';
import '../../data/models/app_settings.dart';
import '../../data/models/note.dart';
import '../../domain/languages.dart';
import '../../domain/markdown_utils.dart';
import '../../domain/visual_block.dart';
import '../ai/ai_panel.dart';
import '../canvas/canvas_note.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/note_picker.dart';
import '../runner/run_panel.dart';
import 'code_text_editor.dart';
import 'format_toolbar.dart';
import 'markdown_commands.dart';
import 'note_meta_bar.dart';
import 'note_cover_header.dart';
import 'visual_block_dialog.dart';
import 'editor_popover.dart';
import 'headings_minimap.dart';
import 'note_info.dart';
import 'preview/markdown_preview.dart';
import 'preview/markdown_render.dart';
import 'blocks/block_editor.dart';
import 'syntax_controller.dart';
import 'find_replace_bar.dart';
import 'note_history_dialog.dart';
import 'note_lock.dart';
import 'share_dialog.dart';
import '../backdrop/ascii_backdrop.dart';
import '../shell/layout_picker.dart';
import '../shell/note_window.dart';
import '../../domain/note_tasks.dart';
import '../dialogs/task_dashboard.dart' show dueLabel;
import '../../application/shortcuts.dart';
import '../graph/graph_view.dart';
import '../../application/note_vault.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/spinner.dart';

/// The right-hand pane: shows the open note or an empty state.
class EditorPane extends ConsumerWidget {
  const EditorPane({super.key, this.mobile = false});

  /// Mobile layout shows a back button instead of the focus-mode toggle.
  final bool mobile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(openNoteIdProvider);
    final exists =
        id != null && ref.watch(noteProvider(id).select((n) => n != null));
    if (!exists) return const _EmptyEditor();
    final secondary = ref.watch(openNoteProvider.select((s) => s.secondaryId));
    final vault = ref.watch(noteVaultProvider);
    // A locked note shows its unlock screen until the password is entered;
    // keys include the lock state so the editor starts fresh after unlocking.
    // The tab strip, when shown, is the top row and keeps the window
    // controls clear itself.
    final tabsShown =
        ref.watch(noteWindowProvider) == null &&
        ref
                .watch(openNoteProvider.select((s) => s.tabs))
                .where((t) => ref.read(noteProvider(t)) != null)
                .length >=
            2;
    Widget editorFor(String noteId, {bool second = false, bool edge = true}) {
      final note = ref.read(noteProvider(noteId));
      if (note != null && note.isLocked && !vault.containsKey(noteId)) {
        return LockedNoteView(
          key: ValueKey('locked:$noteId'),
          noteId: noteId,
          onBack: mobile && !second
              ? () => Navigator.of(context).maybePop()
              : null,
        );
      }
      return FadeIn(
        key: ValueKey(second ? 'fade-second:$noteId' : 'fade:$noteId'),
        from: .25,
        child: note != null && note.kind == NoteKind.canvas
            ? CanvasNote(
                key: ValueKey('canvas:$noteId'),
                noteId: noteId,
                mobile: mobile && !second,
                atWindowEdge: edge && !tabsShown,
              )
            : NoteEditor(
                key: ValueKey(second ? 'second:$noteId' : noteId),
                noteId: noteId,
                mobile: second ? false : mobile,
                secondary: second,
                atWindowEdge: edge && !tabsShown,
              ),
      );
    }

    ref.watch(noteProvider(id).select((n) => (n?.isLocked, n?.kind)));
    if (secondary != null) {
      ref.watch(noteProvider(secondary).select((n) => (n?.isLocked, n?.kind)));
    }
    return Column(
      children: [
        const NoteTabs(),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final single =
                  secondary == null ||
                  secondary == id ||
                  ref.watch(noteProvider(secondary).select((n) => n == null));
              final banner = !single && c.maxWidth < 900 && c.maxHeight < 700;
              final sideBySide = !single && !banner && c.maxWidth >= 900;
              final main = editorFor(id, edge: !banner && !sideBySide);
              if (single) return main;
              if (banner) {
                return Column(
                  children: [
                    Container(
                      color: context.palette.sidebarBg,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr(
                                'Widen the window to compare both notes.',
                              ),
                              style: TextStyle(
                                color: context.palette.textMuted,
                                fontSize: Fs.small,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => ref
                                .read(openNoteProvider.notifier)
                                .open(secondary),
                            child: Text(context.tr('Open second note')),
                          ),
                          IconButton(
                            tooltip: context.tr('Close split'),
                            onPressed: () =>
                                ref.read(openNoteProvider.notifier).split(null),
                            icon: const Icon(LucideIcons.x, size: 16),
                          ),
                          if (!tabsShown) const CaptionSpace(),
                        ],
                      ),
                    ),
                    Expanded(child: main),
                  ],
                );
              }
              final second = editorFor(
                secondary,
                second: true,
                edge: sideBySide,
              );
              return sideBySide
                  ? Row(
                      children: [
                        Expanded(child: main),
                        VerticalDivider(
                          width: 1,
                          color: context.palette.border,
                        ),
                        Expanded(child: second),
                      ],
                    )
                  : Column(
                      children: [
                        Expanded(child: main),
                        Divider(height: 1, color: context.palette.border),
                        Expanded(child: second),
                      ],
                    );
            },
          ),
        ),
      ],
    );
  }
}

class _EmptyEditor extends ConsumerWidget {
  const _EmptyEditor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final backdrop = backdropShowsBehind(ref, noteOpen: false);
    final newKey = ref.watch(
      shortcutsProvider.select((keys) => keys[AppShortcut.newNote]!.label),
    );
    final notes = ref.watch(libraryProvider.select((lib) => lib.notes));
    final recent = [
      for (final id in ref.watch(recentNotesProvider))
        if (notes[id] case final n? when !n.trashed) n,
    ].take(4).toList();
    void open(String id) => ref.read(openNoteProvider.notifier).open(id);
    final container = ProviderScope.containerOf(context);
    return ColoredBox(
      color: backdrop ? Colors.transparent : p.editorBg,
      child: Center(
        // A soft clearing behind the text so it stays readable over the
        // background animation. Scrolls when the window is short.
        child: SingleChildScrollView(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: backdrop
                  ? RadialGradient(
                      colors: [p.editorBg, p.editorBg.withValues(alpha: 0)],
                      stops: const [.5, 1],
                    )
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 96, vertical: 64),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: Squircle.decoration(Rad.dialog, color: p.fill2),
                    child: Icon(
                      LucideIcons.notebookPen,
                      size: 32,
                      color: p.textMuted,
                    ),
                  ),
                  const SizedBox(height: Sp.lg),
                  Text(
                    context.tr('Select a note'),
                    style: TextStyle(
                      color: p.text,
                      fontSize: Fs.title,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: Sp.xs),
                  Text(
                    context.tr('or create one with {key}', {'key': newKey}),
                    style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                  ),
                  const SizedBox(height: Sp.lg),
                  FilledButton.icon(
                    onPressed: () {
                      final n = ref.read(libraryProvider.notifier).createNote();
                      ref.read(openNoteProvider.notifier).open(n.id);
                    },
                    icon: const Icon(LucideIcons.plus, size: 18),
                    label: Text(context.tr('New note')),
                  ),
                  const SizedBox(height: Sp.sm),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: Sp.xs,
                    children: [
                      TextButton.icon(
                        key: const ValueKey('empty-daily-note'),
                        onPressed: () => open(
                          ref.read(libraryProvider.notifier).dailyNote().id,
                        ),
                        icon: const Icon(LucideIcons.calendarDays, size: 16),
                        label: Text(context.tr('Daily note')),
                      ),
                      TextButton.icon(
                        key: const ValueKey('empty-new-canvas'),
                        onPressed: () => createNoteInContext(
                          container,
                          kind: NoteKind.canvas,
                        ),
                        icon: const Icon(LucideIcons.shapes, size: 16),
                        label: Text(context.tr('New canvas')),
                      ),
                    ],
                  ),
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: Sp.lg),
                    Text(
                      context.tr('Recent'),
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: Fs.caption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: Sp.xs),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final n in recent)
                            TextButton.icon(
                              key: ValueKey('empty-recent-${n.id}'),
                              style: TextButton.styleFrom(
                                alignment: Alignment.centerLeft,
                                foregroundColor: p.text,
                              ),
                              onPressed: () => open(n.id),
                              icon: Icon(
                                n.kind == NoteKind.canvas
                                    ? LucideIcons.shapes
                                    : n.kind == NoteKind.code
                                    ? LucideIcons.code
                                    : LucideIcons.fileText,
                                size: 16,
                                color: p.textMuted,
                              ),
                              label: Text(
                                n.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({
    super.key,
    required this.noteId,
    this.mobile = false,
    this.secondary = false,
    this.atWindowEdge = true,
  });
  final String noteId;
  final bool secondary;
  final bool mobile;

  /// The editor's top row reaches the window's top-right corner, where the
  /// window controls sit.
  final bool atWindowEdge;

  @override
  ConsumerState<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<NoteEditor> {
  late final TextEditingController _title;
  late final FocusNode _titleFocus = FocusNode();
  late final FocusNode _bodyFocus = FocusNode();
  final _live = BlockEditorHandle();
  final _liveScroll = AutoScrollController();

  bool get _inLive =>
      ref.read(noteUiProvider(widget.noteId)).mode == ViewMode.live &&
      ref.read(noteProvider(widget.noteId))?.kind == NoteKind.markdown;

  void _focusBody() {
    if (_inLive) {
      _live.focusBody();
    } else {
      _bodyFocus.requestFocus();
    }
  }

  final ScrollController _editScroll = ScrollController();
  final AutoScrollController _previewScroll = AutoScrollController();
  final EditorMetrics _metrics = EditorMetrics();
  final GlobalKey _mainPaneKey = GlobalKey();
  final GlobalKey _sourceEditorKey = GlobalKey();
  final _previewPaneKey = GlobalKey<MarkdownPreviewState>();
  final _previewHeadingLine = ValueNotifier<int?>(null);
  final _outlineUsesPreview = ValueNotifier(false);
  late final Listenable _headingScrollChanges = Listenable.merge([
    _editScroll,
    _liveScroll,
    _previewHeadingLine,
    _outlineUsesPreview,
  ]);
  bool _aiWidthAdjusted = false;

  /// The assistant width during a resize drag; null otherwise.
  final _aiDragWidth = ValueNotifier<double?>(null);
  late final ValueNotifier<String> _previewText;
  late final LibraryNotifier _library;
  late final PersistenceCoordinator _persistence;

  /// Read once: [_flush] also runs from dispose, when `ref` is unusable.
  late final UnsavedNotesNotifier _unsaved;

  SyntaxController? _body;
  Timer? _saveTimer;
  Timer? _previewTimer;
  String _lastSavedBody = '';
  String _lastSavedTitle = '';
  double _runPanelHeight = 240;
  bool _dirty = false;
  bool _disposing = false;

  /// Drives the status bar's save state without rebuilding the editor.
  final ValueNotifier<bool> _dirtyState = ValueNotifier(false);

  /// True once the editor or preview is scrolled; the cover then shrinks.
  final ValueNotifier<bool> _coverCollapsed = ValueNotifier(false);
  void _syncCoverCollapse() => _coverCollapsed.value =
      _scrolledPast(_editScroll) ||
      _scrolledPast(_previewScroll) ||
      _scrolledPast(_liveScroll);

  @override
  void initState() {
    super.initState();
    final note = NoteImages.compact(ref.read(noteProvider(widget.noteId))!);
    _library = ref.read(libraryProvider.notifier);
    _persistence = ref.read(persistenceProvider);
    _unsaved = ref.read(unsavedNotesProvider.notifier);
    _persistence.registerEditor(this, _flush);
    _title = TextEditingController(text: note.title);
    _lastSavedBody = note.body;
    _lastSavedTitle = note.title;
    _previewText = ValueNotifier(note.body);
    _liveScroll.addListener(_syncCoverCollapse);
    _editScroll.addListener(() {
      _outlineUsesPreview.value = false;
      _syncCoverCollapse();
    });
    _previewScroll.addListener(() {
      _outlineUsesPreview.value = true;
      _syncCoverCollapse();
    });
    _bodyFocus.addListener(() {
      if (_bodyFocus.hasFocus) {
        _outlineUsesPreview.value = false;
        _activate();
      }
    });
    _titleFocus.addListener(() {
      if (_titleFocus.hasFocus) _activate();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(noteProvider(widget.noteId));
      if (current != null && current.body != note.body) {
        _library.setImages(widget.noteId, note.images);
        _library.updateContent(widget.noteId, body: note.body);
      }
    });

    ref.listenManual(
      noteReloadProvider.select((m) => m[widget.noteId]),
      (_, _) => _reloadFromLibrary(),
    );
    ref.listenManual(
      noteUiProvider(widget.noteId).select((state) => state.mode),
      (previous, next) {
        if (previous == ViewMode.live && next != ViewMode.live) {
          _live.flush();
          if (_body case final body?) _previewText.value = body.text;
        }
      },
    );

    ref.listenManual(noteProvider(widget.noteId), (prev, next) {
      if (next == null) return;
      // Apply changes that did not originate from this editor (AI insert,
      // sync, import...).
      if (next.body != _lastSavedBody && next.body != _body?.text) {
        final controller = _body;
        if (controller != null) {
          final old = controller.text, selection = controller.selection;
          var prefix = 0;
          while (prefix < old.length &&
              prefix < next.body.length &&
              old.codeUnitAt(prefix) == next.body.codeUnitAt(prefix)) {
            prefix++;
          }
          var suffix = 0;
          while (suffix < old.length - prefix &&
              suffix < next.body.length - prefix &&
              old.codeUnitAt(old.length - 1 - suffix) ==
                  next.body.codeUnitAt(next.body.length - 1 - suffix)) {
            suffix++;
          }
          int shift(int offset) => offset <= prefix
              ? offset.clamp(0, next.body.length)
              : offset >= old.length - suffix
              ? (offset + next.body.length - old.length).clamp(
                  0,
                  next.body.length,
                )
              : (next.body.length - suffix).clamp(0, next.body.length);
          controller.value = TextEditingValue(
            text: next.body,
            selection: selection.isValid
                ? TextSelection(
                    baseOffset: shift(selection.baseOffset),
                    extentOffset: shift(selection.extentOffset),
                  )
                : TextSelection.collapsed(offset: next.body.length),
          );
        }
        _lastSavedBody = next.body;
        _previewText.value = next.body;
      }
      if (next.title != _lastSavedTitle && next.title != _title.text) {
        _title.text = next.title;
        _lastSavedTitle = next.title;
      }
      _body?.language = next.kind == NoteKind.code ? _languageId(next) : null;
    });

    if (note.title.isEmpty && note.body.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _titleFocus.requestFocus();
      });
    }
    // A template's {{cursor}} decides where typing starts.
    final cursor = _library.pendingCursor.remove(widget.noteId);
    if (cursor != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final body = _body;
        if (!mounted || body == null) return;
        body.selection = TextSelection.collapsed(
          offset: cursor.clamp(0, body.text.length),
        );
        if (_inLive) {
          _live.jumpTo(TextRange.collapsed(cursor.clamp(0, body.text.length)));
        } else {
          _bodyFocus.requestFocus();
        }
      });
    }
  }

  String? _languageId(Note note) => Languages.find(note.language)?.id ?? 'text';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.palette;
    final note = ref.read(noteProvider(widget.noteId))!;
    if (_body == null) {
      _body = SyntaxController(
        text: _lastSavedBody,
        palette: p,
        language: note.kind == NoteKind.code ? _languageId(note) : null,
      )..addListener(() => _outlineUsesPreview.value = false);
    } else {
      _body!.palette = p;
    }
  }

  @override
  void dispose() {
    _aiDragWidth.dispose();
    _disposing = true;
    _persistence.unregisterEditor(this);
    _saveTimer?.cancel();
    _previewTimer?.cancel();
    if (_dirty) _flush();
    _title.dispose();
    _body?.dispose();
    _titleFocus.dispose();
    _bodyFocus.dispose();
    _live.dispose();
    _liveScroll.dispose();
    _editScroll.dispose();
    _previewScroll.dispose();
    _coverCollapsed.dispose();
    _dirtyState.dispose();
    _previewText.dispose();
    _previewHeadingLine.dispose();
    _outlineUsesPreview.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------- saving

  /// Drops unsaved edits and shows the library version of the note.
  void _reloadFromLibrary() {
    final note = ref.read(noteProvider(widget.noteId));
    final body = _body;
    if (note == null || body == null) return;
    _saveTimer?.cancel();
    _dirty = false;
    _dirtyState.value = false;
    _unsaved.mark(widget.noteId, false);
    _lastSavedBody = note.body;
    _lastSavedTitle = note.title;
    body.value = TextEditingValue(
      text: note.body,
      selection: TextSelection.collapsed(
        offset: body.selection.extentOffset.clamp(0, note.body.length),
      ),
    );
    _live.reload();
    _title.text = note.title;
    _previewText.value = note.body;
    if (mounted) setState(() {});
  }

  void _onChanged({bool rebuild = true}) {
    if (ref.read(noteProvider(widget.noteId))?.trashed != false) return;
    if (!_dirty) _unsaved.mark(widget.noteId, true);
    ref.read(noteVaultProvider.notifier).touch(widget.noteId);
    _dirty = true;
    _dirtyState.value = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 450), _flush);
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 220), () {
      if (mounted) _previewText.value = _body!.text;
    });
    if (mounted && rebuild) setState(() {});
  }

  void _flush() {
    _live.flush(notify: false);
    final body = _body;
    if (body == null) return;
    _dirty = false;
    if (!_disposing) _dirtyState.value = false;
    _unsaved.mark(widget.noteId, false);
    _lastSavedBody = body.text;
    _lastSavedTitle = _title.text;
    _library.updateContent(widget.noteId, title: _title.text, body: body.text);
  }

  // ------------------------------------------------------------- running

  void _run(String? language, String code, {String? label}) {
    final note = ref.read(noteProvider(widget.noteId));
    ref
        .read(noteRunnerProvider(widget.noteId).notifier)
        .run(
          languageName: language,
          code: code,
          sourceLabel: label ?? note?.displayTitle ?? '',
        );
  }

  void _runAtCursor() {
    final note = ref.read(noteProvider(widget.noteId));
    final body = _body;
    if (note == null || body == null) return;

    if (note.kind == NoteKind.code) {
      _run(note.language, body.text);
      return;
    }
    final blocks = splitSegments(body.text)
        .whereType<CodeSegment>()
        .where((b) => b.info != VisualBlock.fence)
        .toList();
    if (blocks.isEmpty) {
      showToast(
        context,
        context.tr('No code block in this note. Add one with ```python'),
      );
      return;
    }
    final line = MarkdownCommands.caretLine(body);
    CodeSegment? target;
    for (final b in blocks) {
      if (line >= b.startLine && line <= b.endLine) target = b;
    }
    target ??= blocks.length == 1 ? blocks.first : null;
    if (target == null) {
      showToast(
        context,
        context.tr('Place the cursor inside a code block to run it'),
      );
      return;
    }
    _run(target.info, target.code);
  }

  void _askAiAboutOutput() {
    final state = ref.read(noteRunnerProvider(widget.noteId));
    final output = ref
        .read(noteRunnerProvider(widget.noteId).notifier)
        .outputText;
    final tail = output.length > 4000
        ? output.substring(output.length - 4000)
        : output;
    ref.read(noteUiProvider(widget.noteId).notifier).ai(true);
    ref
        .read(aiProvider(widget.noteId).notifier)
        .send(
          'I ran ${state.languageName} code and got this output. '
          'Explain what happened and fix it if it failed:\n\n```\n$tail\n```',
          noteContext: _contextForAi(),
        );
  }

  String _contextForAi() {
    final note = ref.read(noteProvider(widget.noteId));
    final t = note?.displayTitle ?? '';
    final lang = note?.kind == NoteKind.code
        ? ' (${note?.language ?? 'code'})'
        : '';
    final body = _body?.text ?? '';
    final selection = _body?.selection;
    if (body.length > 11000 &&
        selection != null &&
        selection.isValid &&
        !selection.isCollapsed) {
      final start = (selection.start - 1500).clamp(0, body.length);
      final end = (selection.end + 1500).clamp(start, body.length);
      return '# $t$lang\n[Excerpt around selected passage; the remaining note is omitted.]\n\n${body.substring(start, end)}';
    }
    return '# $t$lang\n\n$body';
  }

  bool _pickingImage = false;
  bool _dropping = false;
  Future<void> _paste() async {
    if (_body == null ||
        ref.read(noteProvider(widget.noteId))?.trashed != false) {
      return;
    }
    _live.flush();
    final original = _body!.text, selection = _body!.selection;
    try {
      final bytes = await Pasteboard.image;
      if (bytes != null) {
        if (ref.read(noteProvider(widget.noteId))?.kind == NoteKind.code) {
          if (mounted) {
            showToast(
              context,
              context.tr('Paste images into a Markdown note.'),
            );
          }
          return;
        }
        final uri = await NoteImageService.embed(bytes);
        if (!mounted ||
            _body!.text != original ||
            _body!.selection != selection) {
          return;
        }
        _addImage('Clipboard.png', uri);
        return;
      }
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted ||
          _body!.text != original ||
          _body!.selection != selection ||
          data?.text == null) {
        return;
      }
      if (_inLive) {
        _live.paste(data!.text!);
      } else {
        MarkdownCommands.insert(_body!, data!.text!);
        _onChanged();
      }
    } catch (e) {
      if (mounted) showToast(context, context.tr('Could not read clipboard.'));
    }
  }

  TextSelection get _assetSelection {
    final selection = _inLive ? _live.assetSelection : _body!.selection;
    return selection.isValid ? selection : _body!.selection;
  }

  void _addImage(String name, String uri) {
    final n = ref.read(noteProvider(widget.noteId));
    if (n == null || n.trashed) return;
    final id = newId();
    _body!.selection = _assetSelection;
    MarkdownCommands.insert(
      _body!,
      '\n\n![${name.replaceAll(RegExp(r'[\[\]\r\n]'), '_')}](attachment:$id)\n\n',
    );
    _library.updateContent(
      n.id,
      body: _body!.text,
      images: {...n.images, id: uri},
    );
    _previewText.value = _body!.text;
    _onChanged();
    _flush();
  }

  Future<void> _attachFiles([List<String>? paths]) async {
    if (_pickingImage ||
        ref.read(noteProvider(widget.noteId))?.trashed != false) {
      return;
    }
    _pickingImage = true;
    _live.flush();
    final original = _body!.text, selection = _body!.selection;
    final insertAt = _assetSelection;
    try {
      paths ??= [for (final f in await FilePicker.pickFiles()) ?f.path];
      if (paths.isEmpty) return;
      if (paths.length > 6) {
        throw const FormatException('Choose up to 6 files at a time.');
      }
      final attachments = <String, NoteAttachment>{},
          images = <String, String>{};
      final snippets = <String>[];
      for (final path in paths) {
        final id = newId();
        final name = path
            .split(RegExp(r'[/\\]'))
            .last
            .replaceAll(RegExp(r'[\[\]\r\n]'), '_');
        if (ref.read(noteProvider(widget.noteId))?.kind != NoteKind.code &&
            RegExp(
              r'\.(png|jpg|jpeg|webp|gif)$',
              caseSensitive: false,
            ).hasMatch(path)) {
          final file = File(path);
          if (await file.length() > 10 * 1024 * 1024) {
            throw const FormatException('Choose an image smaller than 10 MB.');
          }
          images[id] = await NoteImageService.embed(await file.readAsBytes());
          snippets.add('![$name](attachment:$id)');
        } else {
          attachments[id] = await NoteAttachmentService.read(path);
          snippets.add('[$name](markbit://attachment/$id)');
        }
      }
      if (!mounted ||
          _body!.text != original ||
          _body!.selection != selection ||
          ref.read(noteProvider(widget.noteId))?.trashed != false) {
        return;
      }
      final n = ref.read(noteProvider(widget.noteId))!;
      if (n.attachments.values.fold<int>(0, (sum, a) => sum + a.size) +
              attachments.values.fold<int>(0, (sum, a) => sum + a.size) >
          50 * 1024 * 1024) {
        throw const FormatException(
          'Attachments in a note can total up to 50 MB.',
        );
      }
      if (n.kind != NoteKind.code) {
        _body!.selection = insertAt;
        MarkdownCommands.insert(_body!, '\n\n${snippets.join('\n\n')}\n\n');
      }
      _library.updateContent(
        n.id,
        body: _body!.text,
        images: {...n.images, ...images},
        attachments: {...n.attachments, ...attachments},
      );
      _previewText.value = _body!.text;
      _onChanged();
      _flush();
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr(
            e is FormatException ? e.message : 'Could not attach files.',
          ),
        );
      }
    } finally {
      _pickingImage = false;
    }
  }

  Future<void> _insertImage() async {
    if (_pickingImage ||
        _body == null ||
        ref.read(noteProvider(widget.noteId))?.trashed != false) {
      return;
    }
    _pickingImage = true;
    final controller = _body!;
    final original = controller.text;
    final selection = _assetSelection;
    try {
      final image = await ref.read(noteImagePickerProvider)(
        context.tr('Choose image'),
      );
      if (image == null ||
          !mounted ||
          ref.read(noteProvider(widget.noteId))?.trashed != false) {
        return;
      }
      if (controller.text != original) {
        showToast(
          context,
          context.tr(
            'The note changed while choosing an image. Please try again.',
          ),
        );
        return;
      }
      final options = await showImageSizeDialog(context);
      if (options == null ||
          !mounted ||
          controller.text != original ||
          ref.read(noteProvider(widget.noteId))?.trashed != false) {
        return;
      }
      final id = newId();
      final note = ref.read(noteProvider(widget.noteId))!;
      controller.selection = selection;
      final label = selection.isValid && !selection.isCollapsed
          ? original.substring(selection.start, selection.end)
          : image.name;
      MarkdownCommands.insert(
        controller,
        '\n\n${options.markdown('attachment:$id', label)}\n\n',
      );
      _library.updateContent(
        widget.noteId,
        body: controller.text,
        images: {...note.images, id: image.uri},
      );
      _previewText.value = controller.text;
      _onChanged();
      _flush();
      if (!_inLive) _bodyFocus.requestFocus();
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr(
            e is FormatException ? e.message : 'Could not open this image.',
          ),
        );
      }
    } finally {
      _pickingImage = false;
    }
  }

  Future<void> _insertGallery() async {
    if (_pickingImage ||
        _body == null ||
        ref.read(noteProvider(widget.noteId))?.trashed != false) {
      return;
    }
    _pickingImage = true;
    final controller = _body!;
    final original = controller.text;
    final selection = _assetSelection;
    try {
      final picked = await ref.read(noteImagesPickerProvider)(
        context.tr('Add images side by side'),
      );
      if (picked.isEmpty ||
          !mounted ||
          ref.read(noteProvider(widget.noteId))?.trashed != false) {
        return;
      }
      if (controller.text != original) {
        showToast(
          context,
          context.tr(
            'The note changed while choosing an image. Please try again.',
          ),
        );
        return;
      }
      final note = ref.read(noteProvider(widget.noteId))!;
      final images = Map<String, String>.of(note.images);
      final cells = <String>[];
      for (final image in picked) {
        final id = newId();
        images[id] = image.uri;
        cells.add(
          const ImageOptions(
            rounded: true,
          ).markdown('attachment:$id', image.name),
        );
      }
      final row = StringBuffer();
      if (cells.length == 1) {
        row.writeln(cells.single);
      } else {
        row.writeln('| ${cells.take(2).join(' | ')} |');
        row.writeln('| --- | --- |');
        for (var i = 2; i < cells.length; i += 2) {
          row.writeln(
            '| ${cells[i]} | ${i + 1 < cells.length ? cells[i + 1] : ''} |',
          );
        }
      }
      controller.selection = selection;
      MarkdownCommands.insert(controller, '\n\n$row\n');
      _library.updateContent(
        widget.noteId,
        body: controller.text,
        images: images,
      );
      _previewText.value = controller.text;
      _onChanged();
      _flush();
      if (!_inLive) _bodyFocus.requestFocus();
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          context.tr(
            e is FormatException ? e.message : 'Could not open this image.',
          ),
        );
      }
    } finally {
      _pickingImage = false;
    }
  }

  Future<void> _resizeImage(
    String uri,
    String? title,
    int line,
    int occurrence,
    ImageLayout? layout,
  ) async {
    final controller = _body!;
    final original = controller.text;
    final offset = original
        .split('\n')
        .take(line)
        .fold<int>(0, (n, s) => n + s.length + 1);
    final pattern = RegExp(
      r'!\[(?:\\.|[^\]])*\]\(' +
          RegExp.escape(uri) +
          (title == null || title.isEmpty ? '' : ' "${RegExp.escape(title)}"') +
          r'\)',
    );
    final match = pattern
        .allMatches(original, offset)
        .elementAtOrNull(occurrence);
    if (match == null) return;
    final image = match[0]!;
    final alt = image
        .substring(2, image.indexOf(']('))
        .replaceAll(r'\[', '[')
        .replaceAll(r'\]', ']')
        .replaceAll(r'\\', r'\')
        .replaceAll('&#124;', '|');
    final options = await showImageSizeDialog(
      context,
      initial: ImageOptions.parse(title, alt: alt),
      layout: layout,
      editing: true,
    );
    if (options == null ||
        !mounted ||
        controller.text != original ||
        ref.read(noteProvider(widget.noteId))?.trashed != false) {
      return;
    }
    final replacement = options.remove ? '' : options.markdown(uri, alt);
    controller.value = TextEditingValue(
      text: original.replaceRange(match.start, match.end, replacement),
      selection: TextSelection.collapsed(
        offset: match.start + replacement.length,
      ),
    );
    _previewText.value = controller.text;
    _onChanged();
    _flush();
  }

  void _insertFromAi(String text) {
    if (ref.read(noteProvider(widget.noteId))?.trashed != false) return;
    final c = _body!;
    if (_inLive) {
      _live.insertBlock(text);
      showToast(context, context.tr('Inserted into note'));
      return;
    }
    final sel = c.selection;
    final at = sel.isValid && (!_inLive || _live.target != null)
        ? sel.end
        : c.text.length;
    final prefix = at > 0 && c.text[at - 1] != '\n' ? '\n\n' : '';
    final snippet = '$prefix$text\n';
    c.value = TextEditingValue(
      text: c.text.replaceRange(at, at, snippet),
      selection: TextSelection.collapsed(offset: at + snippet.length),
    );
    _onChanged();
    showToast(context, context.tr('Inserted into note'));
  }

  Future<void> _insertVisual(VisualKind kind) async {
    final block = await showVisualBlockDialog(context, kind: kind);
    if (!mounted || block == null) return;
    if (_inLive) {
      _live.insertBlock(block.markdown, activate: false);
    } else {
      _insertFromAi(block.markdown);
    }
    _previewText.value = _body!.text;
    _flush();
    final mode = ref.read(noteUiProvider(widget.noteId)).mode;
    final canSplit = (context.size?.width ?? 0) >= _minSplitWidth;
    if (mode == ViewMode.edit || (mode == ViewMode.split && !canSplit)) {
      ref
          .read(noteUiProvider(widget.noteId).notifier)
          .mode(canSplit ? ViewMode.split : ViewMode.preview);
    }
  }

  Future<void> _editVisual(CodeSegment segment) async {
    final source = _body!.text;
    final initial = VisualBlock.parse(segment.code);
    if (initial == null) {
      showToast(context, context.tr('Check the block data in the editor.'));
      return;
    }
    final updated = await showVisualBlockDialog(context, initial: initial);
    if (!mounted || updated == null) return;
    if (_body!.text != source) {
      showToast(context, context.tr('The note changed. Open the block again.'));
      return;
    }
    var line = 0;
    var start = 0;
    var end = source.length;
    for (final newline in '\n'.allMatches(source)) {
      if (line == segment.endLine) {
        end = newline.start;
        if (end > 0 && source[end - 1] == '\r') end--;
        break;
      }
      line++;
      if (line == segment.startLine) start = newline.end;
    }
    final original = source.substring(start, end);
    final replacement = original.contains('\r\n')
        ? updated.markdown.replaceAll('\n', '\r\n')
        : updated.markdown;
    _body!.text = source.replaceRange(start, end, replacement);
    _previewText.value = _body!.text;
    _onChanged();
    _flush();
  }

  void _jumpToLine(int line) {
    if (!_editScroll.hasClients) return;
    final y = _metrics.offsetOfLine(line) - 24;
    _editScroll.jumpTo(y.clamp(0, _editScroll.position.maxScrollExtent));
    final mode = ref.read(noteUiProvider(widget.noteId)).mode;
    if (mode == ViewMode.preview) {
      ref.read(noteUiProvider(widget.noteId).notifier).mode(ViewMode.split);
    }
  }

  int? _activeOutlineLine(ViewMode mode, List<Heading> headings) {
    if (mode == ViewMode.preview ||
        (mode == ViewMode.split && _outlineUsesPreview.value)) {
      return _previewHeadingLine.value;
    }
    if (mode == ViewMode.live) {
      return _live.headingAboveViewportGuide(headings);
    }
    if (!_editScroll.hasClients || !_editScroll.position.hasContentDimensions) {
      return null;
    }
    final position = _editScroll.position;
    final guide = position.pixels + position.viewportDimension / 3;
    var low = 0, high = headings.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_metrics.offsetOfLine(headings[mid].line) <= guide) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low == 0 ? null : headings[low - 1].line;
  }

  void _jumpToOutlineHeading(int line, ViewMode mode) {
    if (mode == ViewMode.preview || mode == ViewMode.split) {
      _previewPaneKey.currentState?.jumpToHeadingLine(line);
    }
    if (mode == ViewMode.live) {
      _live.jumpToHeading(line);
    } else if (mode != ViewMode.preview) {
      final body = _body!;
      final offset = line == 0
          ? 0
          : '\n'.allMatches(body.text).elementAtOrNull(line - 1)?.end;
      if (offset != null) {
        body.selection = TextSelection.collapsed(offset: offset);
        _jumpToLine(line);
      }
    }
  }

  void _changePreviewLanguage(
    String renderedBody,
    CodeSegment segment,
    String language,
  ) {
    final source = _body!.text;
    if (source != renderedBody ||
        Languages.find(segment.info)?.id == language ||
        segment.info == language) {
      return;
    }
    final lines = source.split('\n');
    if (segment.startLine >= lines.length) return;
    final first = lines[segment.startLine];
    final match = RegExp(
      r'^ {0,3}(`{3,}|~{3,})[ 	]*([^\s`]*)',
    ).firstMatch(first);
    if (match == null || match[2] != segment.info) return;
    // Preserve the fence marker, whitespace, extra info, and line ending.
    final infoStart = match.end - segment.info.length;
    final tail = first.substring(match.end).trim();
    final replacement = language.isEmpty && tail.isNotEmpty ? 'text' : language;
    lines[segment.startLine] = first.replaceRange(
      infoStart,
      match.end,
      replacement,
    );
    final updated = lines.join('\n');
    _body!.text = updated;
    _previewText.value = updated;
    _onChanged();
    _flush();
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final note = ref.watch(noteProvider(widget.noteId));
    if (note == null || _body == null) return const SizedBox.shrink();
    // Only what the editor shows: not every setting, runner output chunk or
    // UI flag change needs to rebuild the whole editor.
    ref.watch(
      settingsProvider.select(
        (s) => (s.editorFontSize, s.lineNumbers, s.markdownSuggestions),
      ),
    );
    final settings = ref.read(settingsProvider);
    final mode = ref.watch(noteUiProvider(widget.noteId).select((s) => s.mode));
    final runner = ref.watch(
      noteRunnerProvider(
        widget.noteId,
      ).select((r) => (isBusy: r.isBusy, panelVisible: r.panelVisible)),
    );
    final outlineOn = ref.watch(
      noteUiProvider(widget.noteId).select((s) => s.outline),
    );
    final aiOn = ref.watch(noteUiProvider(widget.noteId).select((s) => s.ai));
    final isCode = note.kind == NoteKind.code;
    final searching = ref.watch(
      noteUiProvider(widget.noteId).select((s) => s.search),
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activate(),
      child: ColoredBox(
        color: backdropShowsBehind(ref, noteOpen: true)
            ? Colors.transparent
            : p.editorBg,
        child: LayoutBuilder(
          builder: (context, cons) {
            final wide = cons.maxWidth >= 760;
            final savedAiWidth = ref.watch(
              noteUiProvider(widget.noteId).select((s) => s.aiWidth),
            );
            // Preserve saved sizes and the existing narrow target. A fresh
            // panel opens at the default width.
            final useDefaultAiWidth =
                !_aiWidthAdjusted &&
                savedAiWidth == 360 &&
                !ref.read(sharedPrefsProvider).containsKey('ai_panel_width_v1');
            final aiWidth =
                (useDefaultAiWidth ? AiPanel.defaultWidth : savedAiWidth).clamp(
                  320.0,
                  (cons.maxWidth - 320).clamp(320.0, 640.0),
                );
            final mainWidth = wide && aiOn
                ? cons.maxWidth - aiWidth
                : cons.maxWidth;
            final canSplit = mainWidth >= _minSplitWidth;
            final effective = mode == ViewMode.split && !canSplit
                ? ViewMode.edit
                : mode;

            final main = Column(
              key: _mainPaneKey,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  mobile: widget.mobile,
                  secondary: widget.secondary,
                  reserveCaption: widget.atWindowEdge && !(wide && aiOn),
                  note: note,
                  isCode: isCode,
                  mode: mode,
                  canSplit: canSplit,
                  onFlush: _flush,
                  onRun: _runAtCursor,
                  showRun:
                      isCode &&
                      (Languages.find(note.language)?.runnable ?? false),
                  onExport: () => showShareDialog(
                    context,
                    ref.read(noteProvider(note.id)) ?? note,
                  ),
                  getBody: () => _body!.text,
                ),
                // In Live mode the cover, meta row and toolbar scroll away
                // with the document (see _documentHeader).
                if (mode != ViewMode.live || isCode) ..._documentHeader(note),
                if (note.attachments.isNotEmpty) AttachmentPanel(note: note),
                if (note.trashed) _TrashBanner(noteId: widget.noteId),
                if (searching)
                  FindReplaceBar(
                    blocks: mode == ViewMode.live && !isCode ? _live : null,
                    controller: _body!,
                    replace: ref.watch(
                      noteUiProvider(widget.noteId).select((s) => s.replace),
                    ),
                    readOnly: note.trashed,
                    onChanged: _onChanged,
                    onClose: () => ref
                        .read(noteUiProvider(widget.noteId).notifier)
                        .search(false),
                    onNavigate: (range) {
                      if (mode == ViewMode.live && !isCode) {
                        _live.jumpTo(range, requestFocus: false);
                      } else {
                        _jumpToLine(
                          '\n'
                              .allMatches(_body!.text.substring(0, range.start))
                              .length,
                        );
                      }
                    },
                  ),
                Expanded(
                  child: HeadingsMinimap(
                    enabled: !isCode,
                    body: _previewText,
                    scrollChanges: _headingScrollChanges,
                    activeHeading: (headings) =>
                        _activeOutlineLine(effective, headings),
                    pinned: outlineOn,
                    onJump: (line) => _jumpToOutlineHeading(line, effective),
                    child: _buildBody(
                      context,
                      note,
                      settings,
                      mode,
                      isCode,
                      canSplit,
                      runner.isBusy,
                    ),
                  ),
                ),
                if (runner.panelVisible) ...[
                  ResizeHandle(
                    axis: Axis.vertical,
                    onDrag: (dy) => setState(() {
                      _runPanelHeight = (_runPanelHeight - dy).clamp(
                        120.0,
                        cons.maxHeight * 0.7,
                      );
                    }),
                  ),
                  SizedBox(
                    height: _runPanelHeight,
                    child: RunPanel(
                      noteId: widget.noteId,
                      onRerun:
                          ref
                              .read(noteRunnerProvider(widget.noteId).notifier)
                              .canRerun
                          ? ref
                                .read(
                                  noteRunnerProvider(widget.noteId).notifier,
                                )
                                .rerun
                          : null,
                      onAskAi: _askAiAboutOutput,
                    ),
                  ),
                ],
                _StatusBar(
                  note: note,
                  onOpenNote: _openInPane,
                  dirty: _dirtyState,
                  controller: _body!,
                  language: Languages.find(note.language)?.name,
                ),
              ],
            );

            Widget? side;
            // A narrow editor shows the assistant in its place; Find in note
            // takes that place while it is open.
            if (aiOn && (wide || !searching)) {
              side = AiPanel(
                key: ValueKey(widget.noteId),
                reserveCaption: widget.atWindowEdge,
                noteId: widget.noteId,
                noteTitle: note.displayTitle,
                width: wide ? aiWidth : cons.maxWidth,
                noteContext: _contextForAi,
                onInsert: _insertFromAi,
                noteBody: () => _body?.text ?? '',
                onApplyEdit: (expected, updated) {
                  if (!mounted ||
                      _body == null ||
                      _body!.text != expected ||
                      ref.read(noteProvider(widget.noteId))?.trashed != false) {
                    return false;
                  }
                  _body!.value = TextEditingValue(
                    text: updated,
                    selection: TextSelection.collapsed(offset: updated.length),
                  );
                  _previewText.value = updated;
                  _onChanged();
                  _flush();
                  return true;
                },
                onClose: () =>
                    ref.read(noteUiProvider(widget.noteId).notifier).ai(false),
              );
            }

            if (side == null) return main;
            side = FadeIn(
              key: const ValueKey('side-ai'),
              offset: const Offset(.04, 0),
              child: side,
            );
            if (wide) {
              final maxAi = (cons.maxWidth - 320).clamp(320.0, 640.0);
              final mainPane = RepaintBoundary(child: main);
              final sidePane = RepaintBoundary(child: side);
              // While dragging, the width lives here and only layout runs:
              // the editor and the assistant are the same widgets every
              // frame, so neither rebuilds until the drag ends.
              return ValueListenableBuilder<double?>(
                valueListenable: _aiDragWidth,
                builder: (context, drag, _) {
                  final w = (drag ?? aiWidth).clamp(320.0, maxAi);
                  return Stack(
                    children: [
                      Row(
                        children: [
                          Expanded(child: mainPane),
                          SizedBox(width: w, child: sidePane),
                        ],
                      ),
                      Positioned(
                        right: w - 3.5,
                        top: 0,
                        bottom: 0,
                        child: ResizeHandle(
                          key: const ValueKey('ai-panel-resize'),
                          showDivider: false,
                          onDrag: (dx) => _aiDragWidth.value =
                              ((_aiDragWidth.value ?? aiWidth) - dx).clamp(
                                320.0,
                                maxAi,
                              ),
                          onEnd: () {
                            final width = _aiDragWidth.value;
                            if (width != null) _resizeAiPanel(width);
                            _aiDragWidth.value = null;
                            ref
                                .read(noteUiProvider(widget.noteId).notifier)
                                .persistWidth();
                          },
                        ),
                      ),
                    ],
                  );
                },
              );
            }
            return Stack(
              children: [
                // A narrow assistant is a separate full-width view.
                Positioned.fill(child: side),
              ],
            );
          },
        ),
      ),
    );
  }

  void _resizeAiPanel(double width) {
    if (!_aiWidthAdjusted) setState(() => _aiWidthAdjusted = true);
    ref.read(noteUiProvider(widget.noteId).notifier).aiWidth(width);
  }

  static bool _scrolledPast(ScrollController c) =>
      c.hasClients && c.positions.any((p) => p.pixels > 24);

  void _activate() => ref.read(editorFocusProvider.notifier).set(widget.noteId);
  void _openInPane(String id) {
    _flush();
    if (widget.secondary) {
      ref.read(openNoteProvider.notifier).split(id);
    } else {
      ref.read(openNoteProvider.notifier).open(id);
    }
  }

  /// Cover/title and the notebook-status-tags row.
  List<Widget> _documentHeader(Note note, {bool scrolling = false}) => [
    ListenableBuilder(
      listenable: Listenable.merge([_coverCollapsed, _titleFocus]),
      // The cover and the meta row span the whole pane, like Notion; only
      // the body keeps a readable column.
      builder: (context, _) => SizedBox(
        width: double.infinity,
        child: NoteCoverHeader(
          note: note,
          controller: _title,
          focusNode: _titleFocus,
          onChanged: () => _onChanged(rebuild: false),
          onSubmitted: _focusBody,
          onCoverChanged: (image) => _library.setCover(widget.noteId, image),
          // A header that scrolls with the page never needs to shrink.
          collapsed: !scrolling && _coverCollapsed.value,
        ),
      ),
    ),
    SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.xlg, Sp.xs, Sp.xl, Sp.sm),
        child: NoteMetaBar(noteId: widget.noteId),
      ),
    ),
  ];

  Widget _buildBody(
    BuildContext context,
    Note note,
    AppSettings settings,
    ViewMode mode,
    bool isCode,
    bool canSplit,
    bool runnerBusy,
  ) {
    final p = context.palette;
    final body = _body!;
    final effective = isCode
        ? ViewMode.edit
        : (mode == ViewMode.split && !canSplit ? ViewMode.edit : mode);

    Widget dropTarget(Widget child) => DropTarget(
      onDragEntered: (_) => setState(() => _dropping = true),
      onDragExited: (_) => setState(() => _dropping = false),
      onDragDone: (details) {
        setState(() => _dropping = false);
        _attachFiles(details.files.map((f) => f.path).toList());
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: _dropping ? Border.all(color: p.accent, width: 2) : null,
        ),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyV, control: true):
                _paste,
            const SingleActivator(LogicalKeyboardKey.keyV, meta: true): _paste,
          },
          child: child,
        ),
      ),
    );

    void createLinkedNote(String title) {
      final n = ref
          .read(libraryProvider.notifier)
          .createNote(title: title, notebookId: note.notebookId);
      _openInPane(n.id);
    }

    void toggleTask(int line, bool checked) {
      // Repeating tasks move to their next date instead.
      final (updated, next) = toggleTaskLine(
        note.copyWith(body: body.text),
        line,
        checked,
      );
      body.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(
          offset: body.selection.extentOffset.clamp(0, updated.length),
        ),
      );
      _previewText.value = updated;
      _onChanged();
      _flush();
      if (next != null && context.mounted) {
        showToast(
          context,
          context.tr('Repeats: next on {date}', {
            'date': dueLabel(context, next),
          }),
        );
      }
    }

    String? resolveNote(String title) =>
        ref.read(libraryProvider).findNoteIdByTitle(title);

    FormatToolbar formatToolbar({BlockEditorHandle? live}) => FormatToolbar(
      controller: body,
      focusNode: _bodyFocus,
      live: live,
      onChanged: (_) => _onChanged(),
      onInsertImage: _insertImage,
      onAttachFile: _attachFiles,
      onInsertGallery: _insertGallery,
      onInsertVisual: _insertVisual,
      pickNoteLinks: () async {
        final ids = await pickNotes(context, exclude: note.id);
        if (ids == null || ids.isEmpty || !mounted) return null;
        final notes = ref.read(libraryProvider).notes;
        return [
          for (final id in ids)
            if (notes[id] case final linked?)
              (id, linked.displayTitle.replaceAll(RegExp(r'[\[\]\r\n]'), ' ')),
        ];
      },
    );

    Widget editorArea(Widget editor) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isCode && !note.trashed)
          TextFieldTapRegion(child: formatToolbar()),
        Expanded(child: dropTarget(editor)),
      ],
    );

    Widget source() => editorArea(
      CodeTextEditor(
        key: _sourceEditorKey,
        controller: body,
        focusNode: _bodyFocus,
        scrollController: _editScroll,
        metrics: _metrics,
        fontSize: settings.editorFontSize,
        showLineNumbers: settings.lineNumbers,
        isCode: isCode,
        markdownSuggestions: settings.markdownSuggestions,
        completionNoteTitles: () => ref
            .read(libraryProvider)
            .notes
            .values
            .where((n) => !n.trashed && n.id != widget.noteId)
            .map((n) => n.displayTitle),
        completionImageUris: () =>
            note.images.keys.map((id) => 'attachment:$id'),
        readOnly: note.trashed,
        hint: isCode
            ? context.tr('Write code\u2026')
            : context.tr('Write in Markdown\u2026'),
        onChanged: (_) => _onChanged(rebuild: false),
        onRun: _runAtCursor,
        shortcuts: ref.watch(shortcutsProvider),
      ),
    );

    final preview = ValueListenableBuilder<String>(
      valueListenable: _previewText,
      builder: (context, text, _) => MarkdownPreview(
        key: _previewPaneKey,
        noteId: widget.noteId,
        body: text,
        showContents: false,
        onCodeLanguage: note.trashed
            ? null
            : (segment, language) =>
                  _changePreviewLanguage(text, segment, language),
        images: note.images,
        attachments: note.attachments,
        onEditImage: note.trashed ? null : _resizeImage,
        scrollController: _previewScroll,
        onActiveHeading: (line) => _previewHeadingLine.value = line,
        resolveNoteId: resolveNote,
        onOpenNote: _openInPane,
        onCreateNote: createLinkedNote,
        onRun: _run,
        onEditVisual: note.trashed ? null : _editVisual,
        onToggleTask: note.trashed ? null : toggleTask,
      ),
    );

    final liveToolbar = formatToolbar(live: _live);

    Widget live() => dropTarget(
      BlockEditor(
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._documentHeader(note, scrolling: true),
            if (!note.trashed) TextFieldTapRegion(child: liveToolbar),
          ],
        ),
        controller: body,
        handle: _live,
        renderer: MarkdownRenderer(
          noteId: widget.noteId,
          images: note.images,
          attachments: note.attachments,
          onEditImage: note.trashed ? null : _resizeImage,
          resolveNoteId: resolveNote,
          onOpenNote: _openInPane,
          onCreateNote: createLinkedNote,
          onRun: _run,
          onEditVisual: note.trashed ? null : _editVisual,
          onToggleTask: note.trashed ? null : toggleTask,
        ),
        readOnly: note.trashed,
        fontSize: settings.editorFontSize,
        onChanged: () => _onChanged(rebuild: false),
        onPendingChange: () => _onChanged(rebuild: false),
        onPaste: _paste,
        onCreateWikiNote: (title) {
          final library = ref.read(libraryProvider);
          if (library.findNoteIdByTitle(title) != null) return;
          ref
              .read(libraryProvider.notifier)
              .createNote(title: title, notebookId: note.notebookId);
        },
        completionNoteTitles: () => ref
            .read(libraryProvider)
            .notes
            .values
            .where(
              (n) =>
                  !n.trashed &&
                  n.kind != NoteKind.canvas &&
                  n.title.trim().isNotEmpty,
            )
            .map((n) => n.title.trim()),
        onRunAtCursor: _runAtCursor,
        runnerBusy: runnerBusy,
        onInsertImage: _insertImage,
        menuActions: BlockMenuActions(
          onTextColor: () => liveToolbar.pickTextColor(context),
          onFontSize: () => liveToolbar.pickTypography(context, family: false),
          onFontFamily: () => liveToolbar.pickTypography(context, family: true),
          onInsertTable: () => liveToolbar.insertTable(context),
          onLinkNote: () => liveToolbar.insertNoteLink(context),
          onInsertGallery: _insertGallery,
          onAttachFile: _attachFiles,
          onInsertVisual: _insertVisual,
          onFind: () => _showNoteFind(ref, note.id, mode: ViewMode.live),
          onReplace: () =>
              _showNoteFind(ref, note.id, mode: ViewMode.live, replace: true),
        ),
        scrollController: _liveScroll,
        shortcuts: ref.watch(shortcutsProvider),
      ),
    );

    return FadeIn(
      key: ValueKey(effective),
      from: .35,
      child: switch (effective) {
        ViewMode.live => live(),
        ViewMode.edit => _DocumentColumn(child: source()),
        ViewMode.preview => preview,
        ViewMode.split => Row(
          children: [
            Expanded(child: source()),
            VerticalDivider(width: 1, color: p.separator),
            Expanded(child: preview),
          ],
        ),
      },
    );
  }
}

class _DocumentColumn extends StatelessWidget {
  const _DocumentColumn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

/// Narrowest editor pane that can show source and preview side by side.
const double _minSplitWidth = 640;

// ------------------------------------------------------------------ header

void _showNoteFind(
  WidgetRef ref,
  String noteId, {
  required ViewMode mode,
  bool replace = false,
}) {
  final ui = ref.read(noteUiProvider(noteId).notifier);
  if (mode != ViewMode.live) ui.mode(ViewMode.edit);
  ui.search(true, replace: replace);
}

class _Header extends ConsumerWidget {
  const _Header({
    this.secondary = false,
    this.reserveCaption = false,
    required this.mobile,
    required this.note,
    required this.isCode,
    required this.mode,
    required this.canSplit,
    required this.onFlush,
    required this.onRun,
    required this.showRun,
    required this.onExport,
    required this.getBody,
  });

  final bool mobile, secondary;

  /// Leave room for the window controls at the right end.
  final bool reserveCaption;
  final Note note;
  final bool isCode;
  final ViewMode mode;
  final bool canSplit;
  final VoidCallback onFlush;
  final VoidCallback onRun;
  final bool showRun;
  final VoidCallback onExport;
  final String Function() getBody;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final nav = ref.watch(openNoteProvider);
    final ai = ref.watch(noteUiProvider(note.id).select((s) => s.ai));
    final running = ref.watch(
      noteRunnerProvider(note.id).select((s) => s.isBusy),
    );
    final library = ref.read(libraryProvider.notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        return WindowDragArea(
          child: Container(
            // 44px of content plus the hairline, like every other pane
            // header, so the lines meet at the same height across panes.
            height: Density.toolbar + 1,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.separator)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
              child: CustomMultiChildLayout(
                delegate: _HeaderLayout(),
                children: [
                  LayoutId(
                    id: _HeaderSlot.leading,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (secondary)
                          AppIconButton(
                            icon: LucideIcons.x,
                            tooltip: context.tr('Close split'),
                            onPressed: () {
                              onFlush();
                              ref.read(openNoteProvider.notifier).split(null);
                            },
                          )
                        else if (mobile)
                          AppIconButton(
                            icon: LucideIcons.arrowLeft,
                            tooltip: context.tr('Back to notes'),
                            onPressed: () {
                              onFlush();
                              Navigator.of(context).maybePop();
                            },
                          )
                        else if (ref.watch(noteWindowProvider) == null)
                          const LayoutPickerButton(),
                        if (!mobile &&
                            !compact &&
                            !secondary &&
                            ref.watch(noteWindowProvider) == null) ...[
                          AppIconButton(
                            icon: LucideIcons.chevronLeft,
                            tooltip: context.tr('Previous note'),
                            onPressed: nav.canBack
                                ? ref.read(openNoteProvider.notifier).back
                                : null,
                          ),
                          AppIconButton(
                            icon: LucideIcons.chevronRight,
                            tooltip: context.tr('Next note'),
                            onPressed: nav.canForward
                                ? ref.read(openNoteProvider.notifier).forward
                                : null,
                          ),
                        ],
                        if (!mobile && !compact && !isCode)
                          _HeaderDivider(color: p.separator),
                      ],
                    ),
                  ),
                  if (!isCode)
                    LayoutId(
                      id: _HeaderSlot.center,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _ModeSwitcher(
                            mode: mode == ViewMode.split && !canSplit
                                ? ViewMode.edit
                                : mode,
                            canSplit: canSplit,
                            noteId: note.id,
                          ),
                        ),
                      ),
                    ),
                  LayoutId(
                    id: _HeaderSlot.trailing,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!mobile && !compact && !isCode)
                          _HeaderDivider(color: p.separator),
                        if (showRun && !compact)
                          Padding(
                            padding: const EdgeInsets.only(right: Sp.xs),
                            child: _RunChip(
                              running: running,
                              onPressed: running ? null : onRun,
                            ),
                          ),
                        if (!mobile)
                          _HeaderToggle(
                            icon: MarkbitIcons.ai,
                            tooltip: context.tr('AI assistant'),
                            selected: ai,
                            onPressed: () => ref
                                .read(noteUiProvider(note.id).notifier)
                                .toggleAi(),
                          ),
                        PopupMenuButton<String>(
                          borderRadius: BorderRadius.circular(Rad.md),
                          tooltip: context.tr('More'),
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(Density.controlSm),
                            minimumSize: const Size.square(Density.controlSm),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(
                            LucideIcons.ellipsisVertical,
                            color: p.textMuted,
                            size: Density.icon,
                          ),
                          onSelected: (v) async {
                            switch (v) {
                              case 'list':
                                ref
                                    .read(noteListVisibleProvider.notifier)
                                    .toggle();
                              case 'previous':
                                ref.read(openNoteProvider.notifier).back();
                              case 'next':
                                ref.read(openNoteProvider.notifier).forward();
                              case 'run':
                                onRun();
                              case 'ai':
                                ref
                                    .read(noteUiProvider(note.id).notifier)
                                    .toggleAi();
                              case 'pin':
                                library.togglePin(note.id);
                              case 'star':
                                library.toggleStar(note.id);
                              case 'window':
                                await openNoteWindow(context, ref, note.id);
                              case 'graph':
                                onFlush();
                                await showGraphView(context, focusId: note.id);
                              case 'duplicate':
                                onFlush();
                                final copy = library.duplicate(note.id);
                                if (copy != null) {
                                  if (secondary) {
                                    ref
                                        .read(openNoteProvider.notifier)
                                        .split(copy.id);
                                  } else {
                                    ref
                                        .read(openNoteProvider.notifier)
                                        .open(copy.id);
                                  }
                                }
                              case 'copy':
                                await Clipboard.setData(
                                  ClipboardData(text: getBody()),
                                );
                                if (context.mounted) {
                                  showToast(
                                    context,
                                    context.tr('Copied to clipboard'),
                                  );
                                }
                              case 'export':
                                onFlush();
                                onExport();
                              case 'find':
                              case 'replace':
                                _showNoteFind(
                                  ref,
                                  note.id,
                                  mode: mode,
                                  replace: v == 'replace',
                                );
                              case 'history':
                                onFlush();
                                await showNoteHistory(context, ref, note.id);
                              case 'lock':
                                onFlush();
                                if (await showLockNoteDialog(
                                      context,
                                      note.id,
                                    ) &&
                                    context.mounted) {
                                  showToast(context, context.tr('Note locked'));
                                }
                              case 'relock':
                                ref
                                    .read(noteVaultProvider.notifier)
                                    .lock(note.id);
                              case 'unlock':
                                await confirmRemoveLock(context, ref, note.id);
                              case 'pdf':
                              case 'print':
                                onFlush();
                                final current = ref.read(noteProvider(note.id));
                                if (current != null) {
                                  await PdfExportService.export(
                                    context,
                                    current,
                                    print: v == 'print',
                                  );
                                }
                              case 'template':
                                final name = await promptText(
                                  context,
                                  title: context.tr('Save as template'),
                                  initial: note.displayTitle,
                                  hint: context.tr('Template name'),
                                );
                                if (name != null) {
                                  library.saveTemplate(
                                    name: name,
                                    title: note.title,
                                    body: getBody(),
                                    notebookId: note.notebookId,
                                    tagIds: note.tagIds,
                                    images: note.images,
                                    attachments: note.attachments,
                                  );
                                  if (context.mounted) {
                                    showToast(
                                      context,
                                      context.tr('Template saved'),
                                    );
                                  }
                                }
                              case 'info':
                                if (context.mounted) {
                                  _showInfo(context, getBody());
                                }
                              case 'trash':
                                onFlush();
                                library.trash(note.id);
                                if (mobile && context.mounted) {
                                  Navigator.of(context).maybePop();
                                }
                                if (context.mounted) {
                                  showToast(
                                    context,
                                    context.tr('Moved to trash'),
                                    actionLabel: context.tr('Undo'),
                                    onAction: () => library.restore(note.id),
                                  );
                                }
                            }
                          },
                          itemBuilder: (ctx) => [
                            _item(
                              'find',
                              LucideIcons.search,
                              ctx.tr('Find in note'),
                              p,
                            ),
                            if (!note.trashed)
                              _item(
                                'replace',
                                LucideIcons.replace,
                                ctx.tr('Find and replace'),
                                p,
                              ),
                            if (!note.isLocked)
                              _item(
                                'history',
                                LucideIcons.history,
                                ctx.tr('Version history'),
                                p,
                              ),
                            _item(
                              'pdf',
                              LucideIcons.fileDown,
                              ctx.tr('Export PDF'),
                              p,
                            ),
                            _item(
                              'print',
                              LucideIcons.printer,
                              ctx.tr('Print'),
                              p,
                            ),
                            if (compact && !mobile && !secondary) ...[
                              _item(
                                'list',
                                LucideIcons.list,
                                ctx.tr(
                                  ref.read(noteListVisibleProvider)
                                      ? 'Hide note list'
                                      : 'Show note list',
                                ),
                                p,
                              ),
                              if (nav.canBack)
                                _item(
                                  'previous',
                                  LucideIcons.arrowLeft,
                                  ctx.tr('Previous note'),
                                  p,
                                ),
                              if (nav.canForward)
                                _item(
                                  'next',
                                  LucideIcons.arrowRight,
                                  ctx.tr('Next note'),
                                  p,
                                ),
                              if (showRun && !running)
                                _item(
                                  'run',
                                  LucideIcons.play,
                                  ctx.tr('Run'),
                                  p,
                                ),
                            ],
                            if (mobile || compact) ...[
                              _item(
                                'ai',
                                MarkbitIcons.ai,
                                ctx.tr('AI assistant'),
                                p,
                              ),
                              const PopupMenuDivider(),
                            ],
                            _item(
                              'pin',
                              note.pinned ? LucideIcons.pin : LucideIcons.pin,
                              note.pinned
                                  ? ctx.tr('Unpin')
                                  : ctx.tr('Pin to top'),
                              p,
                            ),
                            _item(
                              'star',
                              note.starred
                                  ? LucideIcons.star
                                  : LucideIcons.star,
                              note.starred
                                  ? ctx.tr('Remove from starred')
                                  : ctx.tr('Add to starred'),
                              p,
                            ),
                            _item(
                              'duplicate',
                              LucideIcons.copy,
                              ctx.tr('Duplicate'),
                              p,
                            ),
                            if (canOpenNoteWindows &&
                                ref.read(noteWindowProvider) == null)
                              _item(
                                'window',
                                LucideIcons.externalLink,
                                ctx.tr('Open in new window'),
                                p,
                              ),
                            if (!isCode)
                              _item(
                                'graph',
                                LucideIcons.waypoints,
                                ctx.tr('Show in link graph'),
                                p,
                              ),
                            _item(
                              'copy',
                              LucideIcons.copy,
                              ctx.tr('Copy contents'),
                              p,
                            ),
                            _item(
                              'export',
                              LucideIcons.share,
                              ctx.tr('Export and share…'),
                              p,
                            ),
                            _item(
                              'template',
                              LucideIcons.layoutTemplate,
                              ctx.tr('Save as template'),
                              p,
                            ),
                            _item(
                              'info',
                              LucideIcons.info,
                              ctx.tr('Note info'),
                              p,
                            ),
                            const PopupMenuDivider(),
                            if (!note.trashed && !note.isLocked)
                              _item(
                                'lock',
                                LucideIcons.lock,
                                ctx.tr('Lock with password\u2026'),
                                p,
                              ),
                            if (note.isLocked) ...[
                              _item(
                                'relock',
                                LucideIcons.lock,
                                ctx.tr('Lock now'),
                                p,
                              ),
                              _item(
                                'unlock',
                                LucideIcons.lockOpen,
                                ctx.tr('Remove lock\u2026'),
                                p,
                              ),
                            ],
                            _item(
                              'trash',
                              LucideIcons.trash2,
                              ctx.tr('Move to trash'),
                              p,
                              color: p.danger,
                            ),
                          ],
                        ),
                        if (reserveCaption) const CaptionSpace(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  PopupMenuItem<String> _item(
    String v,
    IconData icon,
    String label,
    AppPalette p, {
    Color? color,
  }) => AppMenuItem<String>(
    value: v,
    child: Row(
      children: [
        Icon(icon, size: 18, color: color ?? p.textMuted),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: color)),
      ],
    ),
  );

  void _showInfo(BuildContext context, String body) {
    showAppDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: LucideIcons.info,
        title: ctx.tr('Note info'),
        subtitle: note.displayTitle,
        width: 440,
        content: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.md,
            vertical: Sp.xs,
          ),
          decoration: Squircle.decoration(Rad.lg, color: ctx.palette.card),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _infoRow(
                ctx,
                ctx.tr('Created'),
                '${note.createdAt.toLocal()}'.split('.').first,
              ),
              _infoRow(
                ctx,
                ctx.tr('Updated'),
                '${timeAgo(note.updatedAt)} (${note.updatedAt.toLocal()})'
                    .replaceAll(RegExp(r'\.\d+'), ''),
              ),
              _infoRow(ctx, ctx.tr('Words'), '${wordCount(body)}'),
              _infoRow(ctx, ctx.tr('Characters'), '${body.length}'),
              _infoRow(
                ctx,
                ctx.tr('Lines'),
                '${'\n'.allMatches(body).length + 1}',
              ),
              _infoRow(ctx, 'ID', note.id),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.tr('Close')),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(BuildContext context, String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Sp.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Text(
            k,
            style: TextStyle(
              color: context.palette.textMuted,
              fontSize: Fs.small,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            v,
            style: TextStyle(
              color: context.palette.text,
              fontSize: Fs.small,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
}

class _RunChip extends StatelessWidget {
  const _RunChip({required this.running, required this.onPressed});
  final bool running;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: context.tr('Run ({key}+Enter)', {'key': PlatformInfo.modKey}),
      child: Material(
        color: p.fill,
        shape: Squircle.border(Rad.btn),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onPressed,
          hoverColor: p.hover,
          child: Container(
            height: Density.controlSm,
            padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (running)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: AppSpinner(color: p.success),
                  )
                else
                  Icon(LucideIcons.play, size: Density.icon, color: p.success),
                const SizedBox(width: 4),
                Text(
                  context.tr('Run'),
                  style: TextStyle(
                    color: p.success,
                    fontWeight: FontWeight.w600,
                    fontSize: Fs.small,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _HeaderSlot { leading, center, trailing }

class _HeaderLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final bounds = BoxConstraints.loose(size);
    final leading = layoutChild(_HeaderSlot.leading, bounds);
    final trailing = layoutChild(_HeaderSlot.trailing, bounds);
    positionChild(
      _HeaderSlot.leading,
      Offset(0, (size.height - leading.height) / 2),
    );
    positionChild(
      _HeaderSlot.trailing,
      Offset(size.width - trailing.width, (size.height - trailing.height) / 2),
    );
    if (!hasChild(_HeaderSlot.center)) return;
    final side = leading.width > trailing.width
        ? leading.width
        : trailing.width;
    final centerWidth = (size.width - 2 * side).clamp(0.0, size.width);
    final center = layoutChild(
      _HeaderSlot.center,
      BoxConstraints.tightFor(width: centerWidth, height: size.height),
    );
    positionChild(
      _HeaderSlot.center,
      Offset((size.width - center.width) / 2, 0),
    );
  }

  @override
  bool shouldRelayout(_HeaderLayout oldDelegate) => false;
}

class _HeaderToggle extends StatelessWidget {
  const _HeaderToggle({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      selected: selected,
      child: DecoratedBox(
        decoration: Squircle.decoration(
          Rad.sm,
          color: selected ? p.fill : null,
        ),
        child: AppIconButton(
          icon: icon,
          tooltip: tooltip,
          color: selected ? p.text : null,
          onPressed: onPressed,
        ),
      ),
    );
  }
}

class _HeaderDivider extends StatelessWidget {
  const _HeaderDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: Sp.lg,
    margin: const EdgeInsets.symmetric(horizontal: Sp.xs),
    color: color,
  );
}

class _ModeSwitcher extends ConsumerWidget {
  const _ModeSwitcher({
    required this.mode,
    required this.noteId,
    this.canSplit = true,
  });
  final ViewMode mode;
  final String noteId;
  final bool canSplit;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      SegmentedControl<ViewMode>(
        selected: mode,
        onChanged: (value) =>
            ref.read(noteUiProvider(noteId).notifier).mode(value),
        segments: [
          Segment(
            value: ViewMode.live,
            icon: LucideIcons.squarePen,
            tooltip: context.tr('Live'),
          ),
          Segment(
            value: ViewMode.edit,
            icon: LucideIcons.code,
            tooltip: context.tr('Source'),
          ),
          Segment(
            value: ViewMode.split,
            icon: LucideIcons.columns2,
            enabled: canSplit,
            tooltip: context.tr(
              canSplit ? 'Split' : 'Split view needs a wider pane',
            ),
          ),
          Segment(
            value: ViewMode.preview,
            icon: LucideIcons.eye,
            tooltip: context.tr('Preview'),
          ),
        ],
      );
}

class _TrashBanner extends ConsumerWidget {
  const _TrashBanner({required this.noteId});
  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final lib = ref.read(libraryProvider.notifier);
    return Container(
      margin: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.sm),
      padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.xs),
      decoration: Squircle.decoration(
        Rad.btn,
        color: p.danger.withValues(alpha: p.isDark ? .16 : .08),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.trash2, size: 18, color: p.danger),
          const SizedBox(width: Sp.sm),
          Expanded(
            child: Text(
              context.tr('This note is in the trash and is read-only.'),
              style: TextStyle(color: p.text, fontSize: Fs.small),
            ),
          ),
          TextButton(
            onPressed: () => lib.restore(noteId),
            child: Text(context.tr('Restore')),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            onPressed: () async {
              final ok = await confirmAction(
                context,
                title: context.tr('Delete permanently?'),
                message: context.tr('This note will be removed for good.'),
              );
              if (ok) {
                ref.read(openNoteProvider.notifier).close();
                lib.deleteForever(noteId);
              }
            },
            child: Text(context.tr('Delete forever')),
          ),
        ],
      ),
    );
  }
}

class _StatusBar extends StatefulWidget {
  const _StatusBar({
    required this.note,
    required this.onOpenNote,
    required this.dirty,
    required this.controller,
    required this.language,
  });

  final Note note;
  final ValueChanged<String> onOpenNote;
  final ValueListenable<bool> dirty;
  final SyntaxController controller;
  final String? language;

  @override
  State<_StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<_StatusBar> {
  String? _countedText;
  int _words = 0;
  List<int> _starts = [0];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = TextStyle(
      color: p.textFaint,
      fontSize: Fs.micro,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      height: Density.controlSm,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.separator)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final text = widget.controller.text;
          if (_countedText != text) {
            _words = wordCount(text);
            _starts = [0];
            for (var i = text.indexOf('\n'); i >= 0;) {
              _starts.add(i + 1);
              i = text.indexOf('\n', i + 1);
            }
            _countedText = text;
          }
          final selection = widget.controller.selection;
          final offset = selection.isValid
              ? selection.extentOffset.clamp(0, text.length)
              : 0;
          var lo = 0;
          var hi = _starts.length;
          while (lo + 1 < hi) {
            final mid = (lo + hi) ~/ 2;
            if (_starts[mid] <= offset) {
              lo = mid;
            } else {
              hi = mid;
            }
          }
          final line = lo + 1;
          final col = offset - _starts[lo] + 1;
          return LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                _SaveState(noteId: widget.note.id, dirty: widget.dirty),
                const SizedBox(width: Sp.lg),
                if (constraints.maxWidth >= 300) ...[
                  Text(context.tr('{n} words', {'n': _words}), style: style),
                  const SizedBox(width: Sp.lg),
                ],
                if (constraints.maxWidth >= 440)
                  Text(
                    context.tr('{n} chars', {'n': text.length}),
                    style: style,
                  ),
                // Everything after the counts hugs the right edge.
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (widget.language != null &&
                          constraints.maxWidth >= 400) ...[
                        Text(widget.language!, style: style),
                        const SizedBox(width: Sp.lg),
                      ],
                      Flexible(
                        child: Text(
                          context.tr('Ln {line}, Col {col}', {
                            'line': line,
                            'col': col,
                          }),
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Sp.sm),
                EditorPopover(
                  width: 300,
                  preferAbove: true,
                  anchor: (toggle) => AppIconButton(
                    icon: LucideIcons.info,
                    tooltip: context.tr('Note info'),
                    size: Density.iconSm,
                    boxSize: 24,
                    onPressed: toggle,
                  ),
                  content: (close) => NoteInfo(
                    note: widget.note,
                    body: text,
                    onOpenNote: (id) {
                      close();
                      widget.onOpenNote(id);
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Save status of a note: unsaved edits, saving, saved or failed (retry).
class _SaveState extends ConsumerWidget {
  const _SaveState({required this.noteId, required this.dirty});
  final String noteId;
  final ValueListenable<bool> dirty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final persistence = ref.watch(persistenceProvider);
    final locked = ref.watch(noteProvider(noteId).select((n) => n?.isLocked));
    return ListenableBuilder(
      listenable: Listenable.merge([persistence, dirty]),
      builder: (context, _) {
        final key = 'note:$noteId';
        final (IconData icon, Color color, String label) state =
            persistence.hasFailed(key)
            ? (LucideIcons.circleAlert, p.danger, context.tr('Not saved'))
            : persistence.isPending(key)
            ? (LucideIcons.refreshCw, p.textFaint, context.tr('Saving\u2026'))
            : dirty.value
            ? (Icons.circle, p.warning, context.tr('Unsaved changes'))
            : (LucideIcons.check, p.textFaint, context.tr('Saved'));
        final content = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (locked == true) ...[
              Icon(LucideIcons.lock, size: 12, color: p.textFaint),
              const SizedBox(width: Sp.xs),
            ],
            Icon(
              state.$1,
              size: state.$1 == Icons.circle ? 8 : 13,
              color: state.$2,
            ),
            const SizedBox(width: Sp.xs),
            Text(
              state.$3,
              style: TextStyle(color: state.$2, fontSize: Fs.caption),
            ),
          ],
        );
        if (!persistence.hasFailed(key)) {
          return Semantics(liveRegion: true, child: content);
        }
        return Tooltip(
          message: context.tr('Retry saving'),
          child: InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            borderRadius: BorderRadius.circular(Rad.sm),
            onTap: () async {
              try {
                await persistence.flush();
              } catch (_) {
                // The status stays "Not saved" and the error banner explains.
              }
            },
            child: content,
          ),
        );
      },
    );
  }
}
