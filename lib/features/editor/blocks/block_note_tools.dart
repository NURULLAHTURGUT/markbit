part of 'block_editor.dart';

extension _BlockNoteTools on BlockEditorState {
  void _insertCallout(CalloutHeader header, String placeholder) {
    final selected = _selectedText;
    final body = selected.isEmpty ? placeholder : selected;
    final prefix = '${header.markdown}\n';
    _insertBlocks(
      [Block(type: BlockType.quote, text: RichText('$prefix$body'))],
      selection: TextSelection(
        baseOffset: prefix.length,
        extentOffset: prefix.length + body.length,
      ),
    );
  }

  String get _selectedText {
    final c = _activeField?.controller;
    if (c == null || !c.selection.isValid) return '';
    return c.selection.textInside(c.text);
  }

  void _insertMathBlock() {
    final selected = _selectedText;
    _insertBlocks(
      parseBlocks('```math\n${selected.isEmpty ? 'x^2' : selected}\n```'),
    );
  }

  void _insertInlineMath() {
    if (widget.readOnly) return;
    final block = _activeBlock;
    final c = _activeField?.controller;
    if (block == null ||
        c == null ||
        !c.selection.isValid ||
        block.type.isCodeLike) {
      _insertBlocks(parseBlocks(r'$x$'));
      return;
    }
    final selection = c.selection;
    final math = MarkdownCommands.inlineMathSnippet(
      c.text,
      TextRange(start: selection.start, end: selection.end),
    );
    if (math == null) return;
    if (block.type == BlockType.quote &&
        CalloutHeader.parse(c.text.split('\n').first) != null) {
      c.replace(selection.start, selection.end, RichText(math));
      return;
    }
    // Keep the surrounding block's Markdown and marks while handing the
    // formula to the same source-backed renderer used for imported math.
    final listLabel = _numbers[block.id];
    final number = listLabel == null
        ? 1
        : int.parse(listLabel.substring(0, listLabel.length - 1));
    var token = 'MARKBITMATHTOKEN';
    while (serializeBlock(block).contains(token)) {
      token += 'X';
    }
    final next = _withText(
      block,
      _active?.$2,
      c.rich.replace(selection.start, selection.end, RichText(token)),
    );
    _replaceBlock(
      block.copy(
        type: BlockType.raw,
        source: serializeBlock(next, number: number).replaceFirst(token, math),
      ),
    );
    _focusBlock(block.id);
  }

  void _insertFootnote() {
    if (widget.readOnly) return;
    final number = MarkdownCommands.nextFootnote(serializeBlocks(_blocks));
    final label = '$number';
    final reference = RichText('¹', [
      Mark(0, 1, MarkType.link, footnote: label),
    ]);
    final block = _activeBlock;
    final c = _activeField?.controller;
    _remember();
    late final _FieldKey address;
    late final int caret;
    if (block != null &&
        c != null &&
        c.selection.isValid &&
        !block.type.isCodeLike) {
      final at = c.selection.end;
      address = _active!;
      caret = at + reference.text.length;
      _blocks[_indexes[block.id]!] = _withText(
        block,
        address.$2,
        c.rich.replace(at, at, reference),
      );
    } else {
      final added = Block(text: reference);
      final selected = _selected.lastOrNull;
      final at = _indexes[block?.id ?? selected] ?? _blocks.length - 1;
      _blocks.insert(at + 1, added);
      address = (added.id, null);
      caret = reference.text.length;
    }
    final tail = _blocks.last.trailing;
    _blocks.last = _blocks.last.copy(trailing: '', dirty: _blocks.last.dirty);
    final definition = Block(
      type: BlockType.raw,
      source: '[^$label]: ',
      trailing: tail,
    );
    _blocks.add(definition);
    final numbers = prepareMarkdown(serializeBlocks(_blocks)).numbers;
    var adjustedCaret = caret;
    RichText renumber(RichText content, {required bool active}) {
      for (final mark in content.marks.reversed) {
        final index = numbers[mark.footnote];
        if (index == null) continue;
        final text = footnoteLabel(index);
        if (text == content.text.substring(mark.start, mark.end)) continue;
        content = content.replace(
          mark.start,
          mark.end,
          RichText(text, [mark.range(0, text.length)]),
        );
        if (active && mark.end <= caret) {
          adjustedCaret += text.length - (mark.end - mark.start);
        }
      }
      return content;
    }

    for (var i = 0; i < _blocks.length; i++) {
      final current = _blocks[i];
      if (current.table case final table?) {
        final rows = [
          for (final (r, row) in table.rows.indexed)
            [
              for (final (column, cell) in row.indexed)
                renumber(cell, active: address == (current.id, (r, column))),
            ],
        ];
        if (rows.indexed.any(
          (row) => row.$2.indexed.any(
            (cell) => !identical(cell.$2, table.rows[row.$1][cell.$1]),
          ),
        )) {
          _blocks[i] = current.copy(table: TableData(rows, table.aligns));
        }
      } else if (current.type.hasText) {
        final text = renumber(
          current.text,
          active: address == (current.id, null),
        );
        if (!identical(text, current.text)) {
          _blocks[i] = current.copy(text: text);
        }
      }
    }
    _structureChanged();
    _focusBlock(
      address.$1,
      cell: address.$2,
      selection: TextSelection.collapsed(offset: adjustedCaret),
    );
    unawaited(_promptFootnote(definition.id, label));
  }

