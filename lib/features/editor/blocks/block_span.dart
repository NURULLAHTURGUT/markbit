part of 'block_editor.dart';

/// A selection from a point in one text block to a point in another.
/// [anchor] stays put; [focus] moves with Shift+arrows or the mouse.
typedef _Span = ({
  String anchor,
  int anchorOffset,
  String focus,
  int focusOffset,
});

/// Selections that start inside one paragraph and end inside another, as in
/// a word processor: each block is its own text field, so the editor keeps
/// this selection itself, draws it, and copies, cuts, deletes or replaces it.
extension _BlockSpan on BlockEditorState {
  bool _spanEndpoint(Block? block) =>
      block != null &&
      block.type.hasText &&
      !block.type.isCodeLike &&
      block.type != BlockType.table;

  /// Start and end of [_span] in document order.
  (String, int, String, int)? get _spanOrdered {
    final span = _span;
    if (span == null) return null;
    final a = _indexes[span.anchor];
    final f = _indexes[span.focus];
    if (a == null || f == null) return null;
    return a < f || a == f && span.anchorOffset <= span.focusOffset
        ? (span.anchor, span.anchorOffset, span.focus, span.focusOffset)
        : (span.focus, span.focusOffset, span.anchor, span.anchorOffset);
  }

  /// The highlighted part of the field at [key] while a span is active.
  TextRange? _spanRangeOf(_FieldKey key) {
    final ordered = _spanOrdered;
    final index = _indexes[key.$1];
    if (ordered == null || index == null || key.$2 != null) return null;
    final (start, startOffset, end, endOffset) = ordered;
    final first = _indexes[start]!;
    final last = _indexes[end]!;
    if (index < first || index > last) return null;
    final length = _blocks[index].text.text.length;
    return TextRange(
      start: index == first ? startOffset : 0,
      end: index == last ? endOffset : length,
    );
  }

  /// Whether the block (one without its own text field) lies inside the span.
  bool _inSpan(String id) {
    final ordered = _spanOrdered;
    final index = _indexes[id];
    if (ordered == null || index == null) return false;
    return index > _indexes[ordered.$1]! && index < _indexes[ordered.$3]!;
  }

  void _setSpan(_Span? span) {
    if (span != null && span == _span) return;
    // A span that ends where it starts is an ordinary text selection.
    if (span != null && span.anchor == span.focus) {
      _span = null;
      _paintSpan();
      _focusBlock(
        span.anchor,
        selection: TextSelection(
          baseOffset: span.anchorOffset,
          extentOffset: span.focusOffset,
        ),
      );
      return;
    }
    _span = span;
    if (span != null) {
      _clearSelection();
      _active = null;
      _suggestions.close();
      _scope.requestFocus();
    }
    _paintSpan();
    _publish();
  }

  void _clearSpan() {
    if (_span == null) return;
    _span = null;
    _paintSpan();
  }

  void _paintSpan() {
    for (final entry in _fields.entries) {
      entry.value.controller.setSpan(_spanRangeOf(entry.key));
    }
    _selectionChanges.value++;
  }

  /// Starts a span from the caret's field when Shift+arrow crosses the
  /// block's edge. Returns false when the key stays inside the block.
  bool _startSpan(
    Block block,
    TextSelection selection, {
    required bool down,
    required bool vertical,
  }) {
    if (!_spanEndpoint(block) || _active?.$2 != null) return false;
    final next = _nextEndpoint(_indexes[block.id]!, down: down);
    if (next == null) return false;
    // Shift+Down reaches the end of the next block and Shift+Right its
    // start; Shift+Up and Shift+Left mirror that.
    _setSpan((
      anchor: block.id,
      anchorOffset: selection.baseOffset,
      focus: next.id,
      focusOffset: vertical == down ? next.text.text.length : 0,
    ));
    return true;
  }

  Block? _nextEndpoint(int index, {required bool down}) {
    for (
      var i = index + (down ? 1 : -1);
      i >= 0 && i < _blocks.length;
      i += down ? 1 : -1
    ) {
      if (_spanEndpoint(_blocks[i])) return _blocks[i];
    }
    return null;
  }

