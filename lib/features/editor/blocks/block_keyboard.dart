part of 'block_editor.dart';

(BlockType, bool, String)? _blockShortcut(String text, {bool enter = false}) {
  final kind = switch (text) {
    '# ' => BlockType.heading1,
    '## ' => BlockType.heading2,
    '### ' => BlockType.heading3,
    '#### ' => BlockType.heading4,
    '##### ' => BlockType.heading5,
    '###### ' => BlockType.heading6,
    '- ' || '* ' || '+ ' => BlockType.bulleted,
    '1. ' => BlockType.numbered,
    '[] ' || '[ ] ' || '[x] ' || '[X] ' => BlockType.todo,
    '> ' => BlockType.quote,
    '---' => BlockType.divider,
    _ => null,
  };
  if (kind != null) return (kind, text.toLowerCase() == '[x] ', '');
  final code = RegExp(
    enter ? r'^\x60{3}([\w+-]*) ?$' : r'^\x60{3}([\w+-]*) $',
  ).firstMatch(text);
  return code == null ? null : (BlockType.code, false, code[1]!);
}

extension _BlockKeyboard on BlockEditorState {
  KeyEventResult _keys(FocusNode node, KeyEvent event) {
    if (widget.readOnly ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final mod = keyboard.isControlPressed || keyboard.isMetaPressed;
    final shift = keyboard.isShiftPressed;
    final alt = keyboard.isAltPressed;
    final key = event.logicalKey;
    final field = _activeField;
    final block = _activeBlock;
    final controller = field?.controller;
    const handled = KeyEventResult.handled;
    const ignored = KeyEventResult.ignored;
    final selectAll = mod && key == LogicalKeyboardKey.keyA;
    if (!selectAll &&
        key != LogicalKeyboardKey.controlLeft &&
        key != LogicalKeyboardKey.controlRight &&
        key != LogicalKeyboardKey.metaLeft &&
        key != LogicalKeyboardKey.metaRight) {
      _emptySelectAllField = null;
    }
    if (controller?.value.isComposingRangeValid == true &&
        !controller!.value.composing.isCollapsed) {
      return ignored;
    }
    if (mod &&
        (key == LogicalKeyboardKey.keyZ || key == LogicalKeyboardKey.keyY)) {
      _clearSpan();
      _restore(redo: shift || key == LogicalKeyboardKey.keyY);
      return handled;
    }
    if (_span != null) return _spanKeys(event);
    if (_suggestions.open && !mod && _suggestionKey(key)) return handled;
    if (key == LogicalKeyboardKey.escape && _selected.isNotEmpty) {
      _clearSelection();
      return handled;
    }
    if (selectAll) {
      if (event is KeyRepeatEvent) return handled;
      final selection = controller?.selection;
      if (_selected.isNotEmpty ||
          selection == null ||
          (controller!.text.isEmpty
              ? _emptySelectAllField == field
              : selection.start == 0 &&
                    selection.end == controller.text.length)) {
        _selectAll();
        return handled;
      }
      if (controller.text.isEmpty) {
        _emptySelectAllField = field;
        return handled;
      }
      return ignored;
    }
    if (mod &&
        (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX)) {
      return _copy(cut: key == LogicalKeyboardKey.keyX) ? handled : ignored;
    }
    if (mod && key == LogicalKeyboardKey.keyV) {
      // Ctrl+Shift+V pastes the clipboard as plain text, without Markdown.
      unawaited(shift ? _pastePlain() : _pasteClipboard());
      return handled;
    }
    bool pressed(AppShortcut action) =>
        (widget.shortcuts[action] ?? action.defaultCombo).accepts(
          event,
          keyboard,
        );
    final moveUp = pressed(AppShortcut.moveBlockUp);
    if (moveUp || pressed(AppShortcut.moveBlockDown)) {
      _moveBlocks(up: moveUp);
      return handled;
    }
    if (pressed(AppShortcut.duplicateBlock)) {
      _duplicateBlocks();
      return handled;
    }
    if (_selected.isNotEmpty) {
      if (key == LogicalKeyboardKey.tab && !mod && !alt) {
        _indentSelected(outdent: shift);
        return handled;
      }
      // The menu key or Shift+F10 opens the block actions from the keyboard.
      if ((key == LogicalKeyboardKey.contextMenu ||
              key == LogicalKeyboardKey.f10 && shift) &&
          _selected.length == 1) {
        final selected = _block(_selected.single);
        final row = _rowKeys[_selected.single]?.currentContext;
        if (selected != null && row != null) {
          unawaited(_showBlockMenu(selected, row));
          return handled;
        }
      }
      // Enter opens a selected source block (math, diagrams, footnotes).
      if ((key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.numpadEnter) &&
          !mod &&
          _selected.length == 1) {
        final selected = _block(_selected.single);
        if (selected?.type == BlockType.raw) {
          unawaited(_editRaw(selected!));
          return handled;
        }
      }
      if (key == LogicalKeyboardKey.backspace ||
          key == LogicalKeyboardKey.delete) {
        _removeSelected();
        return handled;
      }
      if (event.character case final String character
          when !mod &&
              !alt &&
              character.isNotEmpty &&
              character.runes.first >= 32 &&
              character != '\x7f') {
        _removeSelected(replacement: character);
        return handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown) {
        final backwards =
            key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowUp;
        final i = _indexes[backwards ? _selected.first : _selected.last]!;
        final next = i + (backwards ? -1 : 1);
        if (next >= 0 && next < _blocks.length) {
          final other = _blocks[next];
          _focusBlock(
            other.id,
            selection: TextSelection.collapsed(
              offset: backwards ? other.text.text.length : 0,
            ),
          );
        }
        return handled;
      }
    }
    if (field == null || block == null || !field.focus.hasFocus) return ignored;
    if (pressed(AppShortcut.suggestions)) {
      _showManualSuggestions(field);
      return handled;
    }
    for (final (shortcut, mark) in [
      (AppShortcut.bold, MarkType.bold),
      (AppShortcut.italic, MarkType.italic),
      (AppShortcut.inlineCode, MarkType.code),
      (AppShortcut.strike, MarkType.strike),
      (AppShortcut.highlight, MarkType.highlight),
    ]) {
      if (pressed(shortcut)) {
        _mark(mark);
        return handled;
      }
    }
    if (pressed(AppShortcut.toggleTask)) {
      _toggleActiveTask();
      return handled;
    }
    if (pressed(AppShortcut.runCode)) {
      if (block.type == BlockType.code) {
        widget.renderer.onRun(block.language, block.text.text);
      } else {
        _flushDocument();
        widget.onRunAtCursor?.call();
      }
      return handled;
    }
    if (pressed(AppShortcut.insertLink)) {
      unawaited(_editLink());
      return handled;
    }
    if (mod && alt) {
      final type = switch (key) {
        LogicalKeyboardKey.digit1 => BlockType.heading1,
        LogicalKeyboardKey.digit2 => BlockType.heading2,
        LogicalKeyboardKey.digit3 => BlockType.heading3,
        LogicalKeyboardKey.digit0 => BlockType.paragraph,
        _ => null,
      };
      if (type != null) {
        _convertBlock(block, type);
        return handled;
      }
    }
    if (mod || alt) return ignored;
    if (_active?.$2 != null) {
      if (key == LogicalKeyboardKey.tab ||
          (key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter) &&
              !shift) {
        _moveCell(backwards: shift);
        return handled;
      }
      // Escape leaves the table, as it leaves a code block.
      if (key == LogicalKeyboardKey.escape) {
        _leaveCode(block);
        return handled;
      }
      if (!shift &&
          (key == LogicalKeyboardKey.arrowUp ||
              key == LogicalKeyboardKey.arrowDown)) {
        final up = key == LogicalKeyboardKey.arrowUp;
        final c = field.controller;
        final edit = field.editable;
        if (edit == null || !edit.hasSize || !c.selection.isValid) {
          return ignored;
        }
        final here = edit.getLocalRectForCaret(
          TextPosition(
            offset: c.selection.extentOffset,
            affinity: c.selection.affinity,
          ),
        );
        final edge = edit.getLocalRectForCaret(
          TextPosition(offset: up ? 0 : c.text.length),
        );
        if ((here.top - edge.top).abs() >= 1) return ignored;
        _moveCellRow(up: up, caretX: edit.localToGlobal(here.topLeft).dx);
        return handled;
      }
      return ignored;
    }
    final c = field.controller;
    final selection = c.selection;
    if (!selection.isValid) return ignored;
    final caret = selection.extentOffset;
    if (key == LogicalKeyboardKey.tab) {
      if (block.type.isCodeLike) {
        final length = c.text.length;
        MarkdownCommands.indent(c, outdent: shift);
        if (shift && selection.isCollapsed) {
          c.selection = TextSelection.collapsed(
            offset: (caret - (length - c.text.length)).clamp(
              c.selection.start,
              c.text.length,
            ),
          );
        }
        return handled;
      }
      if (block.type.canIndent) {
        _changeIndent(block, outdent: shift);
        return handled;
      }
      return ignored;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter && block.type.isCodeLike) {
      final start = selection.start == 0
          ? 0
          : c.text.lastIndexOf('\n', selection.start - 1) + 1;
      final indent = RegExp(r'[ \t]*').matchAsPrefix(c.text, start)![0]!;
      c.replace(selection.start, selection.end, RichText('\n$indent'));
      return handled;
    }
    if (enter && !block.type.isCodeLike) {
      // Enter on an empty last line of a callout leaves it, as on an empty
      // list item, instead of adding lines forever.
      if (!shift &&
          block.type == BlockType.quote &&
          selection.isCollapsed &&
          selection.end == c.text.length &&
          c.text.endsWith('\n') &&
          CalloutHeader.parse(c.text.split('\n').first) != null) {
        c.replace(c.text.length - 1, c.text.length, RichText(''));
        _leaveCode(_block(block.id) ?? block);
        return handled;
      }
      if (shift ||
          (block.type == BlockType.quote &&
              CalloutHeader.parse(c.text.split('\n').first) != null)) {
        final inherited = c.marks.where(
          (m) =>
              m.start < selection.start &&
              m.end >= selection.end &&
              m.type != MarkType.code &&
              m.type != MarkType.link,
        );
        c.replace(
          selection.start,
          selection.end,
          RichText('\n', [for (final mark in inherited) mark.range(0, 1)]),
        );
      } else if ((block.type == BlockType.paragraph
              ? _blockShortcut(c.text, enter: true)
              : null)
          case final shortcut?) {
        _convertBlock(
          block,
          shortcut.$1,
          text: RichText(''),
          language: shortcut.$3,
        );
      } else {
        _split(block, selection);
      }
      return handled;
    }
    // Shift+arrow past the block's edge extends the selection into the
    // next block instead of stopping at the edge.
    if (shift &&
        <LogicalKeyboardKey>{
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
        }.contains(key)) {
      final down =
          key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.arrowRight;
      final vertical =
          key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown;
      final extent = selection.extentOffset;
      var atEdge = extent == (down ? c.text.length : 0);
      final edit = field.editable;
      if (!atEdge && vertical && edit != null && edit.hasSize) {
        final here = edit.getLocalRectForCaret(
          TextPosition(offset: extent, affinity: selection.affinity),
        );
        final edge = edit.getLocalRectForCaret(
          TextPosition(offset: down ? c.text.length : 0),
        );
        atEdge = (here.top - edge.top).abs() < 1;
      }
      if (atEdge &&
          _startSpan(block, selection, down: down, vertical: vertical)) {
        return handled;
      }
    }
    if (shift || !selection.isCollapsed) return ignored;
    if (key == LogicalKeyboardKey.backspace && caret == 0) {
      return _backspace(block) ? handled : ignored;
    }
    if (key == LogicalKeyboardKey.delete && caret == c.text.length) {
      return _mergeNext(block) ? handled : ignored;
    }
    if (key == LogicalKeyboardKey.escape && block.type.isCodeLike) {
      _leaveCode(block);
      return handled;
    }
    // Escape selects the block, as in Notion: then Alt+↑/↓ moves it,
    // Ctrl+D duplicates it and the menu key opens its actions.
    if (key == LogicalKeyboardKey.escape && _active?.$2 == null) {
      _selectOnly(block.id);
      return handled;
    }

    final edit = field.editable;
    final index = _indexes[block.id]!;
    if (key == LogicalKeyboardKey.arrowLeft && caret == 0 && index > 0) {
      final previous = _blocks[index - 1];
      _focusBlock(
        previous.id,
        selection: TextSelection.collapsed(offset: previous.text.text.length),
      );
      return handled;
    }
    if (key == LogicalKeyboardKey.arrowRight &&
        caret == c.text.length &&
        index + 1 < _blocks.length) {
      _focusBlock(
        _blocks[index + 1].id,
        selection: const TextSelection.collapsed(offset: 0),
      );
      return handled;
    }
    if (edit != null &&
        edit.hasSize &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      final up = key == LogicalKeyboardKey.arrowUp;
      final here = edit.getLocalRectForCaret(
        TextPosition(offset: caret, affinity: selection.affinity),
      );
      final edge = edit.getLocalRectForCaret(
        TextPosition(offset: up ? 0 : c.text.length),
      );
      if ((here.top - edge.top).abs() < 1) {
        final next = index + (up ? -1 : 1);
        if (next >= 0 && next < _blocks.length) {
          _focusBlock(
            _blocks[next].id,
            caretX: edit.localToGlobal(here.topLeft).dx,
            lastLine: up,
          );
          return handled;
        }
        // Up on the first line of the note goes to the title.
        final exitTop = widget.onExitTop;
        if (up && next < 0 && exitTop != null) {
          exitTop();
          return handled;
        }
        // At the end of the note, Down leaves a code block or a callout.
        if (!up && (block.type.isCodeLike || block.type == BlockType.quote)) {
          _leaveCode(block);
          return handled;
        }
      }
    }
    return ignored;
  }

  void _split(Block block, TextSelection selection) {
    if ((block.type.isList || block.type == BlockType.quote) &&
        block.text.text.isEmpty) {
      if (block.indent > 0) {
        _replaceBlock(block.copy(indent: block.indent - 1));
      } else {
        _convertBlock(block, BlockType.paragraph);
      }
      return;
    }
    _remember();
    final index = _indexes[block.id]!;
    // Enter in front of a task moves the whole task down, dates included.
    final whole =
        selection.start == 0 && selection.end < block.text.text.length;
    final next = Block(
      type: block.type.isList ? block.type : BlockType.paragraph,
      indent: block.indent,
      checked: whole && block.checked,
      task: whole ? block.task : '',
      text: block.text.slice(selection.end),
      trailing: block.trailing,
    );
    _blocks[index] = block.copy(
      checked: whole ? false : null,
      task: whole ? '' : null,
      text: block.text.slice(0, selection.start),
      trailing: '',
    );
    _blocks.insert(index + 1, next);
    _structureChanged();
    _focusBlock(next.id, selection: const TextSelection.collapsed(offset: 0));
  }

  bool _backspace(Block block) {
    if (block.indent > 0) {
      _replaceBlock(block.copy(indent: block.indent - 1));
      return true;
    }
    if (block.type != BlockType.paragraph && !block.type.isCodeLike) {
      _convertBlock(block, BlockType.paragraph);
      return true;
    }
    final index = _indexes[block.id]!;
    if (index == 0) return false;
    final previous = _blocks[index - 1];
    if (!previous.type.hasText) {
      _selectOnly(previous.id);
    } else {
      _merge(previous, block);
    }
    return true;
  }

  bool _mergeNext(Block block) {
    final index = _indexes[block.id]!;
    if (index + 1 >= _blocks.length) return false;
    final next = _blocks[index + 1];
    if (next.type.hasText) {
      _merge(block, next);
    } else {
      _selectOnly(next.id);
    }
    return true;
  }

  void _merge(Block first, Block second) {
    _remember();
    final at = _indexes[first.id]!;
    // Joining an empty line with what follows only removes the line: a task
    // or a heading below it stays what it is.
    if (first.type == BlockType.paragraph && first.text.text.isEmpty) {
      _blocks[at] = second.copy(gap: first.gap);
      _blocks.removeAt(at + 1);
      _structureChanged();
      _focusBlock(
        second.id,
        selection: const TextSelection.collapsed(offset: 0),
      );
      return;
    }
    final text = first.text.append(second.text);
    _blocks[at] = first.copy(
      task: first.task.isEmpty ? second.task : null,
      text: first.type.isCodeLike ? RichText(text.text) : text,
      trailing: second.trailing,
    );
    _blocks.removeAt(at + 1);
    _structureChanged();
    _focusBlock(
      first.id,
      selection: TextSelection.collapsed(offset: first.text.text.length),
    );
  }

  void _leaveCode(Block block) {
    final index = _indexes[block.id]!;
    if (index + 1 < _blocks.length) {
      _focusBlock(
        _blocks[index + 1].id,
        selection: const TextSelection.collapsed(offset: 0),
      );
    } else {
      _appendAfter(block, suggestions: false);
    }
  }

  bool _copy({required bool cut}) {
    if (_span != null) {
      _copySpan();
      if (cut && !widget.readOnly) _deleteSpan();
      return true;
    }
    if (_selected.isNotEmpty) {
      final selected = _blocks
          .where((block) => _selected.contains(block.id))
          .toList();
      _copyBlocks(selected);
      if (cut) _removeSelected();
      return true;
    }
    final c = _activeField?.controller;
    if (c == null || !c.selection.isValid || c.selection.isCollapsed) {
      return false;
    }
    final selection = c.selection;
    final rich = c.rich.slice(selection.start, selection.end);
    unawaited(
      Clipboard.setData(
        ClipboardData(
          text: c.codeLanguage == null ? serializeInline(rich) : rich.text,
        ),
      ),
    );
    if (cut) c.replace(selection.start, selection.end, RichText(''));
    return true;
  }

  void _copyBlocks(List<Block> blocks) {
    unawaited(
      Clipboard.setData(
        ClipboardData(
          text: serializeBlocks([
            for (final (i, block) in blocks.indexed)
              block.copy(
                gap: i == 0 ? '' : block.gap,
                trailing: '',
                dirty: block.dirty,
              ),
          ]),
        ),
      ),
    );
  }

  Future<void> _pasteClipboard() async {
    if (widget.onPaste != null) {
      await widget.onPaste!();
      return;
    }
    final original = _activeField?.controller.value;
    final address = _active;
    final selected = Set.of(_selected);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted ||
        widget.readOnly ||
        _active != address ||
        _activeField?.controller.value != original ||
        selected.length != _selected.length ||
        !selected.containsAll(_selected)) {
      return;
    }
    if (data?.text case final text?) _pasteText(text);
  }

