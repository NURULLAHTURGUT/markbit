import 'dart:math' as math;

import '../../core/widgets/app_menu_item.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../domain/colored_text.dart';
import '../../domain/markdown_callout.dart';
import '../../domain/visual_block.dart';
import '../../core/l10n/app_strings.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/color_picker_panel.dart';
import 'markdown_commands.dart';
import 'note_tools.dart';
import 'table_commands.dart';
import '../../core/widgets/kit/cascade_menu.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/pressable.dart';
import 'blocks/block_editor.dart';
import '../../application/shortcuts.dart';

/// Markdown actions in a single fixed row above the editor content: the most
/// used ones as icons, everything that can be added by name under "Insert".
/// Actions that do not fit move into the trailing "More" menu.
class FormatToolbar extends StatelessWidget {
  const FormatToolbar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    this.onInsertImage,
    this.onInsertGallery,
    this.onAttachFile,
    this.onInsertVisual,
    this.onInsertTemplate,
    this.pickNoteLinks,
    this.live,
    this.shortcuts = const {},
    this.inset = const EdgeInsets.symmetric(horizontal: Sp.lg),
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback? onInsertImage;
  final VoidCallback? onInsertGallery;
  final VoidCallback? onAttachFile;
  final ValueChanged<VisualKind>? onInsertVisual;
  final VoidCallback? onInsertTemplate;
  final BlockEditorHandle? live;
  final Future<List<(String, String)>?> Function()? pickNoteLinks;

  /// Rebound shortcuts, shown in tooltips; missing actions use defaults.
  final Map<AppShortcut, KeyCombo> shortcuts;

  /// Where the note's text starts and ends; the icons line up with it.
  final EdgeInsets inset;

  String _keys(AppShortcut action) =>
      (shortcuts[action] ?? action.defaultCombo).label;

  void _run(void Function(TextEditingController c) action) {
    action(controller);
    onChanged(controller.text);
    focusNode.requestFocus();
  }

  Future<void> insertNoteLink(BuildContext context) async {
    final target = live?.target;
    final active = target?.controller ?? controller;
    final saved = active.selection;
    final original = active.text;
    final notes = pickNoteLinks == null
        ? <(String, String)>[]
        : await pickNoteLinks!();
    if (notes == null || !context.mounted || active.text != original) return;
    if (live case final editor?) {
      if (!identical(target?.controller, editor.target?.controller)) return;
      if (target != null) target.controller.selection = saved;
      editor.noteLinks(notes);
    } else if (focusNode.context?.mounted == true) {
      controller.selection = saved;
      _run((c) {
        if (notes.isEmpty) {
          MarkdownCommands.noteLink(c);
        } else {
          MarkdownCommands.insert(
            c,
            notes.map((note) => '[[id:${note.$1}|${note.$2}]]').join(' '),
          );
        }
      });
    }
  }

  void _callout(BuildContext context, CalloutType type, {bool toggle = false}) {
    final header = CalloutHeader(
      type,
      toggle ? CalloutFold.collapsed : CalloutFold.fixed,
      toggle ? context.tr('Summary') : '',
    );
    final body = context.tr('Text');
    if (live case final editor?) {
      editor.callout(header, body);
    } else {
      _run((c) => MarkdownCommands.callout(c, header, placeholder: body));
    }
  }

  /// An entry of the Insert menu that opens [actions] beside it.
  _ToolAction _menuAction(
    BuildContext context,
    IconData icon,
    String label,
    List<(String, IconData, VoidCallback)> actions,
  ) => _ToolAction(
    icon,
    context.tr(label),
    () {},
    children: () => [
      for (final (label, icon, run) in actions)
        MenuEntry(context.tr(label), icon: icon, onTap: run),
    ],
  );

