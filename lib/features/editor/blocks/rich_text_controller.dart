// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide RichText;

import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../highlight/highlighter.dart';
import 'block_model.dart';

typedef RichEdit =
    void Function(
      RichText previous,
      TextSelection selection, {
      RichText? literal,
      bool typing,
    });

class RichTextController extends TextEditingController {
  RichTextController(RichText rich, {this.onEdit, this.codeLanguage})
    : _rich = rich,
      super(text: rich.text);

  RichText _rich;
  RichText get rich => _rich;
  List<Mark> get marks => _rich.marks;
  final RichEdit? onEdit;
  String? codeLanguage;
  TextRange? searchMatch;
  List<TextRange> _searchRanges = const [];

  void setSearchRanges(List<TextRange> ranges) {
    _searchRanges = ranges;
    notifyListeners();
  }

  /// The part of this field inside a selection that spans several blocks.
  /// Drawn like a selection, since the field itself is not focused.
  TextRange? get span => _span;
  TextRange? _span;
  void setSpan(TextRange? range) {
    if (range == _span) return;
    _span = range;
    notifyListeners();
  }

  final _pending = <MarkType, Mark?>{};
  static final _autoformat = RegExp(
    r'(?<![\\*_~=\x60])(?:\*\*(?=\S).+?(?<=\S)\*\*|(?<!\*)\*(?=\S)[^*\n]+?(?<=\S)\*|_(?=\S)[^_\n]+?(?<=\S)_|\x60[^\x60\n]+\x60|~~(?=\S).+?(?<=\S)~~|==(?=\S).+?(?<=\S)==|\[[^\[\]\n]+\]\([^\s\r\n]+\))$',
  );

  (int, int, int) _editedRange(TextEditingValue old, TextEditingValue next) {
    final before = old.text;
    final after = next.text;
    final delta = after.length - before.length;
    if (old.selection.isValid &&
        next.selection.isValid &&
        next.selection.isCollapsed) {
      final caret = next.selection.extentOffset;
      final start = caret < old.selection.start ? caret : old.selection.start;
      final end = caret - delta;
      if (start <= caret &&
          end >= old.selection.end &&
          end <= before.length &&
          before.substring(0, start) == after.substring(0, start) &&
          before.substring(end) == after.substring(caret)) {
        return (start, end, caret);
      }
    }
    var start = 0;
    var oldEnd = before.length;
    var newEnd = after.length;
    while (start < oldEnd &&
        start < newEnd &&
        before.codeUnitAt(start) == after.codeUnitAt(start)) {
      start++;
    }
    while (oldEnd > start &&
        newEnd > start &&
        before.codeUnitAt(oldEnd - 1) == after.codeUnitAt(newEnd - 1)) {
      oldEnd--;
      newEnd--;
    }
    return (start, oldEnd, newEnd);
  }

  @override
  set value(TextEditingValue next) {
    final old = super.value;
    if (old.text == next.text) {
      if (old.selection != next.selection) _pending.clear();
      if (old.composing.isCollapsed || !next.composing.isCollapsed) {
        super.value = next;
        return;
      }
    }

    final (start, oldEnd, newEnd) = _editedRange(old, next);
    final inserted = newEnd - start;
    final delta = next.text.length - old.text.length;
    final changed = <Mark>[];
    for (final mark in marks) {
      if (mark.start < start) {
        changed.add(mark.range(mark.start, mark.end.clamp(mark.start, start)));
      }
      if (mark.end > oldEnd) {
        changed.add(
          mark.range(
            mark.start.clamp(oldEnd, mark.end) + delta,
            mark.end + delta,
          ),
        );
      }
      final extendsAtEnd =
          mark.type != MarkType.link && mark.type != MarkType.code;
      if (inserted > 0 &&
          !_pending.containsKey(mark.type) &&
          (mark.start < start &&
                  (mark.end > start || (extendsAtEnd && mark.end == start)) ||
              mark.start <= start && mark.end >= oldEnd && start < oldEnd)) {
        changed.add(mark.range(start, newEnd));
      }
    }
    if (inserted > 0) {
      for (final mark in _pending.values.nonNulls) {
        changed.add(mark.range(start, newEnd));
      }
    }
    final previous = _rich;
    final literal = RichText(next.text, changed);
    _rich = literal;
    if (codeLanguage == null &&
        next.composing.isCollapsed &&
        next.selection.isValid &&
        next.selection.isCollapsed &&
        (inserted > 0 || old.text == next.text)) {
      final caret = next.selection.extentOffset;
      final match = _autoformat.firstMatch(next.text.substring(0, caret));
      if (match != null &&
          !literal.marks.any(
            (m) =>
                (m.type == MarkType.code || m.type == MarkType.link) &&
                m.start < match.end &&
                m.end > match.start,
          )) {
        final formatted = parseInline(match[0]!);
        if (formatted.marks.isNotEmpty) {
          final inherited = literal.marks.where(
            (mark) => mark.start <= match.start && mark.end >= caret,
          );
          final replacement = RichText(formatted.text, [
            ...formatted.marks,
            for (final mark in inherited) mark.range(0, formatted.text.length),
          ]);
          _rich = literal.replace(match.start, caret, replacement);
          super.value = TextEditingValue(
            text: _rich.text,
            selection: TextSelection.collapsed(
              offset: match.start + formatted.text.length,
            ),
          );
          onEdit?.call(
            previous,
            old.selection,
            literal: literal,
            typing: false,
          );
          return;
        }
      }
    }
    super.value = next;
    if (old.text != next.text) {
      onEdit?.call(previous, old.selection, typing: true);
    }
  }

