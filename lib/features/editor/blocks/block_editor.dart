import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide RichText;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../../../application/shortcuts.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/util/ids.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/app_menu_item.dart';
import '../../../core/widgets/kit/cascade_menu.dart';
import '../../../core/widgets/kit/pressable.dart';
import '../../../core/widgets/kit/text_menu.dart';
import '../../../core/widgets/kit/toggles.dart';
import '../../../domain/languages.dart';
import '../../../domain/markdown_callout.dart';
import '../../../domain/markdown_extras.dart';
import '../../../domain/markdown_utils.dart';
import '../../../domain/note_tasks.dart' show TaskMeta;
import '../../../domain/visual_block.dart';
import '../../dialogs/dialogs.dart';
import '../../dialogs/task_meta.dart';
import '../markdown_commands.dart';
import '../note_column.dart';
import '../note_tools.dart';
import '../preview/callout_view.dart';
import '../preview/markdown_extras_view.dart';
import '../preview/markdown_render.dart';
import '../table_commands.dart';
import '../code_block_header.dart';
import '../find_pattern.dart';
import 'block_model.dart';
import 'rich_text_controller.dart';

export 'block_model.dart' show BlockType, MarkType;

part 'block_keyboard.dart';
part 'block_rows.dart';
part 'block_row.dart';
part 'block_dialogs.dart';
part 'block_suggestions.dart';
part 'block_search.dart';
part 'block_context_menu.dart';
part 'block_note_tools.dart';
part 'block_span.dart';

/// What a closed editor leaves for the next editor of the same document.
typedef _Session = ({
  String text,
  List<_Snapshot> undo,
  List<_Snapshot> redo,
  int? block,
  _Cell? cell,
  TextSelection? selection,
  double? offset,
});

/// Recently closed editors, oldest first.
final _sessions = <String, _Session>{};
const _maxSessions = 12;

/// A note offered by wiki-link completion.
typedef CompletionNote = ({String id, String title, String place});

typedef _Cell = (int, int);
typedef _FieldKey = (String, _Cell?);
typedef _Snapshot = ({
  List<Block> blocks,
  String? focused,
  _Cell? cell,
  TextSelection? selection,
  List<String> selected,
});

class BlockTarget {
  const BlockTarget(
    this.controller,
    this.focusNode,
    this.type, {
    this.table = false,
  });

  final RichTextController controller;
  final FocusNode focusNode;
  final BlockType type;
  final bool table;
}

class BlockEditorHandle extends ValueNotifier<BlockTarget?> {
  BlockEditorHandle() : super(null);

  BlockEditorState? _editor;
  final _documentChanges = ValueNotifier(0);
  Listenable get documentChanges => _documentChanges;
  Object? _publishedState;
  BlockTarget? get target => _editor?._target;
  BlockType? get blockType {
    final editor = _editor;
    if (editor == null) return null;
    if (editor._selected.length == 1) {
      return editor._block(editor._selected.single)?.type;
    }
    return editor._activeBlock?.type;
  }

  bool get canUndo => _editor?._undo.isNotEmpty ?? false;
  bool get canRedo => _editor?._redo.isNotEmpty ?? false;
  bool canTableAction(TableOp op) => _editor?._canEditTable(op) ?? false;
  VoidCallback? tableActionCallback(TableOp op) =>
      canTableAction(op) ? () => tableAction(op) : null;
  TextSelection assetSelection({bool replaceEmpty = false}) =>
      _editor?._assetSelection(replaceEmpty: replaceEmpty) ??
      const TextSelection.collapsed(offset: -1);

  void undo() => _editor?._restore(redo: false);
  void redo() => _editor?._restore(redo: true);
  void tableAction(TableOp op) => _editor?._editTable(op);
  void convert(BlockType type) => _editor?._convertActive(type);
  void pickBlockType(BlockType type) =>
      _editor?._convertActive(type, preserveText: true);
  void cycleHeading() => convert(switch (target?.type) {
    BlockType.heading1 => BlockType.heading2,
    BlockType.heading2 => BlockType.heading3,
    _ => BlockType.heading1,
  });
  void toggleTask() => _editor?._toggleActiveTask();
  void mark(MarkType type) => _editor?._mark(type);
  void link() => _editor?._editLink();
  void callout(CalloutHeader header, String placeholder) =>
      _editor?._insertCallout(header, placeholder);
  void inlineMath() => _editor?._insertInlineMath();
  void mathBlock() => _editor?._insertMathBlock();
  void footnote() => _editor?._insertFootnote();
  void noteLinks(List<(String, String)> notes) =>
      _editor?._insertNoteLinks(notes);
  void insertText(String text) => _editor?._insertText(RichText(text));
  void clearFormatting() => _editor?._clearFormatting();
  void indentList({bool outdent = false}) => _editor?._indentList(outdent);
  bool get canIndentList {
    final editor = _editor;
    if (editor != null && editor._selected.length > 1) {
      return editor._blocks.any(
        (block) => editor._selected.contains(block.id) && block.type.canIndent,
      );
    }
    return blockType?.isList ?? false;
  }