  /// Keys while a span is active. Everything not handled here drops it.
  KeyEventResult _spanKeys(KeyEvent event) {
    final span = _span!;
    final keyboard = HardwareKeyboard.instance;
    final mod = keyboard.isControlPressed || keyboard.isMetaPressed;
    final shift = keyboard.isShiftPressed;
    final key = event.logicalKey;
    const handled = KeyEventResult.handled;
    final focusBlock = _block(span.focus);
    if (focusBlock == null) {
      _clearSpan();
      return KeyEventResult.ignored;
    }
    final length = focusBlock.text.text.length;
    if (shift && !mod) {
      final index = _indexes[span.focus]!;
      _Span? next;
      switch (key) {
        case LogicalKeyboardKey.arrowRight:
          next = span.focusOffset < length
              ? (
                  anchor: span.anchor,
                  anchorOffset: span.anchorOffset,
                  focus: span.focus,
                  focusOffset: span.focusOffset + 1,
                )
              : _spanStep(span, index, down: true, toEnd: false);
        case LogicalKeyboardKey.arrowLeft:
          next = span.focusOffset > 0
              ? (
                  anchor: span.anchor,
                  anchorOffset: span.anchorOffset,
                  focus: span.focus,
                  focusOffset: span.focusOffset - 1,
                )
              : _spanStep(span, index, down: false, toEnd: true);
        case LogicalKeyboardKey.arrowDown:
          next = span.focusOffset < length
              ? (
                  anchor: span.anchor,
                  anchorOffset: span.anchorOffset,
                  focus: span.focus,
                  focusOffset: length,
                )
              : _spanStep(span, index, down: true, toEnd: true);
        case LogicalKeyboardKey.arrowUp:
          next = span.focusOffset > 0
              ? (
                  anchor: span.anchor,
                  anchorOffset: span.anchorOffset,
                  focus: span.focus,
                  focusOffset: 0,
                )
              : _spanStep(span, index, down: false, toEnd: false);
        default:
          break;
      }
      if (next != null) {
        _setSpan(next);
        return handled;
      }
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.arrowUp) {
        return handled;
      }
    }
    if (mod &&
        (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX)) {
      _copySpan();
      if (key == LogicalKeyboardKey.keyX && !widget.readOnly) _deleteSpan();
      return handled;
    }
    if (mod && key == LogicalKeyboardKey.keyV) {
      if (!widget.readOnly) {
        _deleteSpan();
        unawaited(shift ? _pastePlain() : _pasteClipboard());
      }
      return handled;
    }
    if (mod && key == LogicalKeyboardKey.keyA) {
      _clearSpan();
      _selectAll();
      return handled;
    }
    if (!widget.readOnly &&
        (key == LogicalKeyboardKey.backspace ||
            key == LogicalKeyboardKey.delete)) {
      _deleteSpan();
      return handled;
    }
    if (!widget.readOnly &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      _deleteSpan();
      return handled;
    }
    if (event.character case final String character
        when !mod &&
            !keyboard.isAltPressed &&
            !widget.readOnly &&
            character.isNotEmpty &&
            character.runes.first >= 32 &&
            character != '\x7f') {
      _deleteSpan(insert: character);
      return handled;
    }
    if (<LogicalKeyboardKey>{
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.escape,
    }.contains(key)) {
      // Plain arrows collapse the span at its start or end.
      final ordered = _spanOrdered;
      _clearSpan();
      if (ordered != null) {
        final toStart =
            key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowUp;
        _focusBlock(
          toStart ? ordered.$1 : ordered.$3,
          selection: TextSelection.collapsed(
            offset: toStart ? ordered.$2 : ordered.$4,
          ),
        );
      }
      return handled;
    }
    // Modifier presses alone keep the span (they start shortcuts).
    if (<LogicalKeyboardKey>{
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.altRight,
    }.contains(key)) {
      return KeyEventResult.ignored;
    }
    return handled;
  }

  _Span? _spanStep(
    _Span span,
    int index, {
    required bool down,
    required bool toEnd,
  }) {
    final next = _nextEndpoint(index, down: down);
    if (next == null) return null;
    return (
      anchor: span.anchor,
      anchorOffset: span.anchorOffset,
      focus: next.id,
      focusOffset: toEnd ? next.text.text.length : 0,
    );
  }

  /// The blocks covered by the span, the end ones cut to the selected part.
  List<Block> _spanBlocks() {
    final ordered = _spanOrdered;
    if (ordered == null) return const [];
    final (start, startOffset, end, endOffset) = ordered;
    final first = _indexes[start]!;
    final last = _indexes[end]!;
    return [
      for (var i = first; i <= last; i++)
        if (i == first)
          _blocks[i].copy(text: _blocks[i].text.slice(startOffset))
        else if (i == last)
          _blocks[i].copy(text: _blocks[i].text.slice(0, endOffset))
        else
          _blocks[i],
    ];
  }

  void _copySpan() {
    final blocks = _spanBlocks();
    if (blocks.isNotEmpty) _copyBlocks(blocks);
  }

  /// Removes the span, joining what is left of its first and last blocks
  /// (with [insert] between them), in one undo step.
  void _deleteSpan({String insert = ''}) {
    final ordered = _spanOrdered;
    if (ordered == null) return;
    final (start, startOffset, end, endOffset) = ordered;
    final first = _indexes[start]!;
    final last = _indexes[end]!;
    final head = _blocks[first];
    final tail = _blocks[last];
    _remember();
    final rest = tail.text.slice(endOffset);
    final text = head.text
        .slice(0, startOffset)
        .append(RichText(insert))
        .append(rest);
    // When only text of the last block is left, that block stays, so a task
    // keeps its checkbox and its date.
    final keepTail = startOffset == 0 && rest.text.isNotEmpty;
    final joined = keepTail
        ? tail.copy(text: text, gap: head.gap)
        : head.copy(
            task: head.task.isEmpty && rest.text.isNotEmpty ? tail.task : null,
            text: text,
            trailing: tail.trailing,
          );
    _blocks.replaceRange(first, last + 1, [joined]);
    _span = null;
    _structureChanged();
    _paintSpan();
    _focusBlock(
      joined.id,
      selection: TextSelection.collapsed(offset: startOffset + insert.length),
    );
  }

  /// Text offset under [global] inside the text field of block [id].
  int? _offsetAt(String id, Offset global) {
    final edit = _fields[(id, null)]?.editable;
    if (edit == null || !edit.hasSize || !edit.attached) return null;
    return edit.getPositionForPoint(global).offset;
  }
}
