import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import 'find_pattern.dart';
import 'syntax_controller.dart';
import 'blocks/block_editor.dart';
import '../../core/widgets/kit/text_menu.dart';

List<TextRange> findTextMatches(
  String text,
  String query, {
  bool caseSensitive = false,
  bool wholeWord = false,
  bool regex = false,
}) {
  final FindOptions options = (
    caseSensitive: caseSensitive,
    wholeWord: wholeWord,
    regex: regex,
  );
  final pattern = findPattern(query, options);
  if (pattern == null) return [];
  return findMatches(
    pattern,
    text,
    options,
  ).map((m) => TextRange(start: m.start, end: m.end)).toList();
}

class FindReplaceBar extends StatefulWidget {
  const FindReplaceBar({
    super.key,
    required this.controller,
    required this.replace,
    required this.readOnly,
    required this.onNavigate,
    required this.onChanged,
    required this.onClose,
    this.blocks,
    this.focusRequest = 0,
  });
  final SyntaxController controller;
  final BlockEditorHandle? blocks;
  final int focusRequest;
  final bool replace;
  final bool readOnly;
  final ValueChanged<TextRange> onNavigate;
  final VoidCallback onChanged;
  final VoidCallback onClose;
  @override
  State<FindReplaceBar> createState() => _FindReplaceBarState();
}

class _FindReplaceBarState extends State<FindReplaceBar> {
  final _query = TextEditingController();
  final _replacement = TextEditingController();
  final _focus = FocusNode();
  List<TextRange> _matches = [];
  List<BlockSearchMatch> _blockMatches = [];
  int get _matchCount =>
      widget.blocks == null ? _matches.length : _blockMatches.length;
  String _lastText = '';
  int _index = 0;
  bool _case = false, _word = false, _regex = false;

  FindOptions get _options =>
      (caseSensitive: _case, wholeWord: _word, regex: _regex);

  /// A regular expression that does not parse.
  bool get _invalid =>
      _regex &&
      _query.text.isNotEmpty &&
      findPattern(_query.text, _options) == null;