  /// Pastes the clipboard text as typed characters: Markdown is kept
  /// literally instead of becoming formatting or new blocks.
  Future<void> _pastePlain() async {
    final field = _activeField;
    final original = field?.controller.value;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted ||
        widget.readOnly ||
        field == null ||
        _activeField != field ||
        field.controller.value != original ||
        text == null ||
        text.isEmpty) {
      return;
    }
    final c = field.controller;
    final selection = c.selection.isValid
        ? c.selection
        : TextSelection.collapsed(offset: c.text.length);
    c.replace(selection.start, selection.end, RichText(text));
    field.focus.requestFocus();
  }

  static final _url = RegExp(
    r'^(?:https?://|mailto:)\S+$',
    caseSensitive: false,
  );

  void _pasteText(String text) {
    if (widget.readOnly || text.isEmpty) return;
    final controller = _activeField?.controller;
    final block = _activeBlock;
    final selection = controller?.selection;
    // A web address pasted over selected words links them, as in most
    // editors, instead of replacing the words with the address.
    if (_selected.isEmpty &&
        controller != null &&
        block != null &&
        !block.type.isCodeLike &&
        selection != null &&
        selection.isValid &&
        !selection.isCollapsed &&
        _url.hasMatch(text.trim())) {
      controller.setMark(MarkType.link, href: text.trim(), range: selection);
      return;
    }
    if (_selected.isNotEmpty) {
      _remember();
      final index = _indexes[_selected.first]!;
      final tail = _blocks.last.trailing;
      final inserted = parseBlocks(text);
      _blocks.removeWhere((block) => _selected.contains(block.id));
      _blocks.insertAll(index, inserted);
      _blocks.last = _blocks.last.copy(
        trailing: tail,
        dirty: _blocks.last.dirty,
      );
      _clearSelection();
      _structureChanged();
      _focusBlock(inserted.last.id);
      return;
    }
    if (controller == null ||
        selection == null ||
        !selection.isValid ||
        block == null) {
      _insertBlocks(parseBlocks(text));
      return;
    }
    // A range copied from a spreadsheet fills the cells from the caret on,
    // growing the table where it needs more rows or columns.
    if (_active?.$2 case final cell?
        when block.table != null &&
            (text.contains('\t') || _linesInPaste.hasMatch(text.trim()))) {
      _pasteGrid(block, cell, text);
      return;
    }
    final leading = controller.rich.slice(0, selection.start);
    final trailing = controller.rich.slice(selection.end);
    final literal = block.type.isCodeLike || _active?.$2 != null;
    final inserted = literal ? const <Block>[] : parseBlocks(text);
    final single = inserted.length == 1 ? inserted.single : null;
    // A single line goes into the text, except a whole list item: on a line
    // of its own, or with a date that plain text could not keep.
    final item =
        single != null &&
        single.type.isList &&
        (single.task.isNotEmpty ||
            leading.text.isEmpty && trailing.text.isEmpty);
    if (literal || !item && !_linesInPaste.hasMatch(text)) {
      controller.replace(
        selection.start,
        selection.end,
        block.type.isCodeLike ? RichText(text) : parseInline(text),
      );
      return;
    }
    if (single?.type == BlockType.paragraph) {
      controller.replace(selection.start, selection.end, single!.text);
      return;
    }
    _remember();
    final at = _indexes[block.id]!;
    final next = [
      if (leading.text.isNotEmpty) block.copy(text: leading, trailing: ''),
      for (final (i, item) in inserted.indexed)
        item.copy(gap: i == 0 ? '' : item.gap, trailing: '', dirty: item.dirty),
      // Pasted in front of a block, the block itself moves down.
      if (trailing.text.isNotEmpty)
        leading.text.isEmpty
            ? block.copy(text: trailing, gap: '')
            : Block(text: trailing),
    ];
    next.last = next.last.copy(
      trailing: block.trailing,
      dirty: next.last.dirty,
    );
    _blocks.replaceRange(at, at + 1, next);
    _structureChanged();
    _focusBlock(inserted.last.id);
  }

  /// The selected blocks, or the block with the caret, in document order.
  List<int> get _targetIndexes {
    final ids = _selected.isNotEmpty ? _selected : {?_active?.$1};
    return [for (final id in ids) ?_indexes[id]]..sort();
  }

  /// Moves the selected blocks (or the caret's block) one place up or down,
  /// keeping the selection or the caret on them.
  void _moveBlocks({required bool up}) {
    final indexes = _targetIndexes;
    if (widget.readOnly || indexes.isEmpty) return;
    final first = indexes.first;
    final last = indexes.last;
    final active = _active;
    final selection = _activeField?.controller.selection;
    // Moving the neighbour across keeps every moved block's identity.
    if (up) {
      if (first == 0) return;
      _move(_blocks[first - 1].id, last + 1);
    } else {
      if (last + 1 >= _blocks.length) return;
      _move(_blocks[last + 1].id, first);
    }
    if (_selected.isEmpty && active != null) {
      _focusBlock(active.$1, cell: active.$2, selection: selection);
    }
  }

  void _duplicateBlocks() {
    final indexes = _targetIndexes;
    if (widget.readOnly || indexes.isEmpty) return;
    if (_selected.isEmpty) {
      _duplicate(_blocks[indexes.single]);
      return;
    }
    _remember();
    final copies = [
      for (var i = indexes.first; i <= indexes.last; i++)
        _blocks[i].copy(
          id: Block().id,
          gap: '',
          moved: true,
          dirty: _blocks[i].dirty,
        ),
    ];
    _blocks.insertAll(indexes.last + 1, copies);
    _structureChanged();
    _selectRange(copies.first.id, copies.last.id);
  }

  void _pasteGrid(Block block, _Cell cell, String text) {
    final values = [
      for (final line
          in text.replaceAll(RegExp(r'[\r\n]+$'), '').split(RegExp(r'\r?\n')))
        line.split('\t'),
    ];
    final table = block.table!;
    final width = [
      table.aligns.length,
      for (final row in values) cell.$2 + row.length,
    ].reduce((a, b) => a > b ? a : b);
    final height = [
      table.rows.length,
      cell.$1 + values.length,
    ].reduce((a, b) => a > b ? a : b);
    final rows = [
      for (var r = 0; r < height; r++)
        [
          for (var c = 0; c < width; c++)
            r < table.rows.length && c < table.rows[r].length
                ? table.rows[r][c]
                : RichText(''),
        ],
    ];
    for (final (i, row) in values.indexed) {
      for (final (j, value) in row.indexed) {
        rows[cell.$1 + i][cell.$2 + j] = parseInline(value.trim());
      }
    }
    _replaceBlock(
      block.copy(
        table: TableData(rows, [
          ...table.aligns,
          for (var c = table.aligns.length; c < width; c++) TableAlign.none,
        ]),
      ),
    );
    _focusBlock(
      block.id,
      cell: (cell.$1 + values.length - 1, cell.$2 + values.last.length - 1),
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  static final _linesInPaste = RegExp(r'[\r\n]');
}