  void _applyDialog(
    BlockTarget? target,
    String original,
    TextSelection selection,
    void Function(TextEditingController) action, {
    required MarkType type,
    required String value,
  }) {
    if (live case final editor?) {
      final current = editor.target;
      if (target != null &&
          identical(current?.controller, target.controller) &&
          target.controller.text == original) {
        target.controller.setMark(
          type,
          color: value.replaceFirst('#', ''),
          range: selection,
          remove: value.isEmpty,
        );
        target.focusNode.requestFocus();
      }
    } else if (focusNode.context?.mounted == true &&
        controller.text == original) {
      controller.selection = selection;
      _run(action);
    }
  }

  Future<void> pickTextColor(BuildContext context) async {
    final target = live?.target;
    final current = target?.controller ?? controller;
    final savedSelection = current.selection;
    final original = current.text;
    final chosen = await showAppDialog<String>(
      context: context,
      builder: (context) => _TextColorDialog(),
    );
    if (chosen == null || !context.mounted) return;
    _applyDialog(
      target,
      original,
      savedSelection,
      (c) => MarkdownCommands.textColor(c, chosen.isEmpty ? null : chosen),
      type: MarkType.color,
      value: chosen,
    );
  }

  Future<void> pickTypography(
    BuildContext context, {
    required bool family,
  }) async {
    final target = live?.target;
    final current = target?.controller ?? controller;
    final savedSelection = current.selection;
    final original = current.text;
    String? initial;
    for (final match in styledTextPattern.allMatches(original)) {
      if (savedSelection.start >= match.start &&
          savedSelection.end <= match.end) {
        initial = parseTextStyle(
          match[1]!,
        )?[family ? 'font-family' : 'font-size'];
        break;
      }
    }
    final chosen = await showAppDialog<String>(
      context: context,
      builder: (_) => _TypographyDialog(family: family, initial: initial),
    );
    if (chosen == null || !context.mounted) return;
    _applyDialog(
      target,
      original,
      savedSelection,
      (c) {
        if (family) {
          MarkdownCommands.fontFamily(c, chosen.isEmpty ? null : chosen);
        } else {
          MarkdownCommands.fontSize(
            c,
            chosen.isEmpty ? null : double.parse(chosen),
          );
        }
      },
      type: family ? MarkType.fontFamily : MarkType.fontSize,
      value: chosen,
    );
  }

  /// Inserts a table; inside one, also its rows, columns and alignment.
  List<MenuEntry>? _tableEntries(BuildContext context) {
    final saved = controller.selection;
    final sourceTable = live == null && saved.isValid
        ? MarkdownTable.at(controller.text, saved.baseOffset)
        : null;
    if (live?.target?.table != true && sourceTable == null) return null;
    void apply(TableOp op) {
      if (live case final editor?) {
        editor.tableAction(op);
      } else {
        controller.selection = saved;
        _run((c) => TableCommands.apply(c, op));
      }
    }

    return [
      MenuEntry(
        context.tr('Insert table…'),
        icon: LucideIcons.squarePlus,
        onTap: () => insertTable(context, selection: saved),
      ),
      const MenuEntry.divider(),
      for (final (op, icon, label) in blockTableActions) ...[
        if (op == TableOp.alignLeft) const MenuEntry.divider(),
        MenuEntry(
          context.tr(label),
          icon: icon,
          onTap: live?.canTableAction(op) ?? op.allowedInRow(sourceTable!.row)
              ? () => apply(op)
              : null,
        ),
      ],
    ];
  }

