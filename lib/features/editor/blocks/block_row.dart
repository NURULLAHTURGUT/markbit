part of 'block_editor.dart';

class _BlockRow extends StatefulWidget {
  const _BlockRow({
    super.key,
    required this.editor,
    required this.block,
    required this.sheet,
  });

  final BlockEditorState editor;
  final Block block;
  final MarkdownStyleSheet sheet;

  @override
  State<_BlockRow> createState() => _BlockRowState();
}

class _BlockRowState extends State<_BlockRow> {
  bool _hover = false;
  bool? _dropBefore;
  final _imageBytes = <String, Uint8List>{};

  BlockEditorState get editor => widget.editor;
  Block get block => widget.block;
  bool get readOnly => editor.widget.readOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final type = block.type;
    final index = editor._indexes[block.id] ?? 0;
    final previous = index > 0 && index - 1 < editor._blocks.length
        ? editor._blocks[index - 1]
        : null;
    // Items of one list sit tight; everything else gets air when the kind
    // of content changes (list → text, text → table, quote, code…).
    bool roomy(BlockType t) => const {
      BlockType.quote,
      BlockType.table,
      BlockType.code,
      BlockType.html,
      BlockType.divider,
      BlockType.image,
      BlockType.raw,
    }.contains(t);
    final groupGap =
        previous == null ||
            (previous.type.isList && type.isList) ||
            (previous.type == BlockType.paragraph &&
                type == BlockType.paragraph)
        ? 0.0
        : roomy(type) || roomy(previous.type)
        ? Sp.md
        : Sp.sm;
    final top = switch (type) {
      BlockType.heading1 => Sp.xl,
      BlockType.heading2 => 18.0,
      BlockType.heading3 => Sp.md,
      _ => groupGap,
    };
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: DragTarget<String>(
        onWillAcceptWithDetails: (details) =>
            !readOnly && details.data != block.id,
        onMove: (details) {
          final box = context.findRenderObject();
          if (box is! RenderBox) return;
          final before =
              box.globalToLocal(details.offset).dy < box.size.height / 2;
          if (before != _dropBefore) setState(() => _dropBefore = before);
        },
        onLeave: (_) => setState(() => _dropBefore = null),
        onAcceptWithDetails: (details) {
          editor._move(
            details.data,
            editor._indexes[block.id]! + (_dropBefore == false ? 1 : 0),
          );
          setState(() => _dropBefore = null);
        },
        builder: (context, candidates, _) => Stack(
          children: [
            ListenableBuilder(
              listenable: editor._selectionChanges,
              builder: (context, content) {
                // Blocks without their own text inside a cross-block text
                // selection are shaded whole.
                final selected =
                    editor._selected.contains(block.id) ||
                    (type == BlockType.table || !type.hasText) &&
                        editor._inSpan(block.id);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected ? p.accent.withValues(alpha: .12) : null,
                    borderRadius: BorderRadius.circular(Rad.sm),
                    border: selected && type == BlockType.image
                        ? Border.all(color: p.accent)
                        : null,
                  ),
                  child: content,
                );
              },
              child: Padding(
                padding: EdgeInsets.only(
                  top: top,
                  bottom: type.isList
                      ? 2
                      : type.isHeading
                      ? Sp.xs
                      : Rad.sm,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Also shown while the block is selected, so keyboard
                    // users see which block the block shortcuts act on.
                    ListenableBuilder(
                      listenable: editor._selectionChanges,
                      builder: (context, _) => SizedBox(
                        width: NoteColumn.gutter,
                        child:
                            !readOnly &&
                                (_hover || editor._selected.contains(block.id))
                            ? _gutter(context)
                            : null,
                      ),
                    ),
                    if (block.indent > 0) SizedBox(width: block.indent * Sp.lg),
                    if (type.isList) _marker(context),
                    Expanded(child: _content(context)),
                  ],
                ),
              ),
            ),
            if (candidates.isNotEmpty && _dropBefore != null)
              Positioned(
                top: _dropBefore! ? 0 : null,
                bottom: _dropBefore! ? null : 0,
                left: NoteColumn.gutter,
                right: 0,
                child: IgnorePointer(
                  child: ColoredBox(
                    color: p.accent,
                    child: const SizedBox(height: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _gutter(BuildContext context) => Row(
    children: [
      _gutterButton(
        context,
        LucideIcons.plus,
        'Add block',
        () => editor._appendAfter(block, suggestions: true),
      ),
      Builder(
        builder: (anchor) => Draggable<String>(
          data: block.id,
          maxSimultaneousDrags: 1,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            color: context.palette.editorBg,
            borderRadius: BorderRadius.circular(Rad.sm),
            child: Padding(
              padding: const EdgeInsets.all(Sp.sm),
              child: Text(context.tr(block.type.label)),
            ),
          ),
          child: _gutterButton(
            anchor,
            LucideIcons.gripVertical,
            'Block actions',
            () => editor._showBlockMenu(block, anchor),
          ),
        ),
      ),
    ],
  );

  Widget _gutterButton(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback action,
  ) => Tooltip(
    message: context.tr(label),
    child: AppPressable(
      onTap: action,
      builder: (context, state) => Container(
        width: 22,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: state.hover ? context.palette.menuHover : null,
          borderRadius: BorderRadius.circular(Rad.sm),
        ),
        child: Icon(
          icon,
          size: Density.icon,
          color: context.palette.iconTertiary,
        ),
      ),
    ),
  );

  Widget _marker(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      width: 24,
      height: editor.widget.fontSize * 1.6,
      child: switch (block.type) {
        BlockType.todo => Align(
          alignment: Alignment.centerLeft,
          child: AppCheckbox(
            value: block.checked,
            semanticLabel: context.tr('Toggle task'),
            onChanged: readOnly ? null : (_) => editor._toggleBlockTask(block),
          ),
        ),
        BlockType.numbered => Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: Sp.xs),
            child: Text(
              editor._numbers[block.id] ?? '1.',
              style: widget.sheet.p?.copyWith(
                color: p.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        _ => Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(left: Sp.xs),
            width: block.indent >= 2 ? 5 : 6,
            height: block.indent >= 2 ? 5 : 6,
            decoration: BoxDecoration(
              shape: block.indent >= 2 ? BoxShape.rectangle : BoxShape.circle,
              color: block.indent == 1 ? null : p.textMuted,
              border: block.indent == 1 ? Border.all(color: p.textMuted) : null,
            ),
          ),
        ),
      },
    );
  }