  void load(RichText rich, {TextSelection? selection}) {
    if (identical(rich, _rich) && selection == null) return;
    final oldSelection = selection ?? this.selection;
    _rich = rich;
    _pending.clear();
    final next = TextEditingValue(
      text: rich.text,
      selection: TextSelection(
        baseOffset: oldSelection.baseOffset.clamp(0, rich.text.length),
        extentOffset: oldSelection.extentOffset.clamp(0, rich.text.length),
      ),
    );
    if (next == value) {
      notifyListeners();
    } else {
      super.value = next;
    }
  }

  bool hasMark(MarkType type, [TextSelection? range]) {
    final selected = range ?? selection;
    if (!selected.isValid) return false;
    if (selected.isCollapsed && _pending.containsKey(type)) {
      return _pending[type] != null;
    }
    return marks.any(
      (mark) =>
          mark.type == type &&
          mark.start <= selected.start &&
          mark.end >= selected.end &&
          (!selected.isCollapsed ||
              mark.start < selected.start &&
                  (mark.end > selected.end ||
                      type != MarkType.code && type != MarkType.link)),
    );
  }

  void toggleMark(MarkType type, [TextSelection? range]) =>
      setMark(type, remove: hasMark(type, range), range: range);

  void setMark(
    MarkType type, {
    bool remove = false,
    String? color,
    String? href,
    String? wiki,
    TextSelection? range,
  }) {
    final selected = range ?? selection;
    if (!selected.isValid || codeLanguage != null) return;
    final start = selected.start;
    final end = selected.end;
    if (start == end) {
      _pending[type] = remove
          ? null
          : Mark(0, 0, type, color: color, href: href, wiki: wiki);
      notifyListeners();
      return;
    }
    final previous = _rich;
    _rich = RichText(text, [
      for (final mark in marks)
        if (mark.type != type || mark.end <= start || mark.start >= end)
          mark
        else ...[
          if (mark.start < start) mark.range(mark.start, start),
          if (mark.end > end) mark.range(end, mark.end),
        ],
      if (!remove) Mark(start, end, type, color: color, href: href, wiki: wiki),
    ]);
    notifyListeners();
    onEdit?.call(previous, selected, typing: false);
  }

  void clearFormatting() {
    final selected = selection;
    if (!selected.isValid || selected.isCollapsed || codeLanguage != null) {
      return;
    }
    final slice = _rich.slice(selected.start, selected.end);
    if (slice.marks.every((mark) => mark.type == MarkType.link)) return;
    final previous = _rich;
    load(
      _rich.replace(
        selected.start,
        selected.end,
        RichText(
          slice.text,
          slice.marks.where((mark) => mark.type == MarkType.link),
        ),
      ),
      selection: selected,
    );
    onEdit?.call(previous, selected, typing: false);
  }

