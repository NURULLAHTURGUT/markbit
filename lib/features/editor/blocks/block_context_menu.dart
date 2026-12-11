part of 'block_editor.dart';

IconData _blockTypeIcon(BlockType type) => switch (type) {
  BlockType.paragraph => LucideIcons.type,
  BlockType.heading1 => LucideIcons.heading1,
  BlockType.heading2 => LucideIcons.heading2,
  BlockType.heading3 => LucideIcons.heading3,
  BlockType.heading4 ||
  BlockType.heading5 ||
  BlockType.heading6 => LucideIcons.hash,
  BlockType.bulleted => LucideIcons.list,
  BlockType.numbered => LucideIcons.listOrdered,
  BlockType.todo => LucideIcons.squareCheck,
  BlockType.quote => LucideIcons.quote,
  BlockType.code => LucideIcons.braces,
  BlockType.html || BlockType.raw => LucideIcons.codeXml,
  BlockType.divider => LucideIcons.minus,
  BlockType.image => LucideIcons.imagePlus,
  BlockType.table => LucideIcons.table,
};

/// Note-level actions available to the Live editor's context menu.
class BlockMenuActions {
  const BlockMenuActions({
    this.onTextColor,
    this.onFontSize,
    this.onFontFamily,
    this.onInsertTable,
    this.onInsertGallery,
    this.onAttachFile,
    this.onInsertVisual,
    this.onLinkNote,
    this.onFind,
    this.onReplace,
  });

  final VoidCallback? onTextColor, onFontSize, onFontFamily, onInsertTable;
  final VoidCallback? onInsertGallery, onAttachFile, onFind, onReplace;
  final ValueChanged<VisualKind>? onInsertVisual;
  final VoidCallback? onLinkNote;
}

/// Row, column and alignment commands shared by both editor menus.
const blockTableActions = [
  (TableOp.rowAbove, LucideIcons.arrowUpToLine, 'Add row above'),
  (TableOp.rowBelow, LucideIcons.arrowDownToLine, 'Add row below'),
  (TableOp.columnLeft, LucideIcons.chevronFirst, 'Add column left'),
  (TableOp.columnRight, LucideIcons.chevronLast, 'Add column right'),
  (TableOp.deleteRow, LucideIcons.circleMinus, 'Delete row'),
  (TableOp.deleteColumn, LucideIcons.circleMinus, 'Delete column'),
  (TableOp.alignLeft, LucideIcons.alignLeft, 'Align column left'),
  (TableOp.alignCenter, LucideIcons.alignCenter, 'Align column center'),
  (TableOp.alignRight, LucideIcons.alignRight, 'Align column right'),
  (TableOp.format, LucideIcons.wandSparkles, 'Tidy table'),
];

/// One row of the right-click menu: an action, a submenu or a divider.
class _MenuEntry {
  const _MenuEntry(
    this.label, {
    this.icon,
    this.shortcut,
    this.onTap,
    this.children,
  }) : divider = false;
  const _MenuEntry.divider()
    : label = '',
      icon = null,
      shortcut = null,
      onTap = null,
      children = null,
      divider = true;

  final String label;
  final IconData? icon;
  final String? shortcut;
  final VoidCallback? onTap;
  final List<_MenuEntry>? children;
  final bool divider;
}

/// Obsidian-style right-click menu for a rich-text block: links, formatting,
/// block type, inserts and the clipboard, with cascading submenus.
class _BlockContextMenu extends StatefulWidget {
  const _BlockContextMenu({
    required this.editor,
    required this.field,
    required this.anchor,
    required this.close,
  });

  final BlockEditorState editor;
  final _BlockField field;
  final Offset anchor;
  final VoidCallback close;

  @override
  State<_BlockContextMenu> createState() => _BlockContextMenuState();
}

class _BlockContextMenuState extends State<_BlockContextMenu> {
  static const _width = 248.0;
  static const _rowHeight = 30.0;
  static const _gap = 9.0;
  static const _pad = Sp.xs;

  static const _maxDepth = 4;

  /// Index of the open submenu row at each level, outermost first.
  List<int> _path = const [];
  Timer? _hover;
  final _scrolls = List.generate(_maxDepth, (_) => ScrollController());

  @override
  void dispose() {
    _hover?.cancel();
    for (final scroll in _scrolls) {
      scroll.dispose();
    }
    super.dispose();
  }