  @override
  void initState() {
    super.initState();
    _lastText = widget.controller.text;
    // Selected text on one line becomes the search, as in other editors.
    final source = widget.blocks?.target?.controller ?? widget.controller;
    final selection = source.selection;
    if (selection.isValid && !selection.isCollapsed) {
      final picked = selection.textInside(source.text);
      if (picked.trim().isNotEmpty &&
          picked.length <= 200 &&
          !picked.contains('\n')) {
        _query.text = picked;
        _query.selection = TextSelection(
          baseOffset: 0,
          extentOffset: picked.length,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _search();
        });
      }
    }
    widget.controller.addListener(_edited);
    widget.blocks?.documentChanges.addListener(_search);
  }

  void _edited() {
    if (_lastText != widget.controller.text) {
      _lastText = widget.controller.text;
      if (widget.blocks == null) _search();
    }
  }

  @override
  void didUpdateWidget(FindReplaceBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusRequest != widget.focusRequest) {
      _focus.requestFocus();
      _query.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _query.text.length,
      );
    }
    if (oldWidget.blocks != widget.blocks) {
      oldWidget.blocks?.documentChanges.removeListener(_search);
      widget.blocks?.documentChanges.addListener(_search);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        oldWidget.blocks?.clearSearch();
        _search();
      });
    }
  }

  void _search() {
    if (widget.blocks case final blocks?) {
      _blockMatches = blocks.find(_query.text, options: _options);
      _index = _matchCount == 0 ? 0 : _index.clamp(0, _matchCount - 1);
      if (mounted) setState(() {});
      return;
    }
    _matches = findTextMatches(
      widget.controller.text,
      _query.text,
      caseSensitive: _case,
      wholeWord: _word,
      regex: _regex,
    );
    _index = _matches.isEmpty ? 0 : _index.clamp(0, _matches.length - 1);
    widget.controller.searchQuery = _query.text;
    widget.controller.searchCaseSensitive = _case;
    widget.controller.setSearchMode(wholeWord: _word, regex: _regex);
    if (mounted) setState(() {});
  }

  void _navigate(int step) {
    if (_matchCount == 0) return;
    setState(() => _index = (_index + step) % _matchCount);
    if (widget.blocks case final blocks?) {
      blocks.navigateFind(_blockMatches[_index]);
      _focus.requestFocus();
      return;
    }
    final range = _matches[_index];
    widget.controller.selection = TextSelection(
      baseOffset: range.start,
      extentOffset: range.end,
    );
    widget.onNavigate(range);
    _focus.requestFocus();
  }

  void _replace(bool all) {
    if (_matchCount == 0 || widget.readOnly) return;
    if (widget.blocks case final blocks?) {
      blocks.replaceFind(
        all ? _blockMatches : [_blockMatches[_index]],
        _replacement.text,
      );
      _search();
      return;
    }
    final text = widget.controller.text;
    var next = text;
    final ranges = all ? _matches.reversed : [_matches[_index]];
    for (final range in ranges) {
      next = next.replaceRange(range.start, range.end, _replacement.text);
    }
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: (_matches[_index].start + _replacement.text.length).clamp(
          0,
          next.length,
        ),
      ),
    );
    widget.onChanged();
    _search();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_edited);
    final blocks = widget.blocks;
    if (blocks != null) {
      blocks.documentChanges.removeListener(_search);
      WidgetsBinding.instance.addPostFrameCallback((_) => blocks.clearSearch());
    }
    final controller = widget.controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.searchQuery = '';
      controller.setSearchMode(wholeWord: false, regex: false);
    });
    _query.dispose();
    _replacement.dispose();
    _focus.dispose();
    super.dispose();
  }

  Widget _toggle(
    String tooltip,
    bool on,
    Widget icon,
    VoidCallback flip, {
    bool compact = false,
  }) => IconButton(
    mouseCursor: WidgetStateMouseCursor.clickable,
    tooltip: context.tr(tooltip),
    isSelected: on,
    iconSize: compact ? 18 : null,
    visualDensity: compact ? VisualDensity.compact : null,
    onPressed: () {
      flip();
      _search();
    },
    icon: icon,
  );

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
          _navigate(-1),
      const SingleActivator(LogicalKeyboardKey.f3): () => _navigate(1),
      const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
          _navigate(-1),
    },
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 400;
              final options = [
                if (!narrow || _word)
                  _toggle(
                    'Whole word',
                    _word,
                    const Icon(LucideIcons.wholeWord),
                    () => _word = !_word,
                    compact: true,
                  ),
                if (!narrow || _regex)
                  _toggle(
                    'Regular expression',
                    _regex,
                    const Icon(LucideIcons.regex),
                    () => _regex = !_regex,
                    compact: true,
                  ),
              ];
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          contextMenuBuilder: fieldMenu,
                          autofocus: true,
                          focusNode: _focus,
                          controller: _query,
                          onChanged: (_) {
                            _index = 0;
                            _search();
                            if (_matchCount != 0) _navigate(0);
                          },
                          onSubmitted: (_) => _navigate(1),
                          style: _invalid
                              ? TextStyle(color: context.palette.dangerText)
                              : null,
                          decoration: InputDecoration(
                            hintText: context.tr('Find in note'),
                            isDense: true,
                          ),
                        ),
                      ),
                      _toggle(
                        'Match case',
                        _case,
                        const Text('Aa'),
                        () => _case = !_case,
                      ),
                      if (!narrow) ...options,
                      Tooltip(
                        message: _invalid
                            ? context.tr('Invalid regular expression')
                            : '',
                        child: Text(
                          '${_matchCount == 0 ? 0 : _index + 1}/$_matchCount',
                        ),
                      ),
                      IconButton(
                        mouseCursor: WidgetStateMouseCursor.clickable,
                        tooltip: context.tr('Previous match'),
                        onPressed: _matchCount == 0
                            ? null
                            : () => _navigate(-1),
                        icon: const Icon(LucideIcons.chevronUp),
                      ),
                      IconButton(
                        mouseCursor: WidgetStateMouseCursor.clickable,
                        tooltip: context.tr('Next match'),
                        onPressed: _matchCount == 0 ? null : () => _navigate(1),
                        icon: const Icon(LucideIcons.chevronDown),
                      ),
                      IconButton(
                        mouseCursor: WidgetStateMouseCursor.clickable,
                        tooltip: context.tr('Close'),
                        onPressed: widget.onClose,
                        icon: const Icon(LucideIcons.x),
                      ),
                    ],
                  ),
                  if (narrow && options.isNotEmpty) Row(children: options),
                ],
              );
            },
          ),
          if (widget.replace && !widget.readOnly) ...[
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (_, constraints) => Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: constraints.maxWidth > 450
                        ? constraints.maxWidth - 225
                        : constraints.maxWidth,
                    child: TextField(
                      contextMenuBuilder: fieldMenu,
                      controller: _replacement,
                      onSubmitted: (_) => _replace(false),
                      decoration: InputDecoration(
                        hintText: context.tr('Replace with'),
                        isDense: true,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _matchCount == 0 ? null : () => _replace(false),
                    child: Text(context.tr('Replace')),
                  ),
                  TextButton(
                    onPressed: _matchCount == 0 ? null : () => _replace(true),
                    child: Text(context.tr('Replace all')),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
