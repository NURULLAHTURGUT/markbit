part of 'block_editor.dart';

enum _SpecialCommand {
  math('Math block', LucideIcons.sigma),
  mermaid('Mermaid diagram', LucideIcons.workflow),
  callout('Callout', LucideIcons.stickyNote),
  chart('Chart', LucideIcons.chartColumn),
  mindmap('Mind map', LucideIcons.listTree),
  footnote('Footnote', LucideIcons.superscript);

  const _SpecialCommand(this.label, this.icon);
  final String label;
  final IconData icon;
}

typedef _Suggestion = ({String label, Object? command, IconData? icon});
typedef _CreateWikiNote = ({String title});

class _Suggestions extends ChangeNotifier {
  final portal = OverlayPortalController();
  final scroll = ScrollController();
  _BlockField? field;
  List<_Suggestion> items = [];
  int index = 0;
  TextRange? trigger;
  bool manual = false;
  bool commandsOnly = false;

  bool get open => field != null;

  void show(
    _BlockField field,
    List<_Suggestion> items, {
    TextRange? trigger,
    bool manual = false,
    bool commandsOnly = false,
  }) {
    this.field = field;
    this.items = items;
    this.trigger = trigger;
    this.manual = manual;
    this.commandsOnly = commandsOnly;
    index = 0;
    if (!portal.isShowing) portal.show();
    if (scroll.hasClients) scroll.jumpTo(0);
    notifyListeners();
  }

  void select(int next) {
    index = next;
    if (scroll.hasClients) {
      final position = scroll.position;
      final top = index * Density.row;
      final bottom = top + Density.row;
      if (top < position.pixels) {
        position.jumpTo(top);
      } else if (bottom > position.pixels + position.viewportDimension) {
        position.jumpTo(
          (bottom - position.viewportDimension).clamp(
            0,
            position.maxScrollExtent,
          ),
        );
      }
    }
    notifyListeners();
  }

  void close() {
    if (!open) return;
    field = null;
    items = [];
    trigger = null;
    manual = false;
    commandsOnly = false;
    index = 0;
    if (portal.isShowing) portal.hide();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }
}

extension _BlockSuggestions on BlockEditorState {
  static final _wikiTrigger = RegExp(r'\[\[([^\[\]\r\n]*)$');
  static final _slashTrigger = RegExp(r'(?:^|\s)/([^/\r\n]*)$');
  static final _word = RegExp(r'[\w-]+$');

  static const _commandAliases = <Object, List<String>>{
    BlockType.paragraph: ['paragraph', 'text'],
    BlockType.heading1: ['h1', 'heading 1'],
    BlockType.heading2: ['h2', 'heading 2'],
    BlockType.heading3: ['h3', 'heading 3'],
    BlockType.heading4: ['h4', 'heading 4'],
    BlockType.heading5: ['h5', 'heading 5'],
    BlockType.heading6: ['h6', 'heading 6'],
    BlockType.bulleted: ['ul', 'bullet list'],
    BlockType.numbered: ['ol', 'ordered list', 'numbered list'],
    BlockType.todo: ['todo', 'task', 'checklist'],
    BlockType.quote: ['quote', 'blockquote'],
    BlockType.code: ['code', 'fence'],
    BlockType.divider: ['hr', 'divider', 'horizontal rule'],
    BlockType.image: ['img', 'image'],
    BlockType.table: ['table'],
    _SpecialCommand.math: ['math', 'equation'],
    _SpecialCommand.mermaid: ['mermaid', 'diagram'],
    _SpecialCommand.callout: ['callout'],
    _SpecialCommand.chart: ['chart'],
    _SpecialCommand.mindmap: ['mind map', 'mindmap'],
    _SpecialCommand.footnote: ['footnote'],
  };

  List<_Suggestion> _commandSuggestions(String query) =>
      [
            for (final type in BlockType.values)
              if (type != BlockType.raw &&
                  type != BlockType.html &&
                  (type != BlockType.image || widget.onInsertImage != null))
                (
                  label: context.tr(type.label),
                  command: type,
                  icon: _blockTypeIcon(type),
                ),
            for (final command in _SpecialCommand.values)
              (
                label: context.tr(command.label),
                command: command,
                icon: command.icon,
              ),
          ]
          .where(
            (item) =>
                item.label.toLowerCase().contains(query) ||
                _commandAliases[item.command]!.any(
                  (alias) => alias.startsWith(query),
                ),
          )
          .toList();

