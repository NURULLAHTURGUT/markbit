part of 'canvas_note.dart';

/// Open the destination through the same live session the editor uses. This
/// preserves unflushed edits and makes adding several cards one undo step.
Future<bool> addNotesToCanvas(
  BuildContext context,
  Iterable<String> ids,
) async {
  final scope = ProviderScope.containerOf(context);
  final notes = scope.read(libraryProvider).notes;
  final sources = ids
      .toSet()
      .where(
        (id) =>
            notes[id]?.trashed == false && notes[id]?.kind != NoteKind.canvas,
      )
      .toList();
  if (sources.isEmpty) return false;
  final boards =
      notes.values
          .where(
            (n) => n.kind == NoteKind.canvas && !n.trashed && n.canvas != null,
          )
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final choice = await showSearchablePicker<String>(
    context,
    title: context.tr('Add to canvas'),
    options: [
      PickerOption('', context.tr('New canvas'), icon: LucideIcons.plus),
      for (final n in boards)
        PickerOption(n.id, n.displayTitle, icon: LucideIcons.shapes),
    ],
  );
  if (!context.mounted || choice == null) return false;
  String? title;
  if (choice.isEmpty) {
    title = await promptText(
      context,
      title: context.tr('New canvas'),
      initial: sources.length == 1
          ? notes[sources.first]!.displayTitle
          : context.tr('Untitled canvas'),
      confirmLabel: context.tr('Create'),
    );
    if (!context.mounted || title == null) return false;
  }
  final persistence = scope.read(persistenceProvider);
  persistence.flushEditors();
  final latest = scope.read(libraryProvider).notes;
  final live = [
    for (final id in sources)
      if (latest[id] case final n? when !n.trashed && n.kind != NoteKind.canvas)
        n,
  ];
  if (live.isEmpty) return false;
  final target = choice.isEmpty
      ? scope
            .read(libraryProvider.notifier)
            .createNote(
              kind: NoteKind.canvas,
              notebookId: live.first.notebookId,
              title: title!,
              body: CanvasDocument().encode(),
            )
      : latest[choice];
  if (target == null || target.trashed || target.canvas == null) {
    showToast(context, context.tr('Note not found'));
    return false;
  }
  scope.read(openNoteProvider.notifier).open(target.id);
  final controller = scope.read(_canvasSession(target.id));
  final present = controller.document.linkedNoteIds;
  final missing = live.where((n) => !present.contains(n.id));
  if (missing.isEmpty) {
    revealCanvasCards(scope, target.id, sources.toSet());
    return true;
  }
  controller.place(
    CanvasDocument(
      nodes: [
        for (final (i, n) in missing.indexed)
          CanvasNode(
            kind: CanvasKind.noteCard,
            noteId: n.id,
            title: n.displayTitle,
            icon: 'note',
            rect: Rect.fromLTWH(268.0 * (i % 3), 150.0 * (i ~/ 3), 244, 126),
          ),
      ],
    ),
  );
  persistence.flushEditors();
  return true;
}

void revealCanvasCards(
  ProviderContainer scope,
  String board,
  Set<String> noteIds,
) {
  final controller = scope.read(_canvasSession(board));
  final ids = {
    for (final n in controller.document.nodes)
      if (n.kind == CanvasKind.noteCard && noteIds.contains(n.noteId)) n.id,
  };
  if (ids.isEmpty) return;
  controller.select(ids: ids);
  controller.revealSelection();
}