  bool markActive(MarkType type) => target?.controller.hasMark(type) ?? false;
  void insertBlock(String source, {bool activate = true}) =>
      _editor?._insertBlocks(parseBlocks(source), activate: activate);
  void paste(String source) => _editor?._pasteText(source);
  void jumpTo(TextRange range, {bool requestFocus = true}) =>
      _editor?._jumpTo(range, requestFocus: requestFocus);
  int? headingAboveViewportGuide(List<Heading> headings) =>
      _editor?._headingAboveViewportGuide(headings);
  void jumpToHeading(int line) => _editor?._jumpToHeading(line);
  void clearSearch() => _editor?._clearFind();
  List<BlockSearchMatch> find(
    String query, {
    FindOptions options = plainFind,
  }) => _editor?._find(query, options) ?? [];
  void navigateFind(BlockSearchMatch match) => _editor?._navigateFind(match);
  void replaceFind(Iterable<BlockSearchMatch> matches, String replacement) =>
      _editor?._replaceFind(matches, replacement);
  void focusBody() => _editor?._focusBody();
  void reload() => _editor?._reload(force: true);
  void flush({bool notify = true}) => _editor?._flushDocument(notify: notify);

  void _publish() {
    final next = target;
    final active = next?.controller;
    final signature = (
      active,
      blockType,
      next?.table,
      canUndo,
      canRedo,
      canTableAction(TableOp.deleteRow),
      canTableAction(TableOp.deleteColumn),
      MarkType.values.fold(
        0,
        (mask, type) =>
            active?.hasMark(type) == true ? mask | (1 << type.index) : mask,
      ),
    );
    if (signature == _publishedState) return;
    _publishedState = signature;
    if (next == null && value == null) {
      notifyListeners();
    } else {
      value = next;
    }
  }

  @override
  void dispose() {
    _documentChanges.dispose();
    super.dispose();
  }
}

class BlockEditor extends StatefulWidget {
  const BlockEditor({
    super.key,
    required this.controller,
    required this.handle,
    required this.renderer,
    required this.readOnly,
    required this.fontSize,
    required this.onChanged,
    required this.scrollController,
    this.onPendingChange,
    this.header,
    this.onRunAtCursor,
    this.runnerBusy = false,
    this.onInsertImage,
    this.menuActions,
    this.onPaste,
    this.completionNoteTitles,
    this.completionNotes,
    this.onCreateWikiNote,
    this.shortcuts = const {},
    this.sessionKey,
    this.onExitTop,
  });

  final TextEditingController controller;

  /// Scrolls with the document above the first block (cover, title…).
  final Widget? header;
  final BlockEditorHandle handle;
  final MarkdownRenderer renderer;
  final bool readOnly;
  final double fontSize;
  final VoidCallback onChanged;
  final VoidCallback? onPendingChange;
  final AutoScrollController scrollController;
  final VoidCallback? onRunAtCursor;
  final bool runnerBusy;
  final void Function([bool Function()? prepare])? onInsertImage;
  final BlockMenuActions? menuActions;
  final Future<void> Function()? onPaste;
  final Iterable<String> Function()? completionNoteTitles;

  /// Notes offered by `[[` completion, with the place each one lives in.
  /// Used instead of [completionNoteTitles] so notes that share a title can
  /// be told apart and linked by id.
  final Iterable<CompletionNote> Function()? completionNotes;
  final ValueChanged<String>? onCreateWikiNote;
  final Map<AppShortcut, KeyCombo> shortcuts;

  /// Identifies the document (a note id). When an editor for the same key
  /// opens again on unchanged text, after a tab switch or a trip to another
  /// view, it gets back its undo history, scroll position and caret.
  final String? sessionKey;

  /// Up arrow on the first line of the first block; the note editor moves
  /// the caret to the title.
  final VoidCallback? onExitTop;

  @override
  State<BlockEditor> createState() => BlockEditorState();
}

class _BlockField {
  _BlockField(this.controller, this.focus);
  final RichTextController controller;
  final FocusNode focus;
  final key = GlobalKey();

  RenderEditable? get editable {
    RenderEditable? result;
    void visit(RenderObject node) {
      if (node is RenderEditable) {
        result = node;
      } else if (result == null) {
        node.visitChildren(visit);
      }
    }

    if (key.currentContext?.findRenderObject() case final root?) visit(root);
    return result;
  }

  final layer = LayerLink();

  void dispose() {
    focus.dispose();
    controller.dispose();
  }
}

class BlockEditorState extends State<BlockEditor> {
  final _scope = FocusNode(debugLabel: 'Block document');
  final _fields = <_FieldKey, _BlockField>{};
  final _undo = <_Snapshot>[];
  final _redo = <_Snapshot>[];
  final _clock = Stopwatch()..start();
  final _suggestions = _Suggestions();
  final _selected = <String>{};
  final _wrapDisabled = <String>{};
  final _rowKeys = <String, GlobalKey>{};
  final _positions = <SerializedBlock>[];
  final _findRanges = <_FieldKey, List<TextRange>>{};
  final _indexes = <String, int>{};
  final _numbers = <String, String>{};
  final _selectionChanges = ValueNotifier(0);

  late List<Block> _blocks;
  late String _bodyText;
  String? _footnoteSource;
  List<Footnote> _footnotes = const [];
  Timer? _writeTimer;
  _FieldKey? _active;
  _BlockField? _emptySelectAllField;
  _FieldKey? _lastTyped;
  _FieldKey? _searchField;
  TextRange? _searchRange;
  int _lastEdit = -1000;
  int _focusRequest = 0;
  bool _writing = false;
  bool _loading = false;
  bool _publishScheduled = false;
  String? _selectionAnchor;
  _Span? _span;
  bool _resizingImage = false;
  String? _pointerStart;
  Offset? _pointerOrigin;
  int? _pointerOffset;