  List<_Suggestion> _noteSuggestions(String query, {bool wiki = false}) {
    final title = query.trim();
    final lower = title.toLowerCase();
    final notes = widget.completionNotes?.call().toList();
    final titles = notes == null
        ? (widget.completionNoteTitles?.call() ?? []).toSet()
        : {for (final note in notes) note.title};
    // Notes that share a title show where they live and link by id, so the
    // link opens the note the user picked rather than the first match.
    final shared = <String, int>{};
    for (final note in notes ?? const <CompletionNote>[]) {
      final key = note.title.toLowerCase();
      shared[key] = (shared[key] ?? 0) + 1;
    }
    return [
      if (notes == null)
        ...titles
            .where((title) => title.toLowerCase().contains(lower))
            .take(100)
            .map((title) => (label: title, command: title, icon: null))
      else
        ...notes
            .where((note) => note.title.toLowerCase().contains(lower))
            .take(100)
            .map(
              (note) => (shared[note.title.toLowerCase()] ?? 0) > 1
                  ? (
                      label: note.place.isEmpty
                          ? note.title
                          : '${note.title} · ${note.place}',
                      command: (id: note.id, title: note.title),
                      icon: null,
                    )
                  : (label: note.title, command: note.title, icon: null),
            ),
      if (wiki &&
          widget.onCreateWikiNote != null &&
          title.isNotEmpty &&
          !title.contains('|') &&
          !title.startsWith('id:') &&
          !titles.any((title) => title.trim().toLowerCase() == lower))
        (
          label: context.tr('Create note “{title}”', {'title': title}),
          command: (title: title),
          icon: LucideIcons.filePlus,
        ),
    ];
  }

  void _updateSuggestions(_BlockField field) {
    final c = field.controller;
    if (!c.selection.isCollapsed ||
        !c.selection.isValid ||
        !c.value.composing.isCollapsed) {
      return;
    }
    final caret = c.selection.extentOffset;
    final before = c.text.substring(0, caret);
    if (_wikiTrigger.firstMatch(before) case final wiki?) {
      _suggestions.show(
        field,
        _noteSuggestions(wiki[1]!, wiki: true),
        trigger: TextRange(
          start: wiki.start,
          end: c.text.startsWith(']]', caret) ? caret + 2 : caret,
        ),
      );
    } else if (_slashTrigger.firstMatch(before) case final slash?) {
      final matches = _commandSuggestions(slash[1]!.trim().toLowerCase());
      _suggestions.show(
        field,
        matches.isEmpty
            ? [(label: context.tr('No results'), command: null, icon: null)]
            : matches,
        trigger: TextRange(start: caret - slash[1]!.length - 1, end: caret),
      );
    } else if (_suggestions.field == field && _suggestions.manual) {
      _showManualSuggestions(
        field,
        commandsOnly: _suggestions.commandsOnly,
        filter: true,
      );
    } else {
      _suggestions.close();
    }
  }

  void _showManualSuggestions(
    _BlockField field, {
    bool commandsOnly = false,
    bool filter = false,
  }) {
    final c = field.controller;
    final caret = c.selection.isValid ? c.selection.extentOffset : 0;
    final word = filter ? _word.firstMatch(c.text.substring(0, caret)) : null;
    final query = word?[0]?.toLowerCase() ?? '';
    _suggestions.show(
      field,
      [
        ..._commandSuggestions(query),
        if (!commandsOnly) ..._noteSuggestions(query),
      ],
      trigger: word == null ? null : TextRange(start: word.start, end: caret),
      manual: true,
      commandsOnly: commandsOnly,
    );
  }