  /// Keeps the submenus open up to [level] and opens [index] below it.
  void _openAt(int level, int? index) {
    final next = [
      ..._path.take(level),
      if (index != null && level + 1 < _maxDepth) index,
    ];
    if (next.join('/') != _path.join('/')) setState(() => _path = next);
  }

  void _run(VoidCallback action) {
    widget.close();
    action();
  }

  List<_MenuEntry> _entries(BuildContext context) {
    final config = widget.editor.widget;
    final editor = config.handle;
    final actions = config.menuActions;
    final field = widget.field;
    final controller = field.controller;
    final mod = PlatformMod.label;
    final calloutText = context.tr('Text');
    final toggleSummary = context.tr('Summary');
    final inTable =
        editor.target?.table == true &&
        identical(editor.target?.controller, controller);
    String shortcut(AppShortcut action) =>
        (config.shortcuts[action] ?? action.defaultCombo).label;
    _MenuEntry turnInto(BlockType type) => _MenuEntry(
      context.tr(type.label),
      icon: _blockTypeIcon(type),
      onTap: inTable ? null : () => editor.convert(type),
    );
    return [
      _MenuEntry(
        context.tr('Undo'),
        icon: LucideIcons.undo2,
        shortcut: '$mod+Z',
        onTap: editor.canUndo ? editor.undo : null,
      ),
      _MenuEntry(
        context.tr('Redo'),
        icon: LucideIcons.redo2,
        shortcut: '$mod+Y',
        onTap: editor.canRedo ? editor.redo : null,
      ),
      const _MenuEntry.divider(),
      _MenuEntry(
        context.tr('Add link'),
        icon: LucideIcons.link,
        shortcut: shortcut(AppShortcut.insertLink),
        onTap: editor.link,
      ),
      const _MenuEntry.divider(),
      _MenuEntry(
        context.tr('Formatting'),
        icon: LucideIcons.paintbrush,
        children: [
          _MenuEntry(
            context.tr('Bold'),
            icon: LucideIcons.bold,
            shortcut: shortcut(AppShortcut.bold),
            onTap: () => editor.mark(MarkType.bold),
          ),
          _MenuEntry(
            context.tr('Italic'),
            icon: LucideIcons.italic,
            shortcut: shortcut(AppShortcut.italic),
            onTap: () => editor.mark(MarkType.italic),
          ),
          _MenuEntry(
            context.tr('Strikethrough'),
            icon: LucideIcons.strikethrough,
            shortcut: shortcut(AppShortcut.strike),
            onTap: () => editor.mark(MarkType.strike),
          ),
          _MenuEntry(
            context.tr('Highlight'),
            icon: LucideIcons.highlighter,
            shortcut: shortcut(AppShortcut.highlight),
            onTap: () => editor.mark(MarkType.highlight),
          ),
          _MenuEntry(
            context.tr('Inline code'),
            icon: LucideIcons.code,
            shortcut: shortcut(AppShortcut.inlineCode),
            onTap: () => editor.mark(MarkType.code),
          ),
          _MenuEntry(
            context.tr('Clear formatting'),
            icon: LucideIcons.eraser,
            onTap: editor.clearFormatting,
          ),
          if (actions?.onTextColor != null ||
              actions?.onFontSize != null ||
              actions?.onFontFamily != null)
            const _MenuEntry.divider(),
          if (actions?.onTextColor case final run?)
            _MenuEntry(
              context.tr('Text color…'),
              icon: LucideIcons.baseline,
              onTap: run,
            ),
          if (actions?.onFontSize case final run?)
            _MenuEntry(
              context.tr('Font size…'),
              icon: LucideIcons.aLargeSmall,
              onTap: run,
            ),
          if (actions?.onFontFamily case final run?)
            _MenuEntry(
              context.tr('Font family…'),
              icon: LucideIcons.type,
              onTap: run,
            ),
        ],
      ),
      _MenuEntry(
        context.tr('Paragraph'),
        icon: LucideIcons.pilcrow,
        children: [
          turnInto(BlockType.paragraph),
          _MenuEntry(
            context.tr('Heading'),
            icon: LucideIcons.heading,
            children: [
              for (final type in [
                BlockType.heading1,
                BlockType.heading2,
                BlockType.heading3,
                BlockType.heading4,
                BlockType.heading5,
                BlockType.heading6,
              ])
                turnInto(type),
              const _MenuEntry.divider(),
              _MenuEntry(
                context.tr('Heading (cycle H1–H3)'),
                icon: LucideIcons.repeat,
                onTap: editor.cycleHeading,
              ),
            ],
          ),
          _MenuEntry(
            context.tr('List'),
            icon: LucideIcons.list,
            children: [
              turnInto(BlockType.bulleted),
              turnInto(BlockType.numbered),
              turnInto(BlockType.todo),
              const _MenuEntry.divider(),
              _MenuEntry(
                context.tr('Toggle task'),
                icon: LucideIcons.squareCheck,
                shortcut: shortcut(AppShortcut.toggleTask),
                onTap: editor.toggleTask,
              ),
            ],
          ),
          turnInto(BlockType.quote),
          _MenuEntry(
            context.tr('Code'),
            icon: LucideIcons.codeXml,
            children: [
              turnInto(BlockType.code),
              turnInto(BlockType.html),
              turnInto(BlockType.raw),
            ],
          ),
          const _MenuEntry.divider(),
          _MenuEntry(
            context.tr('Indent'),
            icon: LucideIcons.indentIncrease,
            onTap: editor.canIndentList ? editor.indentList : null,
          ),
          _MenuEntry(
            context.tr('Outdent'),
            icon: LucideIcons.indentDecrease,
            onTap: editor.canIndentList
                ? () => editor.indentList(outdent: true)
                : null,
          ),
        ],
      ),
      _MenuEntry(
        context.tr('Insert'),
        icon: LucideIcons.listPlus,
        children: [
          if (actions?.onInsertTable case final run?)
            _MenuEntry(
              context.tr('Insert table…'),
              icon: LucideIcons.table,
              onTap: run,
            ),
          if (config.onInsertImage case final run?)
            _MenuEntry(
              context.tr('Insert image'),
              icon: LucideIcons.imagePlus,
              onTap: run,
            ),
          if (actions?.onInsertGallery case final run?)
            _MenuEntry(
              context.tr('Add images side by side'),
              icon: LucideIcons.images,
              onTap: run,
            ),
          if (actions?.onAttachFile case final run?)
            _MenuEntry(
              context.tr('Attach file'),
              icon: LucideIcons.paperclip,
              onTap: run,
            ),
          _MenuEntry(
            context.tr('Divider'),
            icon: LucideIcons.minus,
            onTap: () => editor.insertBlock('---'),
          ),
          const _MenuEntry.divider(),
          _MenuEntry(
            context.tr('Code block'),
            icon: LucideIcons.codeXml,
            onTap: () => editor.insertBlock('```\n\n```'),
          ),
          _MenuEntry(
            context.tr('Math'),
            icon: LucideIcons.sigma,
            children: [
              _MenuEntry(
                context.tr('Inline math'),
                icon: LucideIcons.sigma,
                onTap: editor.inlineMath,
              ),
              _MenuEntry(
                context.tr('Math block'),
                icon: LucideIcons.squareFunction,
                onTap: editor.mathBlock,
              ),
            ],
          ),
          _MenuEntry(
            context.tr('Diagram'),
            icon: LucideIcons.workflow,
            children: [
              if (actions?.onInsertVisual case final run?) ...[
                _MenuEntry(
                  context.tr('Chart'),
                  icon: LucideIcons.chartColumn,
                  onTap: () => run(VisualKind.chart),
                ),
                _MenuEntry(
                  context.tr('Mind map'),
                  icon: LucideIcons.listTree,
                  onTap: () => run(VisualKind.mindmap),
                ),
                const _MenuEntry.divider(),
              ],
              for (final template in MermaidTemplate.values)
                _MenuEntry(
                  context.tr(template.label),
                  icon: LucideIcons.workflow,
                  onTap: () => editor.insertBlock(template.markdown),
                ),
            ],
          ),
          _MenuEntry(
            context.tr('Callout'),
            icon: LucideIcons.stickyNote,
            children: [
              for (final type in CalloutType.values)
                _MenuEntry(
                  context.tr(type.label),
                  icon: type.icon,
                  onTap: () => editor.callout(
                    CalloutHeader(type, CalloutFold.fixed, ''),
                    calloutText,
                  ),
                ),
            ],
          ),
          _MenuEntry(
            context.tr('Toggle'),
            icon: LucideIcons.chevronsUpDown,
            onTap: () => editor.callout(
              CalloutHeader(
                CalloutType.note,
                CalloutFold.collapsed,
                toggleSummary,
              ),
              calloutText,
            ),
          ),
          const _MenuEntry.divider(),
          _MenuEntry(
            context.tr('Link to note'),
            icon: LucideIcons.fileSymlink,
            onTap: actions?.onLinkNote ?? () => editor.noteLinks(const []),
          ),
          _MenuEntry(
            context.tr('Footnote'),
            icon: LucideIcons.superscript,
            onTap: editor.footnote,
          ),
          _MenuEntry(
            context.tr('Insert date'),
            icon: LucideIcons.calendarDays,
            onTap: () => editor.insertText(noteDate(DateTime.now())),
          ),
        ],
      ),
      if (inTable)
        _MenuEntry(
          context.tr('Table'),
          icon: LucideIcons.table,
          children: [
            for (final (op, icon, label) in blockTableActions) ...[
              if (op == TableOp.alignLeft) const _MenuEntry.divider(),
              _MenuEntry(
                context.tr(label),
                icon: icon,
                onTap: editor.tableActionCallback(op),
              ),
            ],
          ],
        ),
      const _MenuEntry.divider(),
      if (actions?.onFind case final run?)
        _MenuEntry(
          context.tr('Find in note'),
          icon: LucideIcons.search,
          shortcut: shortcut(AppShortcut.findNotes),
          onTap: run,
        ),
      if (actions?.onReplace case final run?)
        _MenuEntry(
          context.tr('Find and replace'),
          icon: LucideIcons.replace,
          shortcut: shortcut(AppShortcut.replace),
          onTap: run,
        ),
      if (actions?.onFind != null || actions?.onReplace != null)
        const _MenuEntry.divider(),
      _MenuEntry(
        context.tr('Cut'),
        icon: LucideIcons.scissors,
        shortcut: '$mod+X',
        onTap: () => widget.editor._copy(cut: true),
      ),
      _MenuEntry(
        context.tr('Copy'),
        icon: LucideIcons.copy,
        shortcut: '$mod+C',
        onTap: () => widget.editor._copy(cut: false),
      ),
      _MenuEntry(
        context.tr('Paste'),
        icon: LucideIcons.clipboardPaste,
        shortcut: '$mod+V',
        onTap: () => unawaited(widget.editor._pasteClipboard()),
      ),
      _MenuEntry(
        context.tr('Paste as plain text'),
        icon: LucideIcons.clipboardType,
        onTap: () async {
          final data = await Clipboard.getData(Clipboard.kTextPlain);
          final text = data?.text;
          if (text == null || text.isEmpty) return;
          final value = controller.value;
          final sel = value.selection.isValid
              ? value.selection
              : TextSelection.collapsed(offset: value.text.length);
          controller.value = value
              .replaced(sel, text)
              .copyWith(
                selection: TextSelection.collapsed(
                  offset: sel.start + text.length,
                ),
              );
          field.focus.requestFocus();
        },
      ),
      _MenuEntry(
        context.tr('Select all'),
        icon: LucideIcons.textSelect,
        shortcut: '$mod+A',
        onTap: () {
          controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: controller.text.length,
          );
          field.focus.requestFocus();
        },
      ),
    ];
  }

  double _height(List<_MenuEntry> entries) =>
      (_pad + 1) * 2 +
      entries.fold(0.0, (h, e) => h + (e.divider ? _gap : _rowHeight));

  double _offsetOf(List<_MenuEntry> entries, int index) {
    var y = _pad;
    for (var i = 0; i < index; i++) {
      y += entries[i].divider ? _gap : _rowHeight;
    }
    return y;
  }

  @override
  Widget build(BuildContext context) {
    final levels = [_entries(context)];
    for (final index in _path) {
      final parent = levels.last;
      final children = index < parent.length ? parent[index].children : null;
      if (children == null) break;
      levels.add(children);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const margin = 8.0;
        const overlap = 4.0;
        final availableWidth = constraints.maxWidth - margin * 2;
        final availableHeight = constraints.maxHeight - margin * 2;
        if (availableWidth <= 0 || availableHeight <= 0) {
          return const SizedBox.shrink();
        }
        final width = _width.clamp(0.0, availableWidth);
        final maxLeft = constraints.maxWidth - margin - width;
        final maxBottom = constraints.maxHeight - margin;
        return TapRegion(
          onTapOutside: (_) => widget.close(),
          child: ListenableBuilder(
            listenable: Listenable.merge(_scrolls),
            builder: (context, _) {
              final rects = <Rect>[];
              var toRight = true;
              for (var level = 0; level < levels.length; level++) {
                final height = _height(
                  levels[level],
                ).clamp(0.0, availableHeight);
                if (level == 0) {
                  rects.add(
                    Rect.fromLTWH(
                      widget.anchor.dx.clamp(margin, maxLeft),
                      widget.anchor.dy.clamp(margin, maxBottom - height),
                      width,
                      height,
                    ),
                  );
                  continue;
                }
                // Each submenu opens beside its parent row, keeping the
                // direction of the previous level until the window edge.
                final parent = rects[level - 1];
                final right = parent.left + width - overlap;
                final left = parent.left - width + overlap;
                if (toRight && right > maxLeft) {
                  toRight = false;
                } else if (!toRight && left < margin) {
                  toRight = true;
                }
                final scroll = _scrolls[level - 1];
                final top =
                    parent.top +
                    _offsetOf(levels[level - 1], _path[level - 1]) -
                    _pad -
                    (scroll.hasClients ? scroll.offset : 0.0);
                rects.add(
                  Rect.fromLTWH(
                    (toRight ? right : left).clamp(margin, maxLeft),
                    top.clamp(margin, maxBottom - height),
                    width,
                    height,
                  ),
                );
              }
              return Stack(
                children: [
                  for (var level = 0; level < levels.length; level++)
                    Positioned.fromRect(
                      key: ValueKey('block-context-level-$level'),
                      rect: rects[level],
                      child: _panel(context, levels[level], level),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _panel(BuildContext context, List<_MenuEntry> entries, int level) {
    final p = context.palette;
    return TweenAnimationBuilder<double>(
      key: ValueKey('panel-${_path.take(level).join('-')}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 120),
      curve: Motion.out,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * -4),
          child: child,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          key: ValueKey(switch (level) {
            0 => 'block-context-menu',
            1 => 'block-context-submenu',
            _ => 'block-context-submenu-$level',
          }),
          padding: const EdgeInsets.all(_pad),
          decoration: BoxDecoration(
            color: p.isDark
                ? Color.alphaBlend(
                    Colors.white.withValues(alpha: .04),
                    p.bgPrimary,
                  )
                : p.bgPrimary,
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(color: p.border),
            boxShadow: p.shadowDropdown,
          ),
          child: SingleChildScrollView(
            controller: _scrolls[level],
            primary: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++)
                  entries[i].divider
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 4,
                            horizontal: Sp.xs,
                          ),
                          child: Container(height: 1, color: p.separator),
                        )
                      : _row(context, entries[i], i, level),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, _MenuEntry entry, int index, int level) {
    final p = context.palette;
    final opens = entry.children != null;
    final open = opens && level < _path.length && _path[level] == index;
    final enabled = opens || entry.onTap != null;
    return MouseRegion(
      onEnter: (_) {
        _hover?.cancel();
        _hover = Timer(const Duration(milliseconds: 90), () {
          if (mounted) _openAt(level, opens ? index : null);
        });
      },
      child: AppPressable(
        pressScale: 1,
        onTap: opens
            ? () {
                _hover?.cancel();
                _openAt(level, index);
              }
            : entry.onTap == null
            ? null
            : () => _run(entry.onTap!),
        builder: (context, state) => Container(
          height: _rowHeight,
          padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
          decoration: BoxDecoration(
            color: state.hovered || open ? p.menuHover : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.btn),
          ),
          child: Row(
            children: [
              if (entry.icon != null) ...[
                Icon(
                  entry.icon,
                  size: 15,
                  color: enabled ? p.iconSecondary : p.textFaint,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: enabled ? p.text : p.textFaint,
                    fontSize: Fs.small,
                  ),
                ),
              ),
              if (entry.shortcut != null)
                Text(
                  entry.shortcut!,
                  style: TextStyle(color: p.textFaint, fontSize: Fs.micro),
                ),
              if (opens)
                Icon(LucideIcons.chevronRight, size: 14, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The primary modifier shown in menu shortcut hints.
abstract final class PlatformMod {
  static String get label => Platform.isMacOS ? '⌘' : 'Ctrl';
}
