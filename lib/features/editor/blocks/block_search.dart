part of 'block_editor.dart';

class BlockSearchMatch {
  const BlockSearchMatch._(this._address, this._range);
  final _FieldKey _address;
  final TextRange _range;
}

extension _BlockSearch on BlockEditorState {
  List<BlockSearchMatch> _find(String query, FindOptions options) {
    final pattern = findPattern(query, options);
    if (pattern == null) {
      _clearFind();
      return [];
    }
    final matches = <BlockSearchMatch>[];
    for (final block in _blocks) {
      if (block.type.hasText) {
        for (final match in findMatches(pattern, block.text.text, options)) {
          matches.add(
            BlockSearchMatch._((
              block.id,
              null,
            ), TextRange(start: match.start, end: match.end)),
          );
        }
      } else if (block.type == BlockType.table && block.table != null) {
        for (final (row, cells) in block.table!.rows.indexed) {
          for (final (column, cell) in cells.indexed) {
            for (final match in findMatches(pattern, cell.text, options)) {
              matches.add(
                BlockSearchMatch._((
                  block.id,
                  (row, column),
                ), TextRange(start: match.start, end: match.end)),
              );
            }
          }
        }
      }
    }
    final next = <_FieldKey, List<TextRange>>{};
    for (final match in matches) {
      next.putIfAbsent(match._address, () => []).add(match._range);
    }
    final changed = {..._findRanges.keys, ...next.keys};
    _findRanges
      ..clear()
      ..addAll(next);
    for (final key in changed) {
      _fields[key]?.controller.setSearchRanges(_findRanges[key] ?? []);
    }
    return matches;
  }

  void _clearFind() {
    final keys = _findRanges.keys.toList();
    _findRanges.clear();
    for (final key in keys) {
      _fields[key]?.controller.setSearchRanges([]);
    }
    _clearSearch();
  }

  /// Marks [match] as the current one, so it stands out from the other
  /// matches, and scrolls its block into view.
  void _navigateFind(BlockSearchMatch match) {
    _clearSearch();
    _searchField = match._address;
    _searchRange = match._range;
    if (_fields[_searchField]?.controller case final controller?) {
      controller.searchMatch = _searchRange;
      controller.load(controller.rich, selection: controller.selection);
    }
    unawaited(_reveal(match._address.$1));
  }

  void _replaceFind(Iterable<BlockSearchMatch> matches, String replacement) {
    if (widget.readOnly) return;
    final byField = <_FieldKey, List<TextRange>>{};
    for (final match in matches) {
      byField.putIfAbsent(match._address, () => []).add(match._range);
    }
    if (byField.isEmpty) return;
    _remember();
    for (final entry in byField.entries) {
      final block = _block(entry.key.$1);
      if (block == null) continue;
      final address = entry.key.$2;
      var rich = _content(block, address);
      for (final range in entry.value.reversed) {
        if (range.end > rich.text.length) continue;
        // Preserve styles that cover the replaced text. Ranges with partial
        // overlap are clipped by RichText.replace, just as they are on paste.
        final styles = rich.marks.where(
          (mark) => mark.start <= range.start && mark.end >= range.end,
        );
        rich = rich.replace(
          range.start,
          range.end,
          RichText(replacement, [
            for (final style in styles) style.range(0, replacement.length),
          ]),
        );
      }
      _blocks[_indexes[block.id]!] = _withText(block, address, rich);
    }
    _refreshFields();
    _documentChanged();
    _flushDocument();
  }
}