  bool _suggestionKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.escape) {
      _suggestions.close();
      return true;
    }
    final items = _suggestions.items;
    if (items.isEmpty || items.first.command == null) return false;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final change = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      _suggestions.select((_suggestions.index + change) % items.length);
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab &&
            !HardwareKeyboard.instance.isShiftPressed) {
      _chooseSuggestion(items[_suggestions.index]);
      return true;
    }
    return false;
  }

  void _chooseSuggestion(_Suggestion item) {
    final field = _suggestions.field;
    final address = _active;
    final block = _activeBlock;
    if (field == null ||
        address == null ||
        block == null ||
        field != _activeField) {
      return;
    }
    final c = field.controller;
    final selected = c.selection;
    final range =
        _suggestions.trigger ??
        TextRange(start: selected.start, end: selected.end);
    _suggestions.close();
    if (!range.isValid) return;
    final remaining = c.rich.replace(range.start, range.end, RichText(''));
    switch (item.command) {
      case String() || _CreateWikiNote():
        final command = item.command;
        final title = command is String
            ? command
            : (command as _CreateWikiNote).title;
        c.replace(
          range.start,
          range.end,
          RichText(title, [Mark(0, title.length, MarkType.link, wiki: title)]),
        );
        field.focus.requestFocus();
        if (command is _CreateWikiNote) widget.onCreateWikiNote?.call(title);
      case (id: final String id, title: final String title):
        c.replace(
          range.start,
          range.end,
          RichText(title, [
            Mark(0, title.length, MarkType.link, wiki: 'id:$id'),
          ]),
        );
        field.focus.requestFocus();
      case BlockType.image:
        final original = c.rich;
        widget.onInsertImage?.call(() {
          if (!mounted ||
              _activeField != field ||
              !identical(c.rich, original)) {
            return false;
          }
          if (!range.isCollapsed) {
            c.replace(range.start, range.end, RichText(''));
          }
          return true;
        });
      case final BlockType type:
        if (address.$2 != null || !type.hasText && remaining.text.isNotEmpty) {
          if (!range.isCollapsed) {
            c.replace(range.start, range.end, RichText(''));
          }
          _insertBlocks([
            Block(
              type: type,
              table: type == BlockType.table ? TableData.empty() : null,
            ),
          ]);
        } else {
          _convertBlock(block, type, text: remaining);
        }
      case _SpecialCommand.footnote:
        if (!range.isCollapsed) c.replace(range.start, range.end, RichText(''));
        _insertFootnote();
      case final _SpecialCommand command:
        final source = _commandSource(command);
        if (address.$2 != null || remaining.text.isNotEmpty) {
          if (!range.isCollapsed) {
            c.replace(range.start, range.end, RichText(''));
          }
          _insertBlocks(parseBlocks(source));
        } else if (command == _SpecialCommand.callout) {
          _convertBlock(
            block,
            BlockType.quote,
            text: parseBlocks(source).single.text,
          );
        } else {
          _convertBlock(block, BlockType.raw, text: remaining, source: source);
        }
    }
  }

  String _commandSource(_SpecialCommand command) => switch (command) {
    _SpecialCommand.math => '```math\nx^2\n```',
    _SpecialCommand.mermaid => '```mermaid\nflowchart TD\n  A --> B\n```',
    _SpecialCommand.callout => '> [!note]\n> ${context.tr('Callout text')}',
    _SpecialCommand.chart => VisualBlock(
      kind: VisualKind.chart,
      title: context.tr('Chart'),
      items: [
        VisualItem(context.tr('A'), value: 1),
        VisualItem(context.tr('B'), value: 2),
      ],
    ).markdown,
    _SpecialCommand.mindmap => VisualBlock(
      kind: VisualKind.mindmap,
      title: context.tr('Mind map'),
      items: [VisualItem(context.tr('Topic'))],
    ).markdown,
    _SpecialCommand.footnote => throw StateError('Footnotes use inline marks'),
  };

  Widget _suggestionOverlay(BuildContext context) => ListenableBuilder(
    listenable: _suggestions,
    builder: (context, _) {
      final field = _suggestions.field;
      final items = _suggestions.items;
      if (field == null || items.isEmpty) return const SizedBox.shrink();
      final edit = field.editable;
      final anchor = field.key.currentContext?.findRenderObject();
      final media = MediaQuery.of(context);
      var local = const Offset(0, Density.row);
      var bottom = 0.0;
      if (edit != null && edit.hasSize && anchor is RenderBox) {
        final c = field.controller;
        final position = TextPosition(
          offset: c.selection.extentOffset.clamp(0, c.text.length),
        );
        final caret = edit.getLocalRectForCaret(position);
        final global = edit.localToGlobal(caret.bottomLeft);
        local = anchor.globalToLocal(global);
        bottom = overlayPoint(context, global).dy;
      }
      final height = items.length.clamp(1, 6) * Density.row + Sp.sm;
      final above =
          bottom + height + Sp.xs > media.size.height - media.viewInsets.bottom;
      final p = context.palette;
      return Positioned(
        width: 224,
        height: height,
        child: CompositedTransformFollower(
          link: field.layer,
          showWhenUnlinked: false,
          followerAnchor: above ? Alignment.bottomLeft : Alignment.topLeft,
          offset: local + Offset(0, above ? -Density.row : Sp.xs),
          child: TextFieldTapRegion(
            child: Material(
              color: p.editorBg,
              elevation: 8,
              clipBehavior: Clip.antiAlias,
              shape: Squircle.border(Rad.lg, side: BorderSide(color: p.border)),
              child: Padding(
                padding: const EdgeInsets.all(Sp.xs),
                child: ListView.builder(
                  controller: _suggestions.scroll,
                  padding: EdgeInsets.zero,
                  itemExtent: Density.row,
                  itemCount: items.length,
                  itemBuilder: (context, index) => AppPressable(
                    onTap: items[index].command == null
                        ? null
                        : () => _chooseSuggestion(items[index]),
                    builder: (context, state) => Container(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                      decoration: BoxDecoration(
                        color:
                            !state.disabled &&
                                (_suggestions.index == index || state.hover)
                            ? p.menuHover
                            : null,
                        borderRadius: BorderRadius.circular(Rad.sm),
                      ),
                      child: Row(
                        spacing: Sp.sm,
                        children: [
                          if (items[index].icon case final icon?)
                            Icon(icon, size: Density.icon, color: p.textMuted),
                          Expanded(
                            child: Text(
                              items[index].label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: state.disabled ? p.textMuted : p.text,
                                fontSize: Fs.small,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