  Widget _content(BuildContext context) {
    final p = context.palette;
    final type = block.type;
    if (type.isCodeLike) return _code(context);
    if (type == BlockType.table) return _table(context);
    if (type == BlockType.divider) {
      final line = Padding(
        padding: const EdgeInsets.symmetric(vertical: Sp.md),
        child: ColoredBox(
          color: p.border,
          child: const SizedBox(height: 1, width: double.infinity),
        ),
      );
      return readOnly
          ? line
          : AppPressable(
              onTap: () => editor._selectOnly(block.id),
              builder: (_, _) => line,
            );
    }
    if (!type.hasText) return _rendered(context);
    final body = widget.sheet.p!.copyWith(
      fontFamily: AppTheme.uiFont,
      height: 1.6,
      color: block.checked ? p.textMuted : p.text,
      decoration: block.checked
          ? TextDecoration.lineThrough
          : TextDecoration.none,
    );
    final style =
        switch (type) {
          BlockType.heading1 => widget.sheet.h1!,
          BlockType.heading2 => widget.sheet.h2!,
          BlockType.heading3 => widget.sheet.h3!,
          BlockType.heading4 => widget.sheet.h4!,
          BlockType.heading5 => widget.sheet.h5!,
          BlockType.heading6 => widget.sheet.h6!,
          _ => body,
        }.copyWith(
          fontFamily: AppTheme.uiFont,
          color: type == BlockType.heading6 ? p.textMuted : body.color,
        );
    final placeholder = switch (type) {
      BlockType.paragraph => "Type '/' for commands",
      BlockType.heading1 ||
      BlockType.heading2 ||
      BlockType.heading3 ||
      BlockType.heading4 ||
      BlockType.heading5 ||
      BlockType.heading6 => type.label,
      BlockType.todo => 'To-do',
      BlockType.bulleted || BlockType.numbered => 'List',
      BlockType.quote => 'Empty quote',
      _ => null,
    };
    final field = _editable(context, style, hint: placeholder);
    if (type == BlockType.todo) return _withTask(context, field);
    if (type != BlockType.quote) return field;
    final target = editor._field(block);
    return ListenableBuilder(
      listenable: Listenable.merge([target.controller, target.focus]),
      builder: (context, _) {
        final header = CalloutHeader.parse(
          target.controller.text.split('\n').first,
        );
        if (header == null) return _plainQuote(context, field);
        final color = header.type.tint(p);
        return Stack(
          children: [
            Offstage(
              offstage: !target.focus.hasFocus,
              child: CalloutFrame(
                type: header.type,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(header.type.icon, color: color, size: Density.icon),
                    const SizedBox(width: Sp.sm),
                    Expanded(child: field),
                    if (header.fold != CalloutFold.fixed)
                      Icon(
                        LucideIcons.chevronDown,
                        color: color,
                        size: Density.icon,
                      ),
                  ],
                ),
              ),
            ),
            if (!target.focus.hasFocus)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: readOnly ? null : () => editor._focusBlock(block.id),
                child: _rendered(
                  context,
                  sourceText: serializeBlock(
                    block.copy(text: target.controller.rich),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The date, priority and repeat rule of a task, right after its text.
  Widget _withTask(BuildContext context, Widget field) {
    final meta = TaskMeta.parse(block.task);
    if (meta == null || meta.isEmpty) return field;
    final line = MediaQuery.textScalerOf(
      context,
    ).scale(editor.widget.fontSize * 1.6);
    final chips = ConstrainedBox(
      constraints: BoxConstraints(minHeight: line),
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: TaskMetaChips(
          meta: meta,
          done: block.checked,
          onChanged: readOnly
              ? null
              : (meta) => editor._changeTaskMeta(block, meta),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 340
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [field, chips],
            )
          : Stack(
              children: [
                if (!readOnly)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => editor._focusBlock(
                        block.id,
                        selection: TextSelection.collapsed(
                          offset: editor._field(block).controller.text.length,
                        ),
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Sp.sm,
                  children: [
                    Flexible(child: IntrinsicWidth(stepWidth: 1, child: field)),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .6,
                      ),
                      child: chips,
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _plainQuote(BuildContext context, Widget field) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: p.accent.withValues(alpha: .6), width: 3),
        ),
      ),
      child: Padding(padding: const EdgeInsets.only(left: 14), child: field),
    );
  }

  Widget _editable(
    BuildContext context,
    TextStyle style, {
    _Cell? cell,
    String? hint,
    TextAlign align = TextAlign.start,
  }) {
    final field = editor._field(block, cell);
    final c = field.controller;
    field.focus.canRequestFocus = !readOnly;
    field.focus.skipTraversal = readOnly;
    final p = context.palette;
    if (readOnly) {
      return _LinkField(
        editor: editor,
        field: field,
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Text.rich(
            c.buildTextSpan(
              context: context,
              style: style,
              withComposing: false,
            ),
            key: field.key,
            textAlign: align,
          ),
        ),
      );
    }
    return CompositedTransformTarget(
      link: field.layer,
      child: _LinkField(
        editor: editor,
        field: field,
        child: ListenableBuilder(
          listenable: field.focus,
          builder: (_, _) => TextField(
            key: field.key,
            controller: c,
            focusNode: field.focus,
            readOnly: readOnly,
            enableInteractiveSelection: !readOnly,
            maxLines: null,
            textAlign: align,
            textInputAction: TextInputAction.newline,
            style: style,
            cursorColor: p.accent,
            mouseCursor: MouseCursor.defer,
            scrollPadding: const EdgeInsets.all(Sp.xl),
            onTap: editor._clearSearch,
            // Right-click opens the Obsidian-style menu (format, block
            // type, insert, clipboard) instead of the bare system toolbar.
            contextMenuBuilder: (context, state) => TextMenuLayer(
              child: _BlockContextMenu(
                editor: editor,
                field: field,
                anchor: overlayPoint(
                  context,
                  state.contextMenuAnchors.primaryAnchor,
                ),
                close: state.hideToolbar,
              ),
            ),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              focusedBorder: InputBorder.none,
              enabledBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              filled: false,
              contentPadding: EdgeInsets.zero,
              hintText: field.focus.hasFocus && hint != null
                  ? context.tr(hint)
                  : null,
              // Muted rather than faint: the hint must stay readable on the
              // light theme's white page (WCAG AA for small text).
              hintStyle: style.copyWith(color: p.textMuted),
            ),
          ),
        ),
      ),
    );
  }

  Widget _table(BuildContext context) {
    final table = block.table ?? TableData.empty();
    final p = context.palette;
    // Wide tables keep readable columns and scroll sideways instead of
    // squeezing every column into the note width.
    const minColumn = 120.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = table.aligns.length * minColumn;
        final grid = _tableGrid(context, table, p);
        if (!constraints.hasBoundedWidth || width <= constraints.maxWidth) {
          return grid;
        }
        return SingleChildScrollView(
          key: ValueKey('live-table-scroll-${block.id}'),
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: width, child: grid),
        );
      },
    );
  }

