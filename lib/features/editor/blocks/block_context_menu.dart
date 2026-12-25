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

/// Obsidian-style right-click menu for a rich-text block: links, formatting,
/// block type, inserts and the clipboard, with cascading submenus.
class _BlockContextMenu extends StatelessWidget {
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
  Widget build(BuildContext context) => CascadeMenu(
    id: 'block-context',
    entries: _entries(context),
    anchor: anchor,
    onSelect: (action) {
      close();
      action();
    },
    onTapOutside: close,
  );

  List<MenuEntry> _entries(BuildContext context) {
    final config = this.editor.widget;
    final editor = config.handle;
    final actions = config.menuActions;
    final controller = field.controller;
    final mod = PlatformMod.label;
    final calloutText = context.tr('Text');
    final toggleSummary = context.tr('Summary');
    final inTable =
        editor.target?.table == true &&
        identical(editor.target?.controller, controller);
    String shortcut(AppShortcut action) =>
        (config.shortcuts[action] ?? action.defaultCombo).label;
    MenuEntry turnInto(BlockType type) => MenuEntry(
      context.tr(type.label),
      icon: _blockTypeIcon(type),
      onTap: inTable ? null : () => editor.convert(type),
    );
    return [
      MenuEntry(
        context.tr('Undo'),
        icon: LucideIcons.undo2,
        shortcut: '$mod+Z',
        onTap: editor.canUndo ? editor.undo : null,
      ),
      MenuEntry(
        context.tr('Redo'),
        icon: LucideIcons.redo2,
        shortcut: '$mod+Y',
        onTap: editor.canRedo ? editor.redo : null,
      ),
      const MenuEntry.divider(),
      MenuEntry(
        context.tr('Add link'),
        icon: LucideIcons.link,
        shortcut: shortcut(AppShortcut.insertLink),
        onTap: editor.link,
      ),
      const MenuEntry.divider(),
      MenuEntry(
        context.tr('Formatting'),
        icon: LucideIcons.paintbrush,
        children: [
          MenuEntry(
            context.tr('Bold'),
            icon: LucideIcons.bold,
            shortcut: shortcut(AppShortcut.bold),
            onTap: () => editor.mark(MarkType.bold),
          ),
          MenuEntry(
            context.tr('Italic'),
            icon: LucideIcons.italic,
            shortcut: shortcut(AppShortcut.italic),
            onTap: () => editor.mark(MarkType.italic),
          ),
          MenuEntry(
            context.tr('Strikethrough'),
            icon: LucideIcons.strikethrough,
            shortcut: shortcut(AppShortcut.strike),
            onTap: () => editor.mark(MarkType.strike),
          ),
          MenuEntry(
            context.tr('Highlight'),
            icon: LucideIcons.highlighter,
            shortcut: shortcut(AppShortcut.highlight),
            onTap: () => editor.mark(MarkType.highlight),
          ),
          MenuEntry(
            context.tr('Inline code'),
            icon: LucideIcons.code,
            shortcut: shortcut(AppShortcut.inlineCode),
            onTap: () => editor.mark(MarkType.code),
          ),
          MenuEntry(
            context.tr('Clear formatting'),
            icon: LucideIcons.eraser,
            onTap: editor.clearFormatting,
          ),
          if (actions?.onTextColor != null ||
              actions?.onFontSize != null ||
              actions?.onFontFamily != null)
            const MenuEntry.divider(),
          if (actions?.onTextColor case final run?)
            MenuEntry(
              context.tr('Text color…'),
              icon: LucideIcons.baseline,
              onTap: run,
            ),
          if (actions?.onFontSize case final run?)
            MenuEntry(
              context.tr('Font size…'),
              icon: LucideIcons.aLargeSmall,
              onTap: run,
            ),
          if (actions?.onFontFamily case final run?)
            MenuEntry(
              context.tr('Font family…'),
              icon: LucideIcons.type,
              onTap: run,
            ),
        ],
      ),
      MenuEntry(
        context.tr('Paragraph'),
        icon: LucideIcons.pilcrow,
        children: [
          turnInto(BlockType.paragraph),
          MenuEntry(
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
              const MenuEntry.divider(),
              MenuEntry(
                context.tr('Heading (cycle H1–H3)'),
                icon: LucideIcons.repeat,
                onTap: editor.cycleHeading,
              ),
            ],
          ),
          MenuEntry(
            context.tr('List'),
            icon: LucideIcons.list,
            children: [
              turnInto(BlockType.bulleted),
              turnInto(BlockType.numbered),
              turnInto(BlockType.todo),
              const MenuEntry.divider(),
              MenuEntry(
                context.tr('Toggle task'),
                icon: LucideIcons.squareCheck,
                shortcut: shortcut(AppShortcut.toggleTask),
                onTap: editor.toggleTask,
              ),
            ],
          ),
          turnInto(BlockType.quote),
          MenuEntry(
            context.tr('Code'),
            icon: LucideIcons.codeXml,
            children: [
              turnInto(BlockType.code),
              turnInto(BlockType.html),
              turnInto(BlockType.raw),
            ],
          ),
          const MenuEntry.divider(),
          MenuEntry(
            context.tr('Indent'),
            icon: LucideIcons.indentIncrease,
            onTap: editor.canIndentList ? editor.indentList : null,
          ),
          MenuEntry(
            context.tr('Outdent'),
            icon: LucideIcons.indentDecrease,
            onTap: editor.canIndentList
                ? () => editor.indentList(outdent: true)
                : null,
          ),
        ],
      ),
      MenuEntry(
        context.tr('Insert'),
        icon: LucideIcons.listPlus,
        children: [
          if (actions?.onInsertTable case final run?)
            MenuEntry(
              context.tr('Insert table…'),
              icon: LucideIcons.table,
              onTap: run,
            ),
          if (config.onInsertImage case final run?)
            MenuEntry(
              context.tr('Insert image'),
              icon: LucideIcons.imagePlus,
              onTap: run,
            ),
          if (actions?.onInsertGallery case final run?)
            MenuEntry(
              context.tr('Add images side by side'),
              icon: LucideIcons.images,
              onTap: run,
            ),
          if (actions?.onAttachFile case final run?)
            MenuEntry(
              context.tr('Attach file'),
              icon: LucideIcons.paperclip,
              onTap: run,
            ),
          MenuEntry(
            context.tr('Divider'),
            icon: LucideIcons.minus,
            onTap: () => editor.insertBlock('---'),
          ),
          const MenuEntry.divider(),
          MenuEntry(
            context.tr('Code block'),
            icon: LucideIcons.codeXml,
            onTap: () => editor.insertBlock('```\n\n```'),
          ),
          MenuEntry(
            context.tr('Math'),
            icon: LucideIcons.sigma,
            children: [
              MenuEntry(
                context.tr('Inline math'),
                icon: LucideIcons.sigma,
                onTap: editor.inlineMath,
              ),
              MenuEntry(
                context.tr('Math block'),
                icon: LucideIcons.squareFunction,
                onTap: editor.mathBlock,
              ),
            ],
          ),
          MenuEntry(
            context.tr('Diagram'),
            icon: LucideIcons.workflow,
            children: [
              if (actions?.onInsertVisual case final run?) ...[
                MenuEntry(
                  context.tr('Chart'),
                  icon: LucideIcons.chartColumn,
                  onTap: () => run(VisualKind.chart),
                ),
                MenuEntry(
                  context.tr('Mind map'),
                  icon: LucideIcons.listTree,
                  onTap: () => run(VisualKind.mindmap),
                ),
                const MenuEntry.divider(),
              ],
              for (final template in MermaidTemplate.values)
                MenuEntry(
                  context.tr(template.label),
                  icon: LucideIcons.workflow,
                  onTap: () => editor.insertBlock(template.markdown),
                ),
            ],
          ),
          MenuEntry(
            context.tr('Callout'),
            icon: LucideIcons.stickyNote,
            children: [
              for (final type in CalloutType.values)
                MenuEntry(
                  context.tr(type.label),
                  icon: type.icon,
                  onTap: () => editor.callout(
                    CalloutHeader(type, CalloutFold.fixed, ''),
                    calloutText,
                  ),
                ),
            ],
          ),
          MenuEntry(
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
          const MenuEntry.divider(),
          MenuEntry(
            context.tr('Link to note'),
            icon: LucideIcons.fileSymlink,
            onTap: actions?.onLinkNote ?? () => editor.noteLinks(const []),
          ),
          MenuEntry(
            context.tr('Footnote'),
            icon: LucideIcons.superscript,
            onTap: editor.footnote,
          ),
          MenuEntry(
            context.tr('Insert date'),
            icon: LucideIcons.calendarDays,
            onTap: () => editor.insertText(noteDate(DateTime.now())),
          ),
        ],
      ),
      if (inTable)
        MenuEntry(
          context.tr('Table'),
          icon: LucideIcons.table,
          children: [
            for (final (op, icon, label) in blockTableActions) ...[
              if (op == TableOp.alignLeft) const MenuEntry.divider(),
              MenuEntry(
                context.tr(label),
                icon: icon,
                onTap: editor.tableActionCallback(op),
              ),
            ],
          ],
        ),
      const MenuEntry.divider(),
      if (actions?.onFind case final run?)
        MenuEntry(
          context.tr('Find in note'),
          icon: LucideIcons.search,
          shortcut: shortcut(AppShortcut.findNotes),
          onTap: run,
        ),
      if (actions?.onReplace case final run?)
        MenuEntry(
          context.tr('Find and replace'),
          icon: LucideIcons.replace,
          shortcut: shortcut(AppShortcut.replace),
          onTap: run,
        ),
      if (actions?.onFind != null || actions?.onReplace != null)
        const MenuEntry.divider(),
      MenuEntry(
        context.tr('Cut'),
        icon: LucideIcons.scissors,
        shortcut: '$mod+X',
        onTap: () => this.editor._copy(cut: true),
      ),
      MenuEntry(
        context.tr('Copy'),
        icon: LucideIcons.copy,
        shortcut: '$mod+C',
        onTap: () => this.editor._copy(cut: false),
      ),
      MenuEntry(
        context.tr('Paste'),
        icon: LucideIcons.clipboardPaste,
        shortcut: '$mod+V',
        onTap: () => unawaited(this.editor._pasteClipboard()),
      ),
      MenuEntry(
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
      MenuEntry(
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
}

/// The primary modifier shown in menu shortcut hints.
abstract final class PlatformMod {
  static String get label => Platform.isMacOS ? '⌘' : 'Ctrl';
}