  /// Asks for the footnote's text right away, instead of leaving an empty
  /// definition at the end of the note to find later.
  Future<void> _promptFootnote(String id, String label) async {
    final value = await _prompt(title: 'Footnote', initial: '');
    final block = _block(id);
    final text = value?.trim() ?? '';
    if (!mounted || block == null || text.isEmpty) return;
    // Part of the same edit as the reference: one undo removes both.
    _blocks[_indexes[id]!] = block.copy(source: '[^$label]: $text');
    _structureChanged();
  }

  void _insertNoteLinks(List<(String, String)> notes) {
    if (notes.isEmpty) {
      final field = _activeField;
      if (widget.readOnly || field == null) return;
      final c = field.controller;
      final selection = c.selection;
      if (!selection.isValid) return;
      c.replace(selection.start, selection.end, RichText('[[]]'));
      c.selection = TextSelection.collapsed(offset: selection.start + 2);
      field.focus.requestFocus();
      _updateSuggestions(field);
      return;
    }
    var links = RichText('');
    for (final (id, title) in notes) {
      if (links.text.isNotEmpty) links = links.append(RichText(' '));
      links = links.append(
        RichText(title, [Mark(0, title.length, MarkType.link, wiki: 'id:$id')]),
      );
    }
    _insertText(links);
  }

  void _insertText(RichText text) {
    if (widget.readOnly) return;
    final field = _activeField;
    final c = field?.controller;
    if (c == null ||
        !c.selection.isValid ||
        _activeBlock?.type.isCodeLike == true) {
      _insertBlocks([
        Block(text: text),
      ], selection: TextSelection.collapsed(offset: text.text.length));
      return;
    }
    c.replace(c.selection.start, c.selection.end, text);
    field!.focus.requestFocus();
  }

  void _clearFormatting() {
    if (widget.readOnly) return;
    final field = _activeField;
    if (field == null) return;
    field.controller.clearFormatting();
    if (_activeBlock?.type == BlockType.quote &&
        CalloutHeader.parse(field.controller.text.split('\n').first) != null) {
      final c = field.controller;
      final source = TextEditingController.fromValue(c.value);
      try {
        MarkdownCommands.clearFormatting(source);
        if (source.text != c.text) c.value = source.value;
      } finally {
        source.dispose();
      }
    }
    field.focus.requestFocus();
  }

  void _indentList(bool outdent) {
    if (widget.readOnly) return;
    if (_selected.length > 1) {
      _indentSelected(outdent: outdent);
      return;
    }
    final block =
        _activeBlock ?? (_selected.isEmpty ? null : _block(_selected.first));
    if (block == null || !block.type.isList) return;
    _changeIndent(block, outdent: outdent);
    _activeField?.focus.requestFocus();
  }

  /// Indents or outdents every selected block that can indent, in one
  /// undo step. Returns whether anything changed.
  bool _indentSelected({required bool outdent}) {
    final changed = <Block>[];
    for (final block in _blocks) {
      if (!_selected.contains(block.id) || !block.type.canIndent) continue;
      final indent = (block.indent + (outdent ? -1 : 1)).clamp(0, 6);
      if (indent != block.indent) changed.add(block.copy(indent: indent));
    }
    if (changed.isEmpty) return false;
    _remember();
    for (final block in changed) {
      _blocks[_indexes[block.id]!] = block;
    }
    _structureChanged();
    return true;
  }

  void _changeIndent(Block block, {required bool outdent}) {
    final indent = (block.indent + (outdent ? -1 : 1)).clamp(0, 6);
    if (indent != block.indent) _replaceBlock(block.copy(indent: indent));
  }
}
