import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/note.dart';
import '../domain/languages.dart';
import '../core/l10n/app_strings.dart';
import '../features/canvas/canvas_model.dart';
import 'providers.dart';
import 'ui_providers.dart';

/// Creates a note that inherits the current navigation context (notebook,
/// tag or status the user is browsing). Inline capture leaves navigation alone.
Note createNoteInContext(
  ProviderContainer c, {
  NoteKind kind = NoteKind.markdown,
  String? language,
  NoteStatus? status,
  bool open = true,
  String? title,
  String? body,
}) {
  final nav = c.read(navFilterProvider);
  final lib = c.read(libraryProvider.notifier);
  final lang = Languages.find(language);
  final tagId = nav.kind == NavKind.tag ? nav.id : null;

  final note = lib.createNote(
    kind: kind,
    language: kind == NoteKind.code ? (lang?.id ?? 'python') : null,
    notebookId: nav.kind == NavKind.notebook ? nav.id : null,
    tagIds: tagId != null && !tagId.startsWith('path:') ? [tagId] : const [],
    status:
        status ??
        (nav.kind == NavKind.status
            ? (nav.status ?? NoteStatus.none)
            : NoteStatus.none),
    title:
        title ??
        (kind == NoteKind.code
            ? 'untitled.${lang?.extension ?? 'py'}'
            : kind == NoteKind.canvas
            ? trs('Untitled canvas')
            : ''),
    body:
        body ??
        (kind == NoteKind.code
            ? (lang?.sample ?? '')
            : kind == NoteKind.canvas
            ? CanvasDocument().encode()
            : ''),
  );

  if (!open) return note;

  // A new note should be visible in the list that is currently shown.
  // Canvases are listed on the Canvas page only.
  if (kind == NoteKind.canvas && nav.kind != NavKind.canvas) {
    c.read(navFilterProvider.notifier).select(const NavFilter.canvas());
  } else if (nav.kind == NavKind.trash ||
      nav.kind == NavKind.canvas && kind != NoteKind.canvas) {
    c.read(navFilterProvider.notifier).select(const NavFilter.all());
  }
  c.read(searchTextProvider.notifier).set('');
  c.read(openNoteProvider.notifier).open(note.id);
  return note;
}