  Widget _tableGrid(BuildContext context, TableData table, AppPalette p) {
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder.all(
        color: p.border,
        borderRadius: BorderRadius.circular(Rad.xs),
      ),
      children: [
        for (final (row, cells) in table.rows.indexed)
          TableRow(
            decoration: row == 0 ? BoxDecoration(color: p.codeBg) : null,
            children: [
              for (var col = 0; col < cells.length; col++)
                Padding(
                  key: ValueKey('live-cell-$row-$col'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: Sp.sm,
                    vertical: Sp.xs,
                  ),
                  child: _editable(
                    context,
                    (row == 0
                            ? widget.sheet.tableHead!
                            : widget.sheet.tableBody!)
                        .copyWith(fontFamily: AppTheme.uiFont, height: 1.6),
                    cell: (row, col),
                    align: switch (table.aligns[col]) {
                      TableAlign.center => TextAlign.center,
                      TableAlign.right => TextAlign.right,
                      _ => TextAlign.start,
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _code(BuildContext context) {
    final p = context.palette;
    final html = block.type == BlockType.html;
    final language = html ? null : Languages.find(block.language);
    final wrap = !editor._wrapDisabled.contains(block.id);
    final style = AppTheme.mono(
      size: editor.widget.fontSize * .9,
      color: p.text,
      height: 1.55,
    );
    Widget content = _editable(context, style);
    if (!wrap) {
      final c = editor._field(block).controller;
      content = LayoutBuilder(
        builder: (context, constraints) => ListenableBuilder(
          listenable: c,
          child: _editable(context, style),
          builder: (context, child) {
            final painter = TextPainter(
              text: TextSpan(text: c.text, style: style),
              textDirection: Directionality.of(context),
            )..layout();
            final width = (painter.width + Sp.lg).clamp(
              constraints.maxWidth,
              double.infinity,
            );
            painter.dispose();
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: width, child: child),
            );
          },
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.codeBg,
        borderRadius: BorderRadius.circular(Rad.md),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Sp.lg,
              CodeBlockHeader.stripHeight + Sp.lg,
              Sp.lg,
              Sp.lg,
            ),
            child: content,
          ),
          Positioned(
            top: Sp.sm,
            right: Sp.sm,
            left: Sp.sm,
            child: Align(
              alignment: Alignment.centerRight,
              child: CodeBlockHeader(
                language: html ? block.type.label : block.language,
                onLanguage: readOnly || html
                    ? null
                    : (chosen) => editor._chooseLanguage(block.id, chosen),
                onCopy: () async {
                  await Clipboard.setData(
                    ClipboardData(text: editor._block(block.id)!.text.text),
                  );
                  if (context.mounted) {
                    showToast(context, context.tr('Code copied'));
                  }
                },
                wrap: wrap,
                onToggleWrap: () => setState(() {
                  if (wrap) {
                    editor._wrapDisabled.add(block.id);
                  } else {
                    editor._wrapDisabled.remove(block.id);
                  }
                }),
                busy: editor.widget.runnerBusy,
                onRun: language?.runnable == true
                    ? () => editor.widget.renderer.onRun(
                        language!.id,
                        editor._block(block.id)!.text.text,
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _textButton(
    BuildContext context,
    String label,
    VoidCallback? action,
  ) => AppPressable(
    onTap: action,
    builder: (context, state) => Container(
      padding: const EdgeInsets.symmetric(horizontal: Sp.sm, vertical: Sp.xs),
      decoration: BoxDecoration(
        color: state.hover ? context.palette.menuHover : null,
        borderRadius: BorderRadius.circular(Rad.sm),
      ),
      child: Text(
        context.tr(label),
        style: TextStyle(
          color: context.palette.textMuted,
          fontSize: Fs.caption,
        ),
      ),
    ),
  );

  Widget _rendered(BuildContext context, {String? sourceText}) {
    final source = sourceText ?? block.source ?? '';
    final original = editor.widget.renderer;
    final p = context.palette;
    int line() {
      editor._flushDocument();
      return editor._position(block.id)?.line ?? 0;
    }

    final renderer = MarkdownRenderer(
      noteId: original.noteId,
      images: original.images,
      imageBytes: _imageBytes,
      attachments: original.attachments,
      resolveNoteId: original.resolveNoteId,
      onOpenNote: original.onOpenNote,
      onCreateNote: original.onCreateNote,
      onRun: original.onRun,
      footnoteNumbers: {
        for (final item in editor._documentFootnotes) item.label: item.number,
      },
      onToggleTask: original.onToggleTask == null
          ? null
          : (at, checked) => original.onToggleTask!(line() + at, checked),
      onTaskMeta: readOnly ? null : original.onTaskMeta,
      onEditImage: readOnly || original.onEditImage == null
          ? null
          : (uri, title, at, occurrence, layout) => original.onEditImage!(
              uri,
              title,
              line() + at,
              occurrence,
              layout,
            ),
      onSelectImage: readOnly || block.type != BlockType.image
          ? null
          : () => editor._selectOnly(block.id),
      imageSelectionChanges: editor._selectionChanges,
      isImageSelected: () => editor._selected.contains(block.id),
      onResizeImage: readOnly || block.type != BlockType.image
          ? null
          : (uri, alt, options) {
              final current = editor._block(block.id);
              if (current == null || current.source != source) return;
              final next = options.markdown(uri, alt);
              if (next != source) {
                editor._replaceBlock(current.copy(source: next));
              }
            },
      onImageResizeActivity: (active) {
        editor._resizingImage = active;
        if (active) editor._resetPointer();
      },
      onEditVisual: readOnly || original.onEditVisual == null
          ? null
          : (segment) {
              final start = line();
              original.onEditVisual!(
                CodeSegment(
                  segment.info,
                  segment.code,
                  start + segment.startLine,
                  start + segment.endLine,
                ),
              );
            },
    );
    final prepared = prepareMarkdown(source.replaceAll('\r\n', '\n'));
    final isMetadata =
        source.startsWith('---\n') ||
        source.startsWith('---\r\n') ||
        RegExp(r'^ {0,3}\[[^^\]]+\]:').hasMatch(source);
    final rendered = isMetadata
        ? Text(
            context.tr('Document metadata'),
            style: widget.sheet.p?.copyWith(color: p.textMuted),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final segment in splitSegments(prepared.body))
                if (segment is! TextSegment || segment.text.trim().isNotEmpty)
                  renderer.buildSegment(context, segment, widget.sheet),
              if (prepared.footnotes.isNotEmpty)
                FootnotesSection(
                  footnotes: [
                    for (final note in prepared.footnotes)
                      editor._documentFootnotes
                              .where((item) => item.label == note.label)
                              .firstOrNull ??
                          note,
                  ],
                  buildText: (text) => renderer.prose(
                    context,
                    TextSegment(text, 0, 0),
                    widget.sheet,
                  ),
                  onBack: (note) {
                    final position = editor._positions
                        .where((item) => item.line <= note.refLine)
                        .lastOrNull;
                    if (position != null) {
                      unawaited(editor._reveal(position.block.id));
                    }
                  },
                ),
            ],
          );
    if (readOnly || block.type != BlockType.raw) return rendered;
    return Stack(
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => editor._selectOnly(block.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Density.row),
              child: rendered,
            ),
          ),
        ),
        // Shown on hover and while selected, so it is reachable from the
        // keyboard too (Enter on a selected block opens it as well).
        ListenableBuilder(
          listenable: editor._selectionChanges,
          // Fenced blocks (charts, diagrams, math) bring their own edit
          // button in that corner, so selection alone does not show it.
          builder: (context, _) =>
              _hover ||
                  editor._selected.contains(block.id) &&
                      !(block.source ?? '').trimLeft().startsWith('```')
              ? Positioned(
                  top: 0,
                  right: 0,
                  child: _textButton(
                    context,
                    'Edit source',
                    () => editor._editRaw(block),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