  Future<void> insertTable(
    BuildContext context, {
    TextSelection? selection,
  }) async {
    final saved = selection ?? controller.selection;
    final size = await showAppDialog<(int, int)>(
      context: context,
      builder: (_) => const _TableSizeDialog(),
    );
    if (size == null || !context.mounted) return;
    final table = TableCommands.create(
      size.$1,
      size.$2,
      header: context.tr('Column'),
    );
    if (live case final editor?) {
      editor.insertBlock(table);
    } else if (focusNode.context?.mounted == true) {
      controller.selection = saved;
      _run((c) => MarkdownCommands.insert(c, '\n$table\n'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final editor = live;
    return editor == null
        ? _toolbar(context)
        : ListenableBuilder(
            listenable: editor,
            builder: (context, _) => _toolbar(context),
          );
  }

  Widget _blockType(
    BuildContext context,
    BlockEditorHandle editor,
    double width,
  ) {
    final p = context.palette;
    return PopupMenuButton<BlockType>(
      enabled: editor.target?.table != true,
      tooltip: context.tr('Block type'),
      position: PopupMenuPosition.under,
      borderRadius: BorderRadius.circular(Rad.md),
      onSelected: editor.pickBlockType,
      itemBuilder: (_) => [
        for (final type in BlockType.values)
          AppMenuItem(
            value: type,
            checked: editor.blockType == type,
            mouseCursor: WidgetStateMouseCursor.clickable,
            child: Text(context.tr(type.label)),
          ),
      ],
      child: MouseRegion(
        cursor: editor.target?.table == true
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        child: SizedBox(
          width: width,
          height: Density.controlSm,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Sp.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr((editor.blockType ?? BlockType.paragraph).label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.text, fontSize: Fs.small),
                  ),
                ),
                Icon(
                  LucideIcons.chevronDown,
                  size: Density.iconSm,
                  color: p.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  double _textWidth(BuildContext context, String label, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  double _tableActionWidth(BuildContext context, String label) =>
      _textWidth(context, label, const TextStyle(fontSize: Fs.caption)) +
      2 * Sp.sm;

  Widget _tableAction(
    BuildContext context,
    String label,
    VoidCallback? action,
    double width,
  ) {
    final p = context.palette;
    return AppPressable(
      onTap: action,
      builder: (context, state) => Container(
        width: width,
        height: Density.controlSm,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Rad.md),
          color: state.hover ? p.hover : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: Fs.caption,
            color: state.disabled ? p.textDisabled : p.text,
          ),
        ),
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final p = context.palette;

    // The row holds what is used all the time. Everything that adds something
    // to the note is listed by name under "Insert", the rest is behind "More".
    // Whatever does not fit on one row moves into "More" as well, so the
    // toolbar never grows to several rows and pushes the note down.
    final groups = <List<_ToolAction>>[
      [
        // Live has the block type menu for this.
        if (live == null)
          _ToolAction(
            LucideIcons.hash,
            context.tr('Heading (cycle H1–H3)'),
            () => _run(MarkdownCommands.cycleHeading),
          ),
        _ToolAction(
          LucideIcons.bold,
          context.tr('Bold'),
          live == null
              ? () => _run(MarkdownCommands.bold)
              : () => live!.mark(MarkType.bold),
          active: live?.markActive(MarkType.bold) ?? false,
          shortcut: _keys(AppShortcut.bold),
        ),
        _ToolAction(
          LucideIcons.italic,
          context.tr('Italic'),
          live == null
              ? () => _run(MarkdownCommands.italic)
              : () => live!.mark(MarkType.italic),
          active: live?.markActive(MarkType.italic) ?? false,
          shortcut: _keys(AppShortcut.italic),
        ),
        _ToolAction(
          LucideIcons.strikethrough,
          context.tr('Strikethrough'),
          live == null
              ? () => _run(MarkdownCommands.strike)
              : () => live!.mark(MarkType.strike),
          active: live?.markActive(MarkType.strike) ?? false,
          shortcut: _keys(AppShortcut.strike),
        ),
        _ToolAction(
          LucideIcons.highlighter,
          context.tr('Highlight'),
          live == null
              ? () => _run(MarkdownCommands.highlight)
              : () => live!.mark(MarkType.highlight),
          active: live?.markActive(MarkType.highlight) ?? false,
          shortcut: _keys(AppShortcut.highlight),
        ),
      ],
      [
        _ToolAction(
          LucideIcons.list,
          context.tr('Bulleted list'),
          live == null
              ? () => _run(MarkdownCommands.bulletList)
              : () => live!.convert(BlockType.bulleted),
          active: live?.target?.type == BlockType.bulleted,
        ),
        _ToolAction(
          LucideIcons.listOrdered,
          context.tr('Numbered list'),
          live == null
              ? () => _run(MarkdownCommands.orderedList)
              : () => live!.convert(BlockType.numbered),
          active: live?.target?.type == BlockType.numbered,
        ),
        _ToolAction(
          LucideIcons.squareCheck,
          context.tr('Task list (toggle)'),
          live?.toggleTask ?? () => _run(MarkdownCommands.toggleTask),
          active: live?.target?.type == BlockType.todo,
          shortcut: _keys(AppShortcut.toggleTask),
        ),
      ],
      [
        _ToolAction(
          LucideIcons.link,
          context.tr('Link'),
          live?.link ?? () => _run(MarkdownCommands.link),
          active: live?.markActive(MarkType.link) ?? false,
          shortcut: _keys(AppShortcut.insertLink),
        ),
        _ToolAction(
          LucideIcons.code,
          context.tr('Inline code'),
          live == null
              ? () => _run(MarkdownCommands.inlineCode)
              : () => live!.mark(MarkType.code),
          active: live?.markActive(MarkType.code) ?? false,
          shortcut: _keys(AppShortcut.inlineCode),
        ),
        if (onInsertImage != null)
          _ToolAction(
            LucideIcons.imagePlus,
            context.tr('Insert image'),
            onInsertImage!,
          ),
      ],
    ];
    final inserts = <List<_ToolAction>>[
      [
        _ToolAction(
          LucideIcons.quote,
          context.tr('Quote'),
          live == null
              ? () => _run(MarkdownCommands.quote)
              : () => live!.convert(BlockType.quote),
          active: live?.target?.type == BlockType.quote,
        ),
        _ToolAction(
          LucideIcons.table,
          context.tr('Table'),
          () => insertTable(context),
          children: () => _tableEntries(context),
        ),
        _ToolAction(
          LucideIcons.braces,
          context.tr('Code block'),
          live == null
              ? () => _run(MarkdownCommands.codeBlock)
              : () => live!.convert(BlockType.code),
          active: live?.target?.type == BlockType.code,
        ),
        _menuAction(context, LucideIcons.stickyNote, 'Callout', [
          for (final type in CalloutType.values)
            (type.label, type.icon, () => _callout(context, type)),
        ]),
        _ToolAction(
          LucideIcons.chevronsUpDown,
          context.tr('Toggle'),
          () => _callout(context, CalloutType.note, toggle: true),
        ),
        _ToolAction(
          LucideIcons.minus,
          context.tr('Divider'),
          () => live == null
              ? _run(MarkdownCommands.horizontalRule)
              : live!.insertBlock('---'),
        ),
      ],
      [
        if (onInsertGallery != null)
          _ToolAction(
            LucideIcons.images,
            context.tr('Add images side by side'),
            onInsertGallery!,
          ),
        if (onAttachFile != null)
          _ToolAction(
            LucideIcons.paperclip,
            context.tr('Attach file'),
            onAttachFile!,
          ),
        if (onInsertVisual != null) ...[
          _ToolAction(
            LucideIcons.chartColumn,
            context.tr('Chart'),
            () => onInsertVisual!(VisualKind.chart),
          ),
          _ToolAction(
            LucideIcons.listTree,
            context.tr('Mind map'),
            () => onInsertVisual!(VisualKind.mindmap),
          ),
        ],
      ],
      [
        _menuAction(context, LucideIcons.sigma, 'Math', [
          (
            'Inline math',
            LucideIcons.sigma,
            live?.inlineMath ?? () => _run(MarkdownCommands.inlineMath),
          ),
          (
            'Math block',
            LucideIcons.squareFunction,
            live?.mathBlock ?? () => _run(MarkdownCommands.mathBlock),
          ),
        ]),
        _menuAction(context, LucideIcons.workflow, 'Mermaid diagram', [
          for (final template in MermaidTemplate.values)
            (
              template.label,
              LucideIcons.workflow,
              () {
                if (live case final editor?) {
                  editor.insertBlock(template.markdown);
                } else {
                  _run(
                    (c) => MarkdownCommands.insertBlock(c, template.markdown),
                  );
                }
              },
            ),
        ]),
      ],
      [
        _ToolAction(
          LucideIcons.fileSymlink,
          context.tr('Link to note'),
          () => insertNoteLink(context),
        ),
        _ToolAction(
          LucideIcons.superscript,
          context.tr('Footnote'),
          live?.footnote ?? () => _run(MarkdownCommands.footnote),
        ),
        _ToolAction(LucideIcons.calendarDays, context.tr('Insert date'), () {
          final date = noteDate(DateTime.now());
          if (live case final editor?) {
            editor.insertText(date);
          } else {
            _run((c) => MarkdownCommands.insert(c, date));
          }
        }),
        if (onInsertTemplate != null)
          _ToolAction(
            LucideIcons.layoutTemplate,
            context.tr('Insert template…'),
            onInsertTemplate!,
          ),
      ],
    ];
    final more = <List<_ToolAction>>[
      [
        _ToolAction(
          LucideIcons.aLargeSmall,
          context.tr('Font size'),
          () => pickTypography(context, family: false),
          active: live?.markActive(MarkType.fontSize) ?? false,
        ),
        _ToolAction(
          LucideIcons.type,
          context.tr('Font family'),
          () => pickTypography(context, family: true),
          active: live?.markActive(MarkType.fontFamily) ?? false,
        ),
        _ToolAction(
          LucideIcons.baseline,
          context.tr('Text color'),
          () => pickTextColor(context),
          active: live?.markActive(MarkType.color) ?? false,
        ),
        _ToolAction(
          LucideIcons.eraser,
          context.tr('Clear formatting'),
          live?.clearFormatting ?? () => _run(MarkdownCommands.clearFormatting),
        ),
      ],
      [
        _ToolAction(
          LucideIcons.indentIncrease,
          context.tr('Indent'),
          live == null
              ? () => _run(MarkdownCommands.indentList)
              : live!.indentList,
        ),
        _ToolAction(
          LucideIcons.indentDecrease,
          context.tr('Outdent'),
          live == null
              ? () => _run((c) => MarkdownCommands.indentList(c, outdent: true))
              : () => live!.indentList(outdent: true),
        ),
      ],
    ];

    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final button = touch ? 44.0 : Density.controlSm;
    const gap = 2.0;
    const separator = Sp.xs * 2 + 1;

    final bar = LayoutBuilder(
      builder: (context, cons) {
        final editor = live;
        final typeWidth = cons.maxWidth < 520 ? 92.0 : 132.0;
        final prefix = editor == null
            ? 0.0
            : 2 * button + typeWidth + separator;
        final insertLabel = cons.maxWidth < 420 ? null : context.tr('Insert');
        final insertWidth =
            2 * Density.iconSm +
            2 * Sp.sm +
            Sp.xs +
            (insertLabel == null
                ? 0
                : _textWidth(context, insertLabel, _insertStyle(p)) + Sp.xs);
        final tableActions = editor?.target?.table != true
            ? <(String, VoidCallback?, double)>[]
            : [
                for (final (label, op) in [
                  ('+ Row', TableOp.rowBelow),
                  ('+ Column', TableOp.columnRight),
                  ('\u2212 Row', TableOp.deleteRow),
                  ('\u2212 Column', TableOp.deleteColumn),
                ])
                  (
                    context.tr(label),
                    editor!.tableActionCallback(op),
                    _tableActionWidth(context, context.tr(label)),
                  ),
              ];
        final suffix = tableActions.isEmpty
            ? 0.0
            : tableActions.fold<double>(
                separator,
                (width, action) => width + action.$3,
              );
        // "Insert" and "More" always stay in view.
        final available =
            cons.maxWidth - prefix - suffix - separator - insertWidth - button;
        final total = groups.fold<int>(0, (n, g) => n + g.length);
        double needed(int count) {
          var width = 0.0;
          var placed = 0;
          for (var gi = 0; gi < groups.length && placed < count; gi++) {
            if (gi > 0) width += separator;
            for (var i = 0; i < groups[gi].length && placed < count; i++) {
              width += button + gap;
              placed++;
            }
          }
          return width;
        }

        var visible = total;
        while (visible > 0 && needed(visible) > available) {
          visible--;
        }

        final row = <Widget>[
          if (editor != null) ...[
            AppIconButton(
              icon: LucideIcons.undo2,
              tooltip: _withKeys(context.tr('Undo'), '${PlatformMod.label}+Z'),
              onPressed: editor.canUndo ? editor.undo : null,
            ),
            AppIconButton(
              icon: LucideIcons.redo2,
              tooltip: _withKeys(context.tr('Redo'), '${PlatformMod.label}+Y'),
              onPressed: editor.canRedo ? editor.redo : null,
            ),
            _blockType(context, editor, typeWidth),
            const _GroupDivider(),
          ],
        ];
        final overflow = <List<_ToolAction>>[];
        var placed = 0;
        for (var gi = 0; gi < groups.length; gi++) {
          final group = groups[gi];
          for (var i = 0; i < group.length; i++) {
            final action = group[i];
            if (placed < visible) {
              if (i == 0 && gi > 0) row.add(const _GroupDivider());
              row.add(
                Padding(
                  padding: const EdgeInsets.only(right: gap),
                  child: AppIconButton(
                    icon: action.icon,
                    tooltip: _withKeys(action.label, action.shortcut),
                    active: action.active,
                    onPressed: action.onPressed,
                  ),
                ),
              );
            } else {
              if (i == 0 || overflow.isEmpty) overflow.add([]);
              overflow.last.add(action);
            }
            placed++;
          }
        }
        if (visible > 0) row.add(const _GroupDivider());
        row.add(
          _menuButton(
            id: 'toolbar-insert',
            tooltip: context.tr('Insert'),
            groups: inserts,
            builder: (context, state, open) => Container(
              width: insertWidth,
              height: button,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: state.hover || open ? p.ghostHover : p.ghostBg,
                borderRadius: BorderRadius.circular(Rad.md),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: Sp.xs,
                children: [
                  Icon(
                    LucideIcons.plus,
                    size: Density.iconSm,
                    color: p.ghostFg,
                  ),
                  if (insertLabel != null)
                    Flexible(
                      child: Text(
                        insertLabel,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: _insertStyle(p),
                      ),
                    ),
                  Icon(
                    LucideIcons.chevronDown,
                    size: Density.iconSm,
                    color: p.ghostFg,
                  ),
                ],
              ),
            ),
          ),
        );
        if (tableActions.isNotEmpty) {
          row.add(const _GroupDivider());
          for (final (label, action, width) in tableActions) {
            row.add(_tableAction(context, label, action, width));
          }
        }
        final fits = available >= 0;
        if (fits) row.add(const Spacer());
        row.add(
          _menuButton(
            id: 'toolbar-more',
            tooltip: context.tr('More formatting'),
            groups: [...overflow, ...more],
            builder: (context, state, open) => Container(
              width: button,
              height: button,
              decoration: BoxDecoration(
                color: state.hover || open ? p.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(Rad.md),
              ),
              child: Icon(LucideIcons.ellipsis, size: 18, color: p.textMuted),
            ),
          ),
        );
        final contents = Row(children: row);
        return fits
            ? contents
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: contents,
              );
      },
    );

    // The icons sit inside their buttons, so the row starts a little to the
    // left to line them up with the text below; the rule starts at the text.
    final shift = (button - Density.icon) / 2;
    return Padding(
      padding: EdgeInsets.only(
        left: math.max(0, inset.left - shift),
        right: inset.right,
      ),
      child: SizedBox(
        height: touch ? 52 : Density.rowLg,
        child: Stack(
          children: [
            Positioned.fill(child: bar),
            Positioned(
              left: math.min(shift, inset.left),
              right: 0,
              bottom: 0,
              height: 1,
              child: ColoredBox(color: p.separator),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle _insertStyle(AppPalette p) => TextStyle(
    color: p.ghostFg,
    fontSize: Fs.small,
    fontWeight: FontWeight.w600,
  );

  /// A button that lists [groups] by name.
  Widget _menuButton({
    required String id,
    required String tooltip,
    required List<List<_ToolAction>> groups,
    required Widget Function(BuildContext, PressState, bool open) builder,
  }) {
    final filled = groups.where((group) => group.isNotEmpty);
    return CascadeMenuButton(
      key: ValueKey(id),
      id: id,
      tooltip: tooltip,
      builder: builder,
      entries: () => [
        for (final (index, group) in filled.indexed) ...[
          if (index > 0) const MenuEntry.divider(),
          for (final action in group) action.entry,
        ],
      ],
    );
  }
}

/// "Bold (Ctrl+B)": the label with its shortcut, as tooltips show it.
String _withKeys(String label, String? keys) =>
    keys == null || keys.isEmpty ? label : '$label ($keys)';

class _ToolAction {
  const _ToolAction(
    this.icon,
    this.label,
    this.onPressed, {
    this.children,
    this.active = false,
    this.shortcut,
  });
  final IconData icon;
  final String label;
  final bool active;

  /// The key combination shown next to [label], if the action has one.
  final String? shortcut;
  final VoidCallback onPressed;

  /// What the entry opens beside it in a menu; null runs [onPressed].
  final ValueGetter<List<MenuEntry>?>? children;

  MenuEntry get entry {
    final submenu = children?.call();
    return MenuEntry(
      label,
      icon: icon,
      shortcut: shortcut,
      checked: active,
      onTap: submenu == null ? onPressed : null,
      children: submenu,
    );
  }
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 16,
    margin: const EdgeInsets.symmetric(horizontal: Sp.xs),
    color: context.palette.separator,
  );
}

class _TextColorDialog extends StatefulWidget {
  @override
  State<_TextColorDialog> createState() => _TextColorDialogState();
}

class _TextColorDialogState extends State<_TextColorDialog> {
  Color _color = const Color(0xFF2563EB);
  bool _validColor = true;
  @override
  Widget build(BuildContext context) {
    return AppDialog(
      icon: LucideIcons.baseline,
      title: context.tr('Text color'),
      subtitle: context.tr(
        'Apply to selected text, or choose a color and start typing.',
      ),
      width: 420,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColorPickerPanel(
              color: _color,
              onChanged: (color) => _color = color,
              onValidityChanged: (valid) => setState(() => _validColor = valid),
            ),
          ],
        ),
      ),
      footerLeading: TextButton.icon(
        onPressed: () => Navigator.pop(context, ''),
        icon: const Icon(LucideIcons.eraser),
        label: Text(context.tr('Default text color')),
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: !_validColor
              ? null
              : () {
                  RecentColors.remember(_color).catchError((Object _) {});
                  Navigator.pop(
                    context,
                    _color
                        .toARGB32()
                        .toRadixString(16)
                        .substring(2)
                        .toUpperCase(),
                  );
                },
          child: Text(context.tr('Apply')),
        ),
      ],
    );
  }
}

class _TypographyDialog extends StatefulWidget {
  const _TypographyDialog({required this.family, this.initial});
  final bool family;
  final String? initial;
  @override
  State<_TypographyDialog> createState() => _TypographyDialogState();
}

class _TypographyDialogState extends State<_TypographyDialog> {
  late String _family = textFontFamilies.contains(widget.initial)
      ? widget.initial!
      : 'Inter';
  late double _size =
      (double.tryParse(widget.initial?.replaceAll('pt', '') ?? '') ?? 14).clamp(
        8,
        48,
      );
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppDialog(
      icon: widget.family ? LucideIcons.type : LucideIcons.aLargeSmall,
      title: context.tr(widget.family ? 'Font family' : 'Font size'),
      subtitle: context.tr(
        'Apply to selected text, or choose a style and start typing.',
      ),
      width: 420,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 84,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(Sp.md),
              decoration: BoxDecoration(
                color: p.codeBg,
                borderRadius: BorderRadius.circular(Rad.lg),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.tr('Sample text'),
                  style: TextStyle(
                    color: p.text,
                    fontFamily: _family,
                    fontSize: _size * 4 / 3,
                  ),
                ),
              ),
            ),
            const SizedBox(height: Sp.lg),
            if (widget.family)
              // Chips keep all families visible without scrolling, even in
              // short windows; each label is drawn in its own font.
              Wrap(
                spacing: Sp.sm,
                runSpacing: Sp.sm,
                children: [
                  for (final family in textFontFamilies)
                    ChoiceChip(
                      mouseCursor: WidgetStateMouseCursor.clickable,
                      label: Text(
                        family,
                        style: TextStyle(
                          color: family == _family ? p.accent : p.text,
                          fontFamily: family,
                          fontSize: Fs.body,
                        ),
                      ),
                      selected: family == _family,
                      onSelected: (_) => setState(() => _family = family),
                    ),
                ],
              )
            else ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    context.tr('Size in points'),
                    style: TextStyle(color: p.textMuted),
                  ),
                  Text(
                    '${_size.round()} pt',
                    style: TextStyle(
                      color: p.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _size,
                min: 8,
                max: 48,
                divisions: 40,
                label: '${_size.round()} pt',
                onChanged: (size) => setState(() => _size = size),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final size in [10, 12, 14, 16, 18, 20, 24, 28, 32, 36])
                    ChoiceChip(
                      mouseCursor: WidgetStateMouseCursor.clickable,
                      label: Text('$size'),
                      selected: _size.round() == size,
                      onSelected: (_) =>
                          setState(() => _size = size.toDouble()),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      footerLeading: TextButton.icon(
        onPressed: () => Navigator.pop(context, ''),
        icon: const Icon(LucideIcons.removeFormatting),
        label: Text(context.tr('Default style')),
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            widget.family ? _family : '${_size.round()}',
          ),
          child: Text(context.tr('Apply')),
        ),
      ],
    );
  }
}

/// Rows and columns for a new table.
class _TableSizeDialog extends StatefulWidget {
  const _TableSizeDialog();