  void replace(int start, int end, RichText replacement) {
    final old = _rich;
    final selected = selection;
    load(
      _rich.replace(start, end, replacement),
      selection: TextSelection.collapsed(
        offset: start + replacement.text.length,
      ),
    );
    onEdit?.call(old, selected, typing: false);
  }

  Mark? linkAt(int offset) => marks
      .where(
        (mark) =>
            mark.type == MarkType.link &&
            mark.start <= offset &&
            mark.end > offset,
      )
      .firstOrNull;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final palette = context.palette;
    final base = style ?? const TextStyle();
    if (codeLanguage case final language?
        when searchMatch == null &&
            _searchRanges.isEmpty &&
            _span == null &&
            (!withComposing || value.composing.isCollapsed)) {
      return buildHighlightedSpan(
        text,
        tokenizeCode(text, language),
        base,
        palette,
      );
    }
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final found = searchMatch;
    final boundaries = <int>{0, text.length};
    for (final mark in marks) {
      boundaries.addAll([mark.start, mark.end]);
    }
    for (final range in [composing, found, _span, ..._searchRanges]) {
      if (range != null && range.isValid && range.end <= text.length) {
        boundaries.addAll([range.start, range.end]);
      }
    }
    final edges = boundaries.toList()..sort();
    return TextSpan(
      style: base,
      children: [
        for (var i = 0; i < edges.length - 1; i++)
          TextSpan(
            text: text.substring(edges[i], edges[i + 1]),
            style: _style(
              context,
              palette,
              base,
              edges[i],
              edges[i + 1],
              composing,
              found,
            ),
          ),
      ],
    );
  }

  TextStyle _style(
    BuildContext context,
    AppPalette p,
    TextStyle style,
    int start,
    int end,
    TextRange composing,
    TextRange? found,
  ) {
    final decorations = <TextDecoration>[?style.decoration];
    final dark = Theme.of(context).brightness == Brightness.dark;
    for (final mark in marks.where((m) => m.start <= start && m.end >= end)) {
      switch (mark.type) {
        case MarkType.bold:
          style = style.copyWith(fontWeight: FontWeight.w700);
        case MarkType.italic:
          style = style.copyWith(fontStyle: FontStyle.italic);
        case MarkType.strike:
          style = style.copyWith(color: p.textMuted);
          decorations.add(TextDecoration.lineThrough);
        case MarkType.code:
          style = style.copyWith(
            fontFamily: AppTheme.mono(size: 13).fontFamily,
            fontSize: (style.fontSize ?? 15) * .9,
            color: p.synString,
            backgroundColor: p.codeBg,
          );
        case MarkType.highlight:
          style = style.copyWith(
            backgroundColor: dark
                ? const Color(0x66A16207)
                : const Color(0x80FDE68A),
          );
        case MarkType.link:
          style = style.copyWith(
            color: p.accent,
            backgroundColor: mark.wiki == null
                ? null
                : p.accent.withValues(alpha: .10),
          );
          decorations.add(TextDecoration.underline);
        case MarkType.color:
          final hex = int.tryParse(mark.color ?? '', radix: 16);
          if (hex != null) {
            style = style.copyWith(color: Color(0xFF000000 | hex));
          }
        case MarkType.fontSize:
          final size = double.tryParse(mark.color ?? '');
          if (size != null) style = style.copyWith(fontSize: size * 4 / 3);
        case MarkType.fontFamily:
          style = style.copyWith(fontFamily: mark.color);
      }
    }
    if (composing.start <= start && composing.end >= end) {
      decorations.add(TextDecoration.underline);
    }
    // The current match is drawn stronger than the other matches, so Next,
    // Previous and Replace show which occurrence they act on.
    if (found != null && found.start <= start && found.end >= end) {
      style = style.copyWith(
        backgroundColor: p.accent.withValues(alpha: .62),
        color: Colors.white,
      );
    } else if (_searchRanges.any(
      (range) => range.start <= start && range.end >= end,
    )) {
      style = style.copyWith(backgroundColor: p.accent.withValues(alpha: .24));
    }
    if (_span case final span?
        when start < end && span.start <= start && span.end >= end) {
      style = style.copyWith(
        backgroundColor:
            Theme.of(context).textSelectionTheme.selectionColor ??
            p.accent.withValues(alpha: .3),
      );
    }
    return style.copyWith(decoration: TextDecoration.combine(decorations));
  }
}
