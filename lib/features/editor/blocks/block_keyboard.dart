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
    if (controller?.value.isComposingRangeValid == true &&
        !controller!.value.composing.isCollapsed) {
      return ignored;
    }
    if (mod &&
        (key == LogicalKeyboardKey.keyZ || key == LogicalKeyboardKey.keyY)) {
      _restore(redo: shift || key == LogicalKeyboardKey.keyY);
      return handled;
    }
    if (_suggestions.open && !mod && _suggestionKey(key)) return handled;
    if (key == LogicalKeyboardKey.escape && _selected.isNotEmpty) {
      _clearSelection();
      return handled;
    }
    if (mod && key == LogicalKeyboardKey.keyA) {
      final selection = controller?.selection;
      if (_selected.isNotEmpty ||
          selection == null ||
          selection.start == 0 && selection.end == controller!.text.length) {
        _selectAll();
        return handled;
      }
      return ignored;
    }
    if (mod &&
        (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX)) {
      return _copy(cut: key == LogicalKeyboardKey.keyX) ? handled : ignored;
    }
    if (mod && key == LogicalKeyboardKey.keyV) {
      unawaited(_pasteClipboard());
      return handled;
    }
    if (_selected.isNotEmpty) {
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
    bool pressed(AppShortcut action) =>
        (widget.shortcuts[action] ?? action.defaultCombo).accepts(
          event,
          keyboard,
        );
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
      return ignored;
    }
    final c = field.controller;
    final selection = c.selection;
    if (!selection.isValid) return ignored;
    final caret = selection.extentOffset;
    if (key == LogicalKeyboardKey.tab) {
      if (block.type.isCodeLike) {
        c.replace(selection.start, selection.end, RichText('  '));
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
    if (enter && !block.type.isCodeLike) {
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
        if (!up && block.type.isCodeLike) {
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
    final next = Block(
      type: block.type.isList ? block.type : BlockType.paragraph,
      indent: block.indent,
      text: block.text.slice(selection.end),
      trailing: block.trailing,
    );
    _blocks[index] = block.copy(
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
    final text = first.text.append(second.text);
    _blocks[at] = first.copy(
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

  void _pasteText(String text) {
    if (widget.readOnly || text.isEmpty) return;
    final controller = _activeField?.controller;
    final block = _activeBlock;
    final selection = controller?.selection;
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
    if (block.type.isCodeLike ||
        _active?.$2 != null ||
        !_linesInPaste.hasMatch(text)) {
      controller.replace(
        selection.start,
        selection.end,
        block.type.isCodeLike ? RichText(text) : parseInline(text),
      );
      return;
    }
    final inserted = parseBlocks(text);
    if (inserted.length == 1 && inserted.single.type == BlockType.paragraph) {
      controller.replace(selection.start, selection.end, inserted.single.text);
      return;
    }
    _remember();
    final at = _indexes[block.id]!;
    final leading = controller.rich.slice(0, selection.start);
    final trailing = controller.rich.slice(selection.end);
    final next = [
      if (leading.text.isNotEmpty) block.copy(text: leading, trailing: ''),
      for (final (i, item) in inserted.indexed)
        item.copy(gap: i == 0 ? '' : item.gap, trailing: '', dirty: item.dirty),
      if (trailing.text.isNotEmpty) Block(text: trailing),
    ];
    next.last = next.last.copy(
      trailing: block.trailing,
      dirty: next.last.dirty,
    );
    _blocks.replaceRange(at, at + 1, next);
    _structureChanged();
    _focusBlock(inserted.last.id);
  }

  static final _linesInPaste = RegExp(r'[\r\n]');
}