  @override
  State<_TableSizeDialog> createState() => _TableSizeDialogState();
}

class _TableSizeDialogState extends State<_TableSizeDialog> {
  int _rows = 3;
  int _columns = 3;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget stepper(
      String label,
      int value,
      int max,
      ValueChanged<int> set,
    ) => Row(
      children: [
        Expanded(child: Text(label)),
        AppIconButton(
          icon: LucideIcons.minus,
          tooltip: context.tr('Fewer'),
          onPressed: value > 1 ? () => setState(() => set(value - 1)) : null,
        ),
        SizedBox(
          width: 32,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        AppIconButton(
          icon: LucideIcons.plus,
          tooltip: context.tr('More'),
          onPressed: value < max ? () => setState(() => set(value + 1)) : null,
        ),
      ],
    );
    return AppDialog(
      icon: LucideIcons.table,
      title: context.tr('Insert table'),
      width: 360,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          stepper(context.tr('Rows'), _rows, 30, (v) => _rows = v),
          stepper(context.tr('Columns'), _columns, 12, (v) => _columns = v),
          const SizedBox(height: Sp.sm),
          Text(
            context.tr(
              'Tip: Tab moves to the next cell and adds a row at the end.',
            ),
            style: TextStyle(color: p.textFaint, fontSize: Fs.small),
          ),
        ],
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: () => Navigator.pop(context, (_rows, _columns)),
          child: Text(context.tr('Insert')),
        ),
      ],
    );
  }
}