  Block? _block(String id) => switch (_indexes[id]) {
    final int index => _blocks[index],
    null => null,
  };
  Block? get _activeBlock => _active == null ? null : _block(_active!.$1);
  _BlockField? get _activeField => _fields[_active];
  List<Footnote> get _documentFootnotes {
    if (_footnoteSource != _bodyText) {
      _footnoteSource = _bodyText;
      _footnotes = prepareMarkdown(
        _bodyText.replaceAll('\r\n', '\n'),
      ).footnotes;
    }
    return _footnotes;
  }

  BlockTarget? get _target {
    final field = _activeField;
    final block = _activeBlock;
    if (field == null || block == null || widget.readOnly) return null;
    return BlockTarget(
      field.controller,
      field.focus,
      block.type,
      table: _active!.$2 != null,
    );
  }

  @override
  void initState() {
    super.initState();
    _bodyText = widget.controller.text;
    _blocks = parseBlocks(_bodyText);
    _indexBlocks();
    serializeBlocks(_blocks, positions: _positions);
    widget.controller.addListener(_bodyChanged);
    widget.handle._editor = this;
    _resumeSession();
  }

  void _resumeSession() {
    final key = widget.sessionKey;
    final session = key == null ? null : _sessions.remove(key);
    // Text edited elsewhere in the meantime makes the history unsafe.
    if (session == null || session.text != _bodyText) return;
    _undo.addAll(session.undo);
    _redo.addAll(session.redo);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scroll = widget.scrollController;
      if (session.offset case final offset? when scroll.hasClients) {
        scroll.jumpTo(offset.clamp(0, scroll.position.maxScrollExtent));
      }
      // Only take the caret back when nothing else is being typed in.
      final focused = FocusManager.instance.primaryFocus?.context;
      final typing =
          focused?.findAncestorStateOfType<EditableTextState>() != null;
      if (session.block case final index?
          when !typing && !widget.readOnly && index < _blocks.length) {
        _focusBlock(
          _blocks[index].id,
          cell: session.cell,
          selection: session.selection,
        );
      }
      _publish();
    });
  }

  /// The scroll offset when the editor left the tree. The list below has
  /// already let go of the controller by the time [dispose] runs.
  double? _closingOffset;
  _FieldKey? _closingActive;
  TextSelection? _closingSelection;

  @override
  void deactivate() {
    final scroll = widget.scrollController;
    _closingOffset = scroll.hasClients ? scroll.offset : null;
    _closingActive = _active;
    _closingSelection = _activeField?.controller.selection;
    super.deactivate();
  }

  void _saveSession() {
    final key = widget.sessionKey;
    if (key == null) return;
    final active = _closingActive ?? _active;
    _sessions.remove(key);
    _sessions[key] = (
      text: _bodyText,
      undo: List.of(_undo),
      redo: List.of(_redo),
      block: active == null ? null : _indexes[active.$1],
      cell: active?.$2,
      selection: _closingSelection ?? _activeField?.controller.selection,
      offset: _closingOffset,
    );
    while (_sessions.length > _maxSessions) {
      _sessions.remove(_sessions.keys.first);
    }
  }

  @override
  void didUpdateWidget(BlockEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_bodyChanged);
      widget.controller.addListener(_bodyChanged);
      _reload(rebuild: false);
    }
    if (oldWidget.handle != widget.handle) {
      oldWidget.handle._editor = null;
      widget.handle._editor = this;
      _publish();
    }
    if (widget.readOnly && !oldWidget.readOnly) {
      _activeField?.focus.unfocus();
      _active = null;
      _clearSelection();
      _publish();
    }
  }

  @override
  void dispose() {
    _writeTimer?.cancel();
    widget.controller.removeListener(_bodyChanged);
    _flushDocument(notify: false);
    _saveSession();
    if (identical(widget.handle._editor, this)) widget.handle._editor = null;
    _suggestions.dispose();
    for (final field in _fields.values) {
      field.dispose();
    }
    _scope.dispose();
    _selectionChanges.dispose();
    super.dispose();
  }

  void _publish() {
    if (_publishScheduled) return;
    _publishScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _publishScheduled = false;
      if (mounted) widget.handle._publish();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _indexBlocks() {
    _indexes.clear();
    _numbers.clear();
    final numbers = <int, int>{};
    for (final (i, block) in _blocks.indexed) {
      _indexes[block.id] = i;
      if (!block.type.isList) numbers.clear();
      numbers.removeWhere((level, _) => level > block.indent);
      if (block.type == BlockType.numbered) {
        final n = numbers.update(
          block.indent,
          (value) => value + 1,
          ifAbsent: () => 1,
        );
        _numbers[block.id] = '$n.';
      } else if (block.type.isList) {
        numbers.remove(block.indent);
      }
    }
  }

  RichText _content(Block block, _Cell? cell) {
    if (cell == null) return block.text;
    return block.table!.rows[cell.$1][cell.$2];
  }

  _BlockField _field(Block block, [_Cell? cell]) {
    final key = (block.id, cell);
    return _fields.putIfAbsent(key, () {
      final focus = FocusNode(
        canRequestFocus: !widget.readOnly,
        skipTraversal: widget.readOnly,
      );
      final controller = RichTextController(
        _content(block, cell),
        codeLanguage: block.type == BlockType.html
            ? 'html'
            : block.type.isCodeLike
            ? block.language
            : null,
        onEdit: (previous, selection, {literal, typing = false}) =>
            _textChanged(
              key,
              previous,
              selection,
              literal: literal,
              typing: typing,
            ),
      );
      controller.selection = const TextSelection.collapsed(offset: 0);
      final field = _BlockField(controller, focus);
      focus.addListener(() {
        if (!focus.hasFocus && _emptySelectAllField == field) {
          _emptySelectAllField = null;
        }
        if (!focus.hasFocus || widget.readOnly || _block(key.$1) == null) {
          return;
        }
        if (_active != key) _suggestions.close();
        _active = key;
        _lastTyped = null;
        _syncBodySelection();
        _publish();
      });
      var selection = controller.selection;
      var text = controller.text;
      controller.addListener(() {
        if (_loading || _active != key || !focus.hasFocus) return;
        if (selection != controller.selection || text != controller.text) {
          _emptySelectAllField = null;
          final selectionOnly = text == controller.text;
          selection = controller.selection;
          text = controller.text;
          if (selectionOnly) _syncBodySelection();
        }
        _publish();
      });
      if (_searchField == key) controller.searchMatch = _searchRange;
      controller.setSearchRanges(_findRanges[key] ?? []);
      controller.setSpan(_spanRangeOf(key));
      return field;
    });
  }

  void _refreshFields() {
    _loading = true;
    final removed = <_BlockField>[];
    _fields.removeWhere((key, field) {
      final block = _block(key.$1);
      final cell = key.$2;
      final valid =
          block != null &&
          (cell == null
              ? block.type.hasText
              : block.type == BlockType.table &&
                    cell.$1 < block.table!.rows.length &&
                    cell.$2 < block.table!.aligns.length);
      if (!valid) {
        removed.add(field);
        return true;
      }
      field.controller.codeLanguage = block.type == BlockType.html
          ? 'html'
          : block.type.isCodeLike
          ? block.language
          : null;
      field.controller.load(_content(block, cell));
      return false;
    });
    _rowKeys.removeWhere((id, _) => !_indexes.containsKey(id));
    _loading = false;
    if (removed.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final field in removed) {
          field.dispose();
        }
      });
    }
  }

  void _reload({
    bool rebuild = true,
    bool resetHistory = true,
    bool force = false,
  }) {
    _writeTimer?.cancel();
    _writeTimer = null;
    final source = widget.controller.text;
    if (source == _bodyText && rebuild && !force) return;
    final previous = _blocks;
    final oldIndex = _active == null ? null : _indexes[_active!.$1];
    final blocks = parseBlocks(source);
    final available = <String?, List<Block>>{};
    for (final block in previous.reversed) {
      final source = _position(block.id)?.source ?? serializeBlock(block);
      available.putIfAbsent(source, () => []).add(block);
    }
    final matched = <String>{};
    final identities = <int, String>{};
    for (final (i, block) in blocks.indexed) {
      final candidates = available[block.source];
      if (candidates != null && candidates.isNotEmpty) {
        final id = candidates.removeLast().id;
        identities[i] = id;
        matched.add(id);
      }
    }
    if (oldIndex != null &&
        oldIndex < blocks.length &&
        !identities.containsKey(oldIndex) &&
        !matched.contains(previous[oldIndex].id)) {
      identities[oldIndex] = previous[oldIndex].id;
    }
    _blocks = [
      for (final (i, block) in blocks.indexed)
        identities[i] == null
            ? block
            : block.copy(id: identities[i], dirty: false),
    ];
    _bodyText = source;
    if (resetHistory) {
      _undo.clear();
      _redo.clear();
    }
    _lastTyped = null;
    _suggestions.close();
    _clearSearch();
    _clearSelection();
    _indexBlocks();
    _positions.clear();
    serializeBlocks(_blocks, positions: _positions);
    _refreshFields();
    if (_activeField == null) _active = null;
    if (rebuild) setState(() {});
    _publish();
    widget.handle._documentChanges.value++;
  }

  void _bodyChanged() {
    if (_writing || widget.controller.text == _bodyText) return;
    _remember();
    _reload(resetHistory: false);
  }

  _Snapshot get _snapshot => (
    blocks: List.of(_blocks),
    focused: _active?.$1,
    cell: _active?.$2,
    selection: _activeField?.controller.selection,
    selected: _selected.toList(),
  );

  void _remember({
    _FieldKey? typing,
    TextSelection? previousSelection,
    Block? literal,
    TextSelection? literalSelection,
  }) {
    final now = _clock.elapsedMilliseconds;
    if (typing == null || typing != _lastTyped || now - _lastEdit > 600) {
      final snapshot = _snapshot;
      _undo.add((
        blocks: snapshot.blocks,
        focused: snapshot.focused,
        cell: snapshot.cell,
        selection: previousSelection ?? snapshot.selection,
        selected: snapshot.selected,
      ));
    }
    if (literal != null) {
      final snapshot = _snapshot;
      snapshot.blocks[_indexes[literal.id]!] = literal;
      _undo.add((
        blocks: snapshot.blocks,
        focused: literal.id,
        cell: snapshot.cell,
        selection: literalSelection,
        selected: const [],
      ));
    }
    while (_undo.length > 80) {
      _undo.removeAt(0);
    }
    _redo.clear();
    _lastTyped = typing;
    _lastEdit = now;
  }

  void _restore({required bool redo}) {
    if (widget.readOnly) return;
    final from = redo ? _redo : _undo;
    if (from.isEmpty) return;
    (redo ? _undo : _redo).add(_snapshot);
    final restored = from.removeLast();
    _lastTyped = null;
    _suggestions.close();
    _clearSelection();
    _blocks = List.of(restored.blocks);
    _structureChanged();
    if (restored.selected.isNotEmpty) {
      _selectRange(restored.selected.first, restored.selected.last);
    } else if (restored.focused case final id?) {
      _focusBlock(id, cell: restored.cell, selection: restored.selection);
    }
  }

  void _documentChanged() {
    final firstPending = _writeTimer == null;
    _writeTimer?.cancel();
    _writeTimer = Timer(const Duration(milliseconds: 150), _flushDocument);
    if (firstPending) widget.onPendingChange?.call();
    _publish();
  }

  void _flushDocument({bool notify = true}) {
    if (_writeTimer == null) return;
    _writeTimer?.cancel();
    _writeTimer = null;
    _positions.clear();
    final markdown = serializeBlocks(_blocks, positions: _positions);
    final changed = markdown != _bodyText;
    _bodyText = markdown;
    _writing = true;
    if (changed) widget.controller.text = markdown;
    _syncBodySelection();
    _writing = false;
    if (notify && changed) {
      widget.handle._documentChanges.value++;
      widget.onChanged();
    }
  }

  SerializedBlock? _position(String id) {
    final i = _indexes[id];
    if (i == null || i >= _positions.length || _positions[i].block.id != id) {
      return null;
    }
    return _positions[i];
  }

  TextSelection _assetSelection({required bool replaceEmpty}) {
    _flushDocument();
    final position = _active == null ? null : _position(_active!.$1);
    if (position == null) return const TextSelection.collapsed(offset: -1);
    final replace =
        replaceEmpty &&
        position.block.type == BlockType.paragraph &&
        position.block.text.text.isEmpty;
    return TextSelection(
      baseOffset: replace ? position.start : position.end,
      extentOffset: position.end,
    );
  }

  void _syncBodySelection() {
    if (_writeTimer != null || _searchField != null) return;
    final current = _active;
    final controller = _activeField?.controller;
    if (current == null ||
        controller == null ||
        !controller.selection.isValid) {
      return;
    }
    final position = _position(current.$1);
    if (position == null) return;
    final source = position.source;
    var base = position.start;
    if (current.$2 case final cell?) {
      base += MarkdownTable.sourceCellOffset(source, cell.$1, cell.$2);
    } else {
      base += _contentOffset(position.block, source);
    }

    int offset(int plain) {
      if (position.block.type.isCodeLike) {
        final length =
            controller.text.substring(0, plain).split('\n').length - 1;
        final prefix = source.substring(base - position.start);
        final extra = RegExp(r'\r\n').allMatches(prefix).take(length).length;
        return (base + plain + extra).clamp(position.start, position.end);
      }
      final encoded = serializeInline(controller.rich.slice(0, plain));
      final found = source.indexOf(encoded, base - position.start);
      if (encoded.isNotEmpty && found >= 0) {
        return position.start + found + encoded.length;
      }
      return (base + plain).clamp(position.start, position.end);
    }

    final selection = TextSelection(
      baseOffset: offset(controller.selection.baseOffset),
      extentOffset: offset(controller.selection.extentOffset),
    );
    if (widget.controller.selection != selection) {
      widget.controller.selection = selection;
    }
  }

  int _contentOffset(Block block, String source) {
    if (block.type == BlockType.code) return source.indexOf('\n') + 1;
    final marker = switch (block.type) {
      BlockType.heading1 ||
      BlockType.heading2 ||
      BlockType.heading3 ||
      BlockType.heading4 ||
      BlockType.heading5 ||
      BlockType.heading6 => RegExp(r'^ {0,3}#+[ \t]+'),
      BlockType.bulleted ||
      BlockType.numbered => RegExp(r'^\s*(?:[-*+]|\d+[.)])[ \t]+'),
      BlockType.todo => RegExp(r'^\s*(?:[-*+]|\d+[.)])[ \t]+\[[ xX]\][ \t]+'),
      BlockType.quote => RegExp(r'^ {0,3}>[ \t]?'),
      _ => null,
    };
    return marker?.firstMatch(source)?.end ?? 0;
  }

  void _clearSearch() {
    final old = _fields[_searchField]?.controller;
    _searchField = null;
    _searchRange = null;
    if (old != null) {
      old.searchMatch = null;
      old.load(old.rich, selection: old.selection);
    }
  }

  void _jumpTo(TextRange range, {required bool requestFocus}) {
    if (!range.isValid || range.end > _bodyText.length || _positions.isEmpty) {
      return;
    }
    final position = _positions.lastWhere(
      (p) => p.start <= range.start,
      orElse: () => _positions.first,
    );
    final block = _block(position.block.id);
    if (block == null) return;
    _Cell? cell;
    if (block.type == BlockType.table) {
      final table = MarkdownTable.fromSlice(
        position.source,
        offset: range.start - position.start,
      );
      if (table != null) cell = (table.row, table.column);
    }
    final rich = block.type.hasText || cell != null
        ? _content(block, cell)
        : null;
    var start = 0;
    var end = 0;
    if (rich != null && !range.isCollapsed) {
      final needle = _bodyText.substring(range.start, range.end);
      final encoded = parseInline(needle).text;
      final approximate =
          range.start - position.start - _contentOffset(block, position.source);
      var distance = 1 << 30;
      for (final match in RegExp(
        RegExp.escape(encoded),
        caseSensitive: false,
      ).allMatches(rich.text)) {
        final d = (approximate - match.start).abs();
        if (d < distance) {
          start = match.start;
          end = match.end;
          distance = d;
        }
      }
    } else if (rich != null && cell == null) {
      // A caret (such as a template's {{cursor}}) lands after the visible
      // text that precedes it in the source, not at the block start.
      final contentStart =
          position.start + _contentOffset(block, position.source);
      if (range.start > contentStart) {
        final prefix = _bodyText.substring(contentStart, range.start);
        start = end =
            (block.type.isCodeLike
                    ? prefix.replaceAll('\r\n', '\n').length
                    : parseInline(prefix).text.length)
                .clamp(0, rich.text.length);
      }
    }
    if (requestFocus) {
      _clearSearch();
      _focusBlock(
        block.id,
        cell: cell,
        selection: TextSelection(baseOffset: start, extentOffset: end),
      );
    } else {
      _clearSearch();
      _searchField = (block.id, cell);
      _searchRange = TextRange(start: start, end: end);
      if (_fields[_searchField]?.controller case final controller?) {
        controller.searchMatch = _searchRange;
        controller.load(controller.rich, selection: controller.selection);
      }
      _reveal(block.id);
    }
  }

  int? _headingAboveViewportGuide(List<Heading> headings) {
    final scroll = widget.scrollController;
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) {
      return null;
    }
    final guide = scroll.position.viewportDimension / 3;
    int? first;
    int? lastAbove;
    for (final entry in scroll.tagMap.entries) {
      final box = entry.value.context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) continue;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport is! RenderBox) continue;
      final viewportBox = viewport as RenderBox;
      if (!viewportBox.hasSize) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
      if (first == null || entry.key < first) first = entry.key;
      if (top <= guide && (lastAbove == null || entry.key > lastAbove)) {
        lastAbove = entry.key;
      }
    }
    if (first == null) return null;
    final index = lastAbove ?? first - 1;
    if (index < 0 || index >= _positions.length) return null;
    final line = _positions[index].line;
    return headings.where((heading) => heading.line <= line).lastOrNull?.line;
  }

  Future<void> _jumpToHeading(int line) async {
    final scroll = widget.scrollController;
    if (!scroll.hasClients || scroll.isAutoScrolling) return;
    final index = _positions.lastIndexWhere(
      (position) => position.line <= line,
    );
    if (index < 0) return;
    // Outline clicks jump straight there: an animated glide through a long
    // note takes seconds, because rows far away are only measured as the
    // scroll reaches them.
    await scroll.scrollToIndex(
      index,
      preferPosition: AutoScrollPosition.begin,
      duration: const Duration(milliseconds: 1),
    );
  }

  Future<void> _reveal(String id) async {
    final index = _indexes[id];
    if (index == null || !widget.scrollController.hasClients) return;
    final row = _rowKeys[id]?.currentContext;
    if (row != null) {
      await Scrollable.ensureVisible(
        row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    } else {
      await widget.scrollController.scrollToIndex(
        index,
        preferPosition: AutoScrollPosition.middle,
      );
    }
  }

  void _focusBody() {
    final id = _active?.$1 ?? _blocks.first.id;
    _focusBlock(id, cell: _active?.$2);
  }

  void _focusBlock(
    String id, {
    _Cell? cell,
    TextSelection? selection,
    double? caretX,
    bool lastLine = false,
  }) {
    if (widget.readOnly) return;
    final block = _block(id);
    if (block == null) return;
    if (!block.type.hasText && block.type != BlockType.table) {
      _selectOnly(id);
      unawaited(_reveal(id));
      return;
    }
    _clearSpan();
    final address = (id, block.type == BlockType.table ? cell ?? (0, 0) : null);
    final field = _field(block, address.$2);
    final request = ++_focusRequest;
    _active = address;
    _clearSelection();
    _suggestions.close();
    void requestFocus() {
      if (!mounted ||
          request != _focusRequest ||
          !identical(_fields[address], field)) {
        return;
      }
      var next = selection;
      final edit = field.editable;
      if (caretX != null && edit != null && edit.hasSize) {
        final line = edit.getLocalRectForCaret(
          TextPosition(offset: lastLine ? field.controller.text.length : 0),
        );
        final global = edit.localToGlobal(Offset(0, line.center.dy));
        final pos = edit.getPositionForPoint(Offset(caretX, global.dy));
        next = TextSelection.collapsed(offset: pos.offset);
      }
      if (next != null) {
        final length = field.controller.text.length;
        field.controller.selection = TextSelection(
          baseOffset: next.baseOffset.clamp(0, length),
          extentOffset: next.extentOffset.clamp(0, length),
        );
      }
      field.focus.requestFocus();
      _syncBodySelection();
      _publish();
    }

    if (field.focus.context != null && caretX == null) {
      requestFocus();
      unawaited(_reveal(id));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || request != _focusRequest) return;
        await _reveal(id);
        if (field.focus.context != null) {
          requestFocus();
        } else if (mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) => requestFocus());
        }
      });
    }
  }

  Block _withText(Block block, _Cell? cell, RichText rich) {
    if (cell == null) return block.copy(text: rich);
    final table = block.table!;
    return block.copy(
      table: TableData([
        for (final (row, values) in table.rows.indexed)
          row == cell.$1 ? (List.of(values)..[cell.$2] = rich) : values,
      ], table.aligns),
    );
  }

  void _textChanged(
    _FieldKey address,
    RichText previous,
    TextSelection selection, {
    required RichText? literal,
    required bool typing,
  }) {
    if (_loading || widget.readOnly) return;
    final block = _block(address.$1);
    final field = _fields[address];
    if (block == null || field == null) return;
    final index = _indexes[block.id]!;
    final rich = field.controller.rich;
    final shortcut =
        address.$2 == null &&
            block.type == BlockType.paragraph &&
            field.controller.value.composing.isCollapsed
        ? _blockShortcut(rich.text)
        : null;
    final next = shortcut == null
        ? _withText(block, address.$2, rich)
        : block.copy(
            type: shortcut.$1,
            checked: shortcut.$2,
            language: shortcut.$3,
            text: RichText(''),
          );
    final undoLiteral = literal == null
        ? (shortcut == null ? null : _withText(block, address.$2, rich))
        : _withText(block, address.$2, literal);
    _remember(
      typing: typing && shortcut == null ? address : null,
      previousSelection: selection,
      literal: undoLiteral,
      literalSelection: undoLiteral == null
          ? null
          : TextSelection.collapsed(
              offset:
                  field.controller.selection.extentOffset +
                  _content(undoLiteral, address.$2).text.length -
                  rich.text.length,
            ),
    );
    _blocks[index] = next;
    _clearSearch();
    if (shortcut != null) {
      _structureChanged();
      _focusBlock(
        block.id,
        selection: const TextSelection.collapsed(offset: 0),
      );
    } else {
      _documentChanged();
      if (field.focus.hasFocus &&
          address.$2 == null &&
          !block.type.isCodeLike) {
        _updateSuggestions(field);
      }
    }
  }

  /// A duplicated or pasted task needs an id of its own: reminders and the
  /// task list tell tasks apart by it.
  void _renewTaskIds() {
    final seen = <String>{};
    for (var i = 0; i < _blocks.length; i++) {
      final block = _blocks[i];
      if (block.type != BlockType.todo || block.task.isEmpty) continue;
      final meta = TaskMeta.parse(block.task);
      if (meta == null || seen.add(meta.id)) continue;
      _blocks[i] = block.copy(task: meta.withId(newId()).comment);
    }
  }

  void _changeTaskMeta(Block block, TaskMeta meta) {
    final current = _block(block.id);
    if (widget.readOnly || current == null) return;
    _replaceBlock(current.copy(task: meta.comment));
  }

  void _structureChanged() {
    _renewTaskIds();
    _indexBlocks();
    _refreshFields();
    setState(() {});
    _documentChanged();
  }

  void _replaceBlock(Block block) {
    _remember();
    _blocks[_indexes[block.id]!] = block;
    _structureChanged();
  }

  void _convertActive(BlockType type, {bool preserveText = false}) {
    if (widget.readOnly) return;
    // Text types apply to every selected block at once, in one undo step.
    // Code, tables, dividers and images still act on a single block.
    if (_selected.length > 1 && type.hasText && !type.isCodeLike) {
      _remember();
      for (final block in _blocks.toList()) {
        if (!_selected.contains(block.id) ||
            block.type == type ||
            !block.type.hasText ||
            block.type.isCodeLike) {
          continue;
        }
        _blocks[_indexes[block.id]!] = block.copy(
          type: type,
          indent: type.canIndent ? block.indent : 0,
          checked: false,
        );
      }
      // Adjacent items of the new list stay one tight list.
      if (type.isList) {
        for (var i = 1; i < _blocks.length; i++) {
          final block = _blocks[i];
          if (block.type == type &&
              _blocks[i - 1].type == type &&
              _selected.contains(block.id) &&
              _selected.contains(_blocks[i - 1].id)) {
            _blocks[i] = block.copy(gap: '\n');
          }
        }
      }
      _structureChanged();
      return;
    }
    final block =
        _activeBlock ??
        (_selected.isEmpty ? _blocks.first : _block(_selected.first)!);
    if (preserveText &&
        block.text.text.isNotEmpty &&
        (type == BlockType.table || type == BlockType.divider)) {
      _insertBlocks([
        Block(
          type: type,
          table: type == BlockType.table ? TableData.empty() : null,
        ),
      ]);
    } else {
      _convertBlock(block, type);
    }
  }

  void _convertBlock(
    Block block,
    BlockType type, {
    RichText? text,
    String? source,
    String? language,
  }) {
    if (type == BlockType.image && source == null) {
      _focusBlock(block.id);
      widget.onInsertImage?.call();
      return;
    }
    if (type == block.type && text == null && source == null) return;
    final content =
        text ??
        (block.type == BlockType.table
            ? RichText(
                block.table!.rows
                    .map((row) => row.map((cell) => cell.text).join('\t'))
                    .join('\n'),
              )
            : block.type.hasText
            ? block.text
            : RichText(''));
    _replaceBlock(
      block.copy(
        type: type,
        indent: type.canIndent ? block.indent : 0,
        checked: false,
        language: language,
        source:
            source ?? (type == BlockType.raw ? serializeBlock(block) : null),
        text: type.isCodeLike
            ? RichText(content.text)
            : type.hasText
            ? content
            : RichText(''),
        table: type == BlockType.table ? TableData.empty() : null,
      ),
    );
    _focusBlock(block.id);
  }

  void _toggleActiveTask() {
    if (widget.readOnly) return;
    final block = _activeBlock ?? _blocks.first;
    if (block.type == BlockType.todo) {
      _toggleBlockTask(block);
      _focusBlock(block.id);
    } else {
      _convertBlock(block, BlockType.todo);
    }
  }

  void _toggleBlockTask(Block block) {
    final current = _block(block.id);
    if (widget.readOnly || current == null) return;
    final toggle = widget.renderer.onToggleTask;
    if (toggle != null) {
      _flushDocument();
      if (_position(block.id) case final position?) {
        toggle(position.line, !current.checked);
        return;
      }
    }
    _replaceBlock(current.copy(checked: !current.checked));
  }

  void _mark(MarkType type) {
    if (widget.readOnly) return;
    if (_activeField == null) _focusBody();
    _activeField?.controller.toggleMark(type);
    _activeField?.focus.requestFocus();
  }

  void _insertBlocks(
    List<Block> blocks, {
    bool activate = true,
    TextSelection? selection,
  }) {
    if (widget.readOnly || blocks.isEmpty) return;
    _remember();
    final selectedIndex = _selected.isEmpty ? null : _indexes[_selected.last];
    final activeIndex = _active == null ? selectedIndex : _indexes[_active!.$1];
    final replaceEmpty =
        activeIndex != null &&
        _blocks[activeIndex].type == BlockType.paragraph &&
        _blocks[activeIndex].text.text.isEmpty;
    final onlyEmpty =
        _blocks.length == 1 &&
        _blocks.first.type == BlockType.paragraph &&
        _blocks.first.text.text.isEmpty;
    final at = onlyEmpty
        ? 0
        : replaceEmpty
        ? activeIndex
        : (activeIndex ?? _blocks.length - 1) + 1;
    final end = onlyEmpty || replaceEmpty ? at + 1 : at;
    final inserted = [
      for (final (i, block) in blocks.indexed)
        block.copy(gap: i == 0 ? '' : block.gap, trailing: '', dirty: false),
    ];
    final trailing = _blocks.last.trailing;
    _blocks.replaceRange(at, end, inserted);
    if (at + inserted.length == _blocks.length && trailing.isNotEmpty) {
      _blocks.last = _blocks.last.copy(
        trailing: trailing,
        dirty: _blocks.last.dirty,
      );
    }
    _clearSelection();
    _structureChanged();
    if (activate) _focusBlock(inserted.last.id, selection: selection);
  }

  void _clearSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    _selectionAnchor = null;
    _selectionChanges.value++;
  }

  void _selectOnly(String id) {
    _clearSpan();
    _active = null;
    _selectionAnchor = id;
    _selected
      ..clear()
      ..add(id);
    _scope.requestFocus();
    _suggestions.close();
    _selectionChanges.value++;
    _publish();
  }

  void _selectRange(String first, String last) {
    final a = _indexes[first];
    final b = _indexes[last];
    if (a == null || b == null) return;
    _clearSpan();
    _selectionAnchor = first;
    _selected
      ..clear()
      ..addAll(
        _blocks.sublist(a < b ? a : b, (a > b ? a : b) + 1).map((b) => b.id),
      );
    _scope.requestFocus();
    _suggestions.close();
    _selectionChanges.value++;
    _publish();
  }

  void _selectAll() => _selectRange(_blocks.first.id, _blocks.last.id);

  void _removeSelected({String? replacement}) {
    if (_selected.isEmpty) return;
    _remember();
    final index = _indexes[_selected.first]!;
    final tail = _blocks.last.trailing;
    _blocks.removeWhere((b) => _selected.contains(b.id));
    _clearSelection();
    Block? inserted;
    if (replacement != null || _blocks.isEmpty) {
      inserted = replacement == null
          ? parseBlocks('').single
          : Block(text: RichText(replacement));
      _blocks.insert(index, inserted);
    }
    if (_blocks.last.trailing != tail) {
      _blocks.last = _blocks.last.copy(
        trailing: tail,
        dirty: _blocks.last.dirty,
      );
    }
    _structureChanged();
    final block = inserted ?? _blocks[index.clamp(0, _blocks.length - 1)];
    _focusBlock(
      block.id,
      selection: TextSelection.collapsed(offset: replacement?.length ?? 0),
    );
  }

  void _move(String id, int to) {
    final from = _indexes[id];
    if (from == null) return;
    final target = (to > from ? to - 1 : to).clamp(0, _blocks.length - 1);
    if (from == target) return;
    _remember();
    final leading = _blocks.first.gap;
    final tail = _blocks.last.trailing;
    final block = _blocks.removeAt(from);
    _blocks.insert(
      target,
      block.copy(gap: '', trailing: '', moved: true, dirty: false),
    );
    if (from == 0 || target == 0) {
      _blocks.first = _blocks.first.copy(
        gap: leading,
        dirty: _blocks.first.dirty,
      );
    }
    if (_blocks.last.trailing != tail) {
      _blocks.last = _blocks.last.copy(
        trailing: tail,
        dirty: _blocks.last.dirty,
      );
    }
    _structureChanged();
  }

  void _duplicate(Block block) {
    _remember();
    final index = _indexes[block.id]! + 1;
    final copy = block.copy(
      id: Block().id,
      gap: '',
      moved: true,
      dirty: block.dirty,
    );
    _blocks.insert(index, copy);
    _structureChanged();
    _focusBlock(copy.id);
  }

  @override
  Widget build(BuildContext context) => _buildEditor(context);
}
