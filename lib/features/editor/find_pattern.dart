/// How Find in note matches text.
typedef FindOptions = ({bool caseSensitive, bool wholeWord, bool regex});

const FindOptions plainFind = (
  caseSensitive: false,
  wholeWord: false,
  regex: false,
);

final _wordChar = RegExp(r'[\p{L}\p{N}_]', unicode: true);

/// The pattern for [query], or null when it is empty or, in regex mode, not
/// a valid expression.
RegExp? findPattern(String query, FindOptions options) {
  if (query.isEmpty) return null;
  try {
    return RegExp(
      options.regex ? query : RegExp.escape(query),
      caseSensitive: options.caseSensitive,
    );
  } on FormatException {
    return null;
  }
}

/// Non-empty matches of [pattern] in [text]; with whole words on, only
/// matches with no letter or digit right before or after them.
Iterable<RegExpMatch> findMatches(
  RegExp pattern,
  String text,
  FindOptions options,
) => pattern.allMatches(text).where((m) {
  if (m.end <= m.start) return false;
  if (!options.wholeWord) return true;
  bool word(int i) => i >= 0 && i < text.length && _wordChar.hasMatch(text[i]);
  return !word(m.start - 1) && !word(m.end);
});
