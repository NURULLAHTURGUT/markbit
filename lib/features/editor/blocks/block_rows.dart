part of 'block_editor.dart';

enum _BlockMenu { turnInto, duplicate, up, down, copy, delete }

extension _BlockRows on BlockEditorState {
  Widget _buildEditor(BuildContext context) {
    final sheet = markdownStyleSheet(context, fontSize: widget.fontSize);
    return Focus(
      focusNode: _scope,
      canRequestFocus: !widget.readOnly,
      onKeyEvent: _keys,
      child: OverlayPortal(
        controller: _suggestions.portal,
        overlayChildBuilder: _suggestionOverlay,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inset = constraints.maxWidth < 600 ? Sp.xl : 56.0;
            final edge = ((constraints.maxWidth - 720) / 2).clamp(
              0.0,
              double.infinity,
            );
            final header = widget.header;
            final skip = header == null ? 0 : 1;
            return Listener(
              onPointerDown: widget.readOnly ? null : _pointerDown,
              onPointerMove: widget.readOnly ? null : _pointerMove,
              onPointerUp: (_) => _resetPointer(),
              onPointerCancel: (_) => _resetPointer(),
              child: ListView.builder(
                controller: widget.scrollController,
                padding: EdgeInsets.only(top: header == null ? Sp.sm : 0),
                itemCount: _blocks.length + 1 + skip,
                findChildIndexCallback: (key) {
                  if (key is! ValueKey<String>) return null;
                  final index = _indexes[key.value];
                  return index == null ? null : index + skip;
                },
                itemBuilder: (context, item) {
                  if (header != null && item == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: Sp.sm),
                      child: header,
                    );
                  }
                  final index = item - skip;
                  Widget column(Widget child) => Padding(
                    padding: EdgeInsets.symmetric(horizontal: edge + inset),
                    child: child,
                  );
                  if (index == _blocks.length) {
                    return MouseRegion(
                      cursor: widget.readOnly
                          ? SystemMouseCursors.basic
                          : SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.readOnly
                            ? null
                            : () {
                                final last = _blocks.last;
                                if (last.type == BlockType.paragraph &&
                                    last.text.text.isEmpty) {
                                  _focusBlock(last.id);
                                } else {
                                  _appendAfter(last, suggestions: false);
                                }
                              },
                        child: SizedBox(height: constraints.maxHeight * .4),
                      ),
                    );
                  }
                  final block = _blocks[index];
                  return AutoScrollTag(
                    key: ValueKey(block.id),
                    controller: widget.scrollController,
                    index: index,
                    child: column(
                      _BlockRow(
                        key: _rowKeys.putIfAbsent(block.id, GlobalKey.new),
                        editor: this,
                        block: block,
                        sheet: sheet,
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  String? _rowAt(Offset global) {
    for (final entry in _rowKeys.entries) {
      final render = entry.value.currentContext?.findRenderObject();
      if (render is RenderBox &&
          render.hasSize &&
          (Offset.zero & render.size).contains(render.globalToLocal(global))) {
        return entry.key;
      }
    }
    return null;
  }

  void _pointerDown(PointerDownEvent event) {
    if (_resizingImage || event.buttons != kPrimaryButton) return;
    final id = _rowAt(event.position);
    if (id == null) return;
    if ((HardwareKeyboard.instance.isShiftPressed
            ? _selectionAnchor ?? _active?.$1
            : null)
        case final String anchor) {
      _selectRange(anchor, id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selected.isNotEmpty) _scope.requestFocus();
      });
      return;
    }
    if (!_selected.contains(id) || _block(id)?.type.hasText == true) {
      _clearSelection();
    }
    final row = _rowKeys[id]?.currentContext?.findRenderObject();
    if (row is RenderBox && row.globalToLocal(event.position).dx < 44) return;
    _clearSpan();
    _pointerStart = id;
    _pointerOrigin = event.position;
    _pointerOffset = _offsetAt(id, event.position);
  }

  void _pointerMove(PointerMoveEvent event) {
    final start = _pointerStart;
    final origin = _pointerOrigin;
    if (start == null ||
        origin == null ||
        (origin - event.position).distance < 6) {
      return;
    }
    final id = _rowAt(event.position);
    if (id == null) return;
    // Dragging from text into text selects the words in between, as in a
    // word processor; other blocks are picked up whole.
    final from = _block(start);
    final to = _block(id);
    final anchorOffset = _pointerOffset;
    if (anchorOffset != null &&
        _selected.isEmpty &&
        _spanEndpoint(from) &&
        _spanEndpoint(to)) {
      if (id != start) {
        _setSpan((
          anchor: start,
          anchorOffset: anchorOffset,
          focus: id,
          focusOffset:
              _offsetAt(id, event.position) ??
              (_indexes[id]! > _indexes[start]! ? to!.text.text.length : 0),
        ));
      } else if (_span != null) {
        _setSpan((
          anchor: start,
          anchorOffset: anchorOffset,
          focus: start,
          focusOffset: _offsetAt(start, event.position) ?? anchorOffset,
        ));
      }
      return;
    }
    if (id != start || _selected.isNotEmpty) {
      _clearSpan();
      _selectRange(start, id);
    }
  }

  void _resetPointer() {
    _pointerStart = null;
    _pointerOrigin = null;
    _pointerOffset = null;
  }

  void _appendAfter(Block block, {required bool suggestions}) {
    _remember();
    final next = Block(trailing: block.trailing);
    final index = _indexes[block.id]!;
    _blocks[index] = block.copy(trailing: '', dirty: block.dirty);
    _blocks.insert(index + 1, next);
    _structureChanged();
    _focusBlock(next.id, selection: const TextSelection.collapsed(offset: 0));
    if (suggestions) {
      final field = _field(next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _active?.$1 == next.id) {
          _showManualSuggestions(field, commandsOnly: true);
        }
      });
    }
  }

  Future<void> _showBlockMenu(Block block, BuildContext anchor) async {
    final render = anchor.findRenderObject();
    final overlay = Overlay.of(context).context.findRenderObject();
    if (render is! RenderBox || overlay is! RenderBox) return;
    final origin = render.localToGlobal(
      Offset(0, render.size.height),
      ancestor: overlay,
    );
    final position = RelativeRect.fromSize(origin & Size.zero, overlay.size);
    final index = _indexes[block.id]!;
    AppMenuItem<T> item<T>(
      T value,
      String label, {
      bool enabled = true,
      bool? checked,
    }) => AppMenuItem(
      value: value,
      enabled: enabled,
      checked: checked,
      mouseCursor: WidgetStateMouseCursor.clickable,
      child: Text(context.tr(label)),
    );
    final choice = await showMenu<_BlockMenu>(
      context: context,
      position: position,
      items: [
        item(_BlockMenu.turnInto, 'Turn into'),
        item(_BlockMenu.duplicate, 'Duplicate'),
        item(_BlockMenu.up, 'Move up', enabled: index > 0),
        item(_BlockMenu.down, 'Move down', enabled: index + 1 < _blocks.length),
        item(_BlockMenu.copy, 'Copy as Markdown'),
        item(_BlockMenu.delete, 'Delete'),
      ],
    );
    if (!mounted || choice == null) return;
    final latest = _block(block.id);
    if (latest == null) return;
    switch (choice) {
      case _BlockMenu.turnInto:
        final type = await showMenu<BlockType>(
          context: context,
          position: position,
          items: [
            for (final type in BlockType.values)
              if (type != BlockType.html)
                item(type, type.label, checked: latest.type == type),
          ],
        );
        if (mounted && type != null && identical(_block(block.id), latest)) {
          _convertBlock(latest, type);
        }
      case _BlockMenu.duplicate:
        _duplicate(latest);
      case _BlockMenu.up:
        _move(block.id, _indexes[block.id]! - 1);
      case _BlockMenu.down:
        _move(block.id, _indexes[block.id]! + 2);
      case _BlockMenu.copy:
        _copyBlocks([latest]);
      case _BlockMenu.delete:
        _selectOnly(block.id);
        _removeSelected();
    }
  }

  bool _canEditTable(TableOp op) {
    final cell = _active?.$2;
    final table = _activeBlock?.table;
    return !widget.readOnly &&
        cell != null &&
        table != null &&
        op.allowedInRow(cell.$1) &&
        (op != TableOp.deleteColumn || table.aligns.length > 1);
  }

  void _editTable(TableOp op) {
    if (!_canEditTable(op)) return;
    final cell = _active!.$2!;
    final block = _activeBlock!;
    final table = block.table!;
    final rows = table.rows.map(List<RichText>.of).toList();
    final aligns = List.of(table.aligns);
    var (row, column) = cell;
    List<RichText> emptyRow() =>
        List.generate(aligns.length, (_) => RichText(''));
    switch (op) {
      case TableOp.rowAbove:
        rows.insert(row, emptyRow());
      case TableOp.rowBelow:
        rows.insert(++row, emptyRow());
      case TableOp.deleteRow:
        rows.removeAt(row);
        row = row.clamp(0, rows.length - 1);
      case TableOp.columnLeft || TableOp.columnRight:
        if (op == TableOp.columnRight) column++;
        for (final row in rows) {
          row.insert(column, RichText(''));
        }
        aligns.insert(column, TableAlign.none);
      case TableOp.deleteColumn:
        for (final row in rows) {
          row.removeAt(column);
        }
        aligns.removeAt(column);
        column = column.clamp(0, aligns.length - 1);
      case TableOp.alignLeft:
        aligns[column] = TableAlign.left;
      case TableOp.alignCenter:
        aligns[column] = TableAlign.center;
      case TableOp.alignRight:
        aligns[column] = TableAlign.right;
      case TableOp.format:
        break;
    }
    _replaceBlock(block.copy(table: TableData(rows, aligns)));
    _focusBlock(block.id, cell: (row, column));
  }

  void _moveCell({required bool backwards}) {
    var (row, column) = _active!.$2!;
    final block = _activeBlock!;
    final table = block.table!;
    column += backwards ? -1 : 1;
    if (column < 0) {
      if (row == 0) {
        // Shift+Tab in the first cell leaves the table upwards.
        final index = _indexes[block.id]!;
        if (index > 0) {
          final previous = _blocks[index - 1];
          _focusBlock(
            previous.id,
            selection: TextSelection.collapsed(
              offset: previous.text.text.length,
            ),
          );
        }
        return;
      }
      row--;
      column = table.aligns.length - 1;
    } else if (column >= table.aligns.length) {
      row++;
      column = 0;
      if (row == table.rows.length) _editTable(TableOp.rowBelow);
    }
    _focusBlock(
      block.id,
      cell: (row, column),
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  /// Moves to the same column one row up or down; past the first or last
  /// row the caret leaves the table, adding a paragraph below if needed.
  void _moveCellRow({required bool up, double? caretX}) {
    var (row, column) = _active!.$2!;
    final block = _activeBlock!;
    final table = block.table!;
    row += up ? -1 : 1;
    if (row >= 0 && row < table.rows.length) {
      _focusBlock(
        block.id,
        cell: (row, column),
        selection: TextSelection.collapsed(
          offset: up ? table.rows[row][column].text.length : 0,
        ),
      );
      return;
    }
    final index = _indexes[block.id]!;
    final next = index + (up ? -1 : 1);
    if (next >= 0 && next < _blocks.length) {
      _focusBlock(_blocks[next].id, caretX: caretX, lastLine: up);
    } else if (!up) {
      _appendAfter(block, suggestions: false);
    }
  }

  Future<void> _editRaw(Block block) async {
    final value = await _prompt(
      title: 'Edit source',
      initial: block.source ?? '',
      multiline: true,
    );
    if (!mounted || value == null || !identical(_block(block.id), block)) {
      return;
    }
    final parsed = parseBlocks(value);
    _remember();
    final index = _indexes[block.id]!;
    _blocks.replaceRange(index, index + 1, [
      for (final (i, next) in parsed.indexed)
        next.copy(
          id: i == 0 ? block.id : null,
          gap: i == 0 ? block.gap : next.gap,
          trailing: i == parsed.length - 1 ? block.trailing : '',
          dirty: false,
        ),
    ]);
    _structureChanged();
    _focusBlock(_blocks[index].id);
  }

  Future<String?> _prompt({
    required String title,
    required String initial,
    bool multiline = false,
  }) => showDialog<String>(
    context: context,
    builder: (_) =>
        _BlockPrompt(title: title, initial: initial, multiline: multiline),
  );

  void _chooseLanguage(String id, String language) {
    final current = _block(id);
    if (current == null || current.language == language || widget.readOnly) {
      return;
    }
    _replaceBlock(current.copy(language: language));
    _focusBlock(id);
  }

  Future<void> _editLink() async {
    final field = _activeField;
    final c = field?.controller;
    if (c == null || field == null || !c.selection.isValid || widget.readOnly) {
      return;
    }
    var range = c.selection;
    final existing =
        c.linkAt(range.start) ??
        (range.start > 0 ? c.linkAt(range.start - 1) : null);
    final wiki = existing?.wiki;
    if (existing != null && (range.isCollapsed || wiki != null)) {
      range = TextSelection(
        baseOffset: existing.start,
        extentOffset: existing.end,
      );
    }
    final original = c.rich;
    final value = await _prompt(
      title: wiki == null ? 'Link URL' : 'Link to note',
      initial: wiki ?? existing?.href ?? '',
    );
    if (!mounted ||
        value == null ||
        _activeField != field ||
        !identical(c.rich, original)) {
      return;
    }
    final url = value.trim();
    if (wiki != null) {
      if (url.isNotEmpty && range.textInside(c.text) == wiki && url != wiki) {
        c.replace(
          range.start,
          range.end,
          RichText(url, [
            for (final mark in c.marks)
              if (mark.type != MarkType.link &&
                  mark.start <= range.start &&
                  mark.end >= range.end)
                mark.range(0, url.length),
            Mark(0, url.length, MarkType.link, wiki: url),
          ]),
        );
      } else {
        c.setMark(MarkType.link, wiki: url, remove: url.isEmpty, range: range);
      }
    } else if (range.isCollapsed && url.isNotEmpty) {
      c.replace(
        range.start,
        range.end,
        RichText(url, [Mark(0, url.length, MarkType.link, href: url)]),
      );
    } else {
      c.setMark(MarkType.link, href: url, remove: url.isEmpty, range: range);
    }
    field.focus.requestFocus();
  }

  void _openLink(Mark mark, String text) {
    final renderer = widget.renderer;
    if (mark.footnote case final id?) {
      final pattern = RegExp(r'^ {0,3}\[\^' + RegExp.escape(id) + r'\]:');
      for (final block in _blocks) {
        if (block.type == BlockType.raw &&
            pattern.hasMatch(block.source ?? '')) {
          unawaited(_reveal(block.id));
          return;
        }
      }
      return;
    }
    var href = mark.href;
    if (mark.wiki case final title?) {
      final id = title.startsWith('id:')
          ? title.substring(3)
          : renderer.resolveNoteId(title);
      href = id == null
          ? 'markbit://create/${Uri.encodeComponent(title)}'
          : 'markbit://note/${Uri.encodeComponent(id)}';
    }
    unawaited(renderer.onTapLink(context, text, href, ''));
  }
}
