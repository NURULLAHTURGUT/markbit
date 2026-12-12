import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/note.dart';
import '../domain/markdown_utils.dart';
import 'providers.dart';

String _digest(String text) => sha256.convert(utf8.encode(text)).toString();

/// The line number can change when paragraphs are inserted. Resolve by
/// heading text and occurrence, retaining no note text in preferences.
final _occurrences = Expando<Map<int, int>>();

Map<int, int> _countOccurrences(List<Heading> headings) {
  final counts = <String, int>{};
  final index = <int, int>{};
  for (final h in headings) {
    final n = counts[h.text] ?? 0;
    index[h.line] = n;
    counts[h.text] = n + 1;
  }
  return index;
}

String headingKey(String noteId, Heading heading, List<Heading> headings) {
  final occurrences = _occurrences[headings] ??= _countOccurrences(headings);
  final occurrence = occurrences[heading.line] ?? 0;
  return '$noteId:${_digest(heading.text)}:$occurrence';
}

typedef SavedHeading = ({String key, Note note, Heading heading, int start});

class HeadingBookmarks extends Notifier<List<String>> {
  late String _key;
  @override
  List<String> build() {
    final location = ref.watch(libraryRepositoryProvider).location;
    _key = 'heading_bookmarks_${_digest(location)}';
    return ref.read(sharedPrefsProvider).getStringList(_key) ?? const [];
  }

  void toggle(String key) {
    state = state.contains(key)
        ? state.where((k) => k != key).toList()
        : [key, ...state];
    ref.read(sharedPrefsProvider).setStringList(_key, state);
  }
}

final headingBookmarksProvider =
    NotifierProvider<HeadingBookmarks, List<String>>(HeadingBookmarks.new);

final _index = Expando<Map<String, SavedHeading>>();
Map<String, SavedHeading> _headings(Note n) {
  final entries = <String, SavedHeading>{};
  var cursor = 0, line = 0;
  final headings = extractHeadings(n.body);
  for (final h in headings) {
    while (line < h.line) {
      cursor = n.body.indexOf('\n', cursor) + 1;
      line++;
    }
    final key = headingKey(n.id, h, headings);
    entries[key] = (key: key, note: n, heading: h, start: cursor);
  }
  return entries;
}

Map<String, SavedHeading> noteHeadings(Note n) {
  if (n.isLocked || n.trashed || n.kind != NoteKind.markdown) return const {};
  return _index[n] ??= Map.unmodifiable(_headings(n));
}

String sectionBody(SavedHeading entry) {
  final note = entry.note;
  final following = noteHeadings(note).values
      .where(
        (e) => e.start > entry.start && e.heading.level <= entry.heading.level,
      )
      .firstOrNull;
  final end = following?.start ?? note.body.length;
  final newline = note.body.indexOf('\n', entry.start);
  if (newline < 0 || newline >= end) return '';
  return note.body
      .substring(newline + 1, end)
      .replaceFirst(RegExp(r'^ {0,3}(?:=+|-+)\s*\n'), '')
      .trim();
}

final savedHeadingsProvider = Provider<List<SavedHeading>>((ref) {
  final keys = ref.watch(headingBookmarksProvider);
  if (keys.isEmpty) return const [];
  final notes = ref.watch(libraryProvider.select((s) => s.notes));
  final out = <SavedHeading>[];
  for (final key in keys) {
    final parts = key.split(':');
    if (parts.length < 3) continue;
    final n = notes[parts.take(parts.length - 2).join(':')];
    if (n == null || n.trashed || n.isLocked || n.kind != NoteKind.markdown) {
      continue;
    }
    final saved = noteHeadings(n)[key];
    if (saved != null) out.add(saved);
  }
  return out;
});
