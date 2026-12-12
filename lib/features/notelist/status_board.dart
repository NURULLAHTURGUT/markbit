part of 'notes_overview.dart';

void _moveToStatus(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
  NoteStatus next,
) {
  final container = ProviderScope.containerOf(context);
  final library = container.read(libraryProvider.notifier);
  final notes = ref.read(libraryProvider).notes;
  final changed = <String, NoteStatus>{};
  for (final id in ids) {
    final n = notes[id];
    if (n == null ||
        n.trashed ||
        n.status == next ||
        n.kind == NoteKind.canvas) {
      continue;
    }
    changed[id] = n.status;
    library.setStatus(id, next);
  }
  if (changed.isEmpty) return;
  showToast(
    context,
    '${context.tr('Status')} · ${context.tr(next.label)} (${changed.length})',
    actionLabel: context.tr('Undo'),
    onAction: () {
      final latest = container.read(libraryProvider).notes;
      for (final e in changed.entries) {
        final n = latest[e.key];
        if (n != null && !n.trashed && n.status == next) {
          library.setStatus(e.key, e.value);
        }
      }
    },
  );
}

/// The same notes, selection and filters as the grid. A move changes only
/// the status. Each lane retains the ordering chosen in the Sort menu.
class _StatusBoard extends ConsumerStatefulWidget {
  const _StatusBoard({
    super.key,
    required this.notes,
    required this.gutter,
    required this.pinned,
    this.onOpen,
  });
  final bool pinned;
  final List<Note> notes;
  final double gutter;
  final VoidCallback? onOpen;
  @override
  ConsumerState<_StatusBoard> createState() => _StatusBoardState();
}

class _StatusBoardState extends ConsumerState<_StatusBoard> {
  final _scroll = ScrollController();
  static const _columnsKey = 'notes_board_collapsed';
  late final _collapsed = {
    for (final s in NoteStatus.values)
      if (ref
              .read(sharedPrefsProvider)
              .getStringList(_columnsKey)
              ?.contains(s.name) ==
          true)
        s,
  };
  NoteStatus? _adding;
  final _draft = TextEditingController();
  final _focus = FocusNode();
  EdgeDraggingAutoScroller? _autoScroll;

  void _dragNearEdge(BuildContext laneContext, Offset pointer) {
    final scrollable = Scrollable.of(laneContext, axis: Axis.horizontal);
    if (_autoScroll?.scrollable != scrollable) {
      _autoScroll?.stopAutoScroll();
      _autoScroll = EdgeDraggingAutoScroller(scrollable, velocityScalar: 26);
    }
    _autoScroll!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: pointer, width: 88, height: 2),
    );
  }

  @override
  void dispose() {
    _autoScroll?.stopAutoScroll();
    _draft.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _create(NoteStatus status, {String? title}) {
    final container = ProviderScope.containerOf(context);
    final starred = ref.read(navFilterProvider).kind == NavKind.starred;
    final note = createNoteInContext(
      container,
      status: status,
      title: title,
      open: title == null,
    );
    final library = container.read(libraryProvider.notifier);
    if (starred) library.toggleStar(note.id);
    if (widget.pinned) library.togglePin(note.id);
    if (title == null) {
      widget.onOpen?.call();
    } else {
      if (ref.read(navFilterProvider).kind == NavKind.recent) {
        ref.read(recentNotesProvider.notifier).touch(note.id);
      }
      _draft.clear();
      _focus.requestFocus();
    }
  }

  Widget _composer(NoteStatus status) {
    void submit() {
      final text = _draft.text.trim();
      if (text.isNotEmpty) _create(status, title: text);
    }

    void cancel() {
      _draft.clear();
      setState(() => _adding = null);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): cancel},
        child: TextField(
          key: ValueKey('board-input-${status.name}'),
          controller: _draft,
          focusNode: _focus,
          autofocus: true,
          onSubmitted: (_) => submit(),
          onEditingComplete: () {},
          style: TextStyle(fontSize: Fs.small, color: context.palette.text),
          decoration: InputDecoration(
            hintText: context.tr('Title'),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  icon: LucideIcons.check,
                  boxSize: 26,
                  size: 15,
                  tooltip: context.tr('Add'),
                  onPressed: submit,
                ),
                AppIconButton(
                  icon: LucideIcons.x,
                  boxSize: 26,
                  size: 15,
                  tooltip: context.tr('Cancel'),
                  onPressed: cancel,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lanes = {for (final s in NoteStatus.values) s: <Note>[]};
    final visible = <String>{};
    for (final note in widget.notes) {
      visible.add(note.id);
      lanes[note.status]!.add(note);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final available =
            box.maxWidth -
            widget.gutter * 2 -
            Sp.md * (lanes.length - 1) -
            48 * _collapsed.length;
        final count = lanes.length - _collapsed.length;
        final width = count == 0
            ? 0.0
            : (available / count).clamp(222.0, 360.0);
        return Scrollbar(
          controller: _scroll,
          thumbVisibility: width * count > available,
          notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            key: const ValueKey('notes-board'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(
              widget.gutter,
              0,
              widget.gutter,
              Sp.lg,
            ),
            child: Row(
              spacing: Sp.md,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final lane in lanes.entries)
                  SizedBox(
                    width: _collapsed.contains(lane.key) ? 48 : width,
                    child: Builder(
                      builder: (laneContext) =>
                          _lane(laneContext, lane.key, lane.value, visible),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _lane(
    BuildContext laneContext,
    NoteStatus status,
    List<Note> notes,
    Set<String> visible,
  ) {
    final p = context.palette;
    final visual = statusVisual(status, p);
    final color = status == NoteStatus.active ? p.accentText : visual.color;
    final collapsed = _collapsed.contains(status);
    final label = context.tr(status.label);
    void toggle() => setState(() {
      if (collapsed) {
        _collapsed.remove(status);
      } else {
        _collapsed.add(status);
      }
      ref.read(sharedPrefsProvider).setStringList(_columnsKey, [
        for (final s in _collapsed) s.name,
      ]);
    });
    return DragTarget<NoteDragData>(
      key: ValueKey('lane-${status.name}'),
      onWillAcceptWithDetails: (d) => d.data.ids.any(
        (id) =>
            visible.contains(id) &&
            ref.read(libraryProvider).notes[id]?.status != status,
      ),
      onMove: (d) => _dragNearEdge(laneContext, d.offset),
      onLeave: (_) => _autoScroll?.stopAutoScroll(),
      onAcceptWithDetails: (d) {
        _autoScroll?.stopAutoScroll();
        _moveToStatus(
          context,
          ref,
          d.data.ids.where(visible.contains).toList(),
          status,
        );
        if (collapsed) toggle();
      },
      builder: (context, accepted, _) {
        final over = accepted.isNotEmpty;
        final count = Text(
          '${notes.length}',
          style: TextStyle(
            color: p.textMuted,
            fontSize: Fs.caption,
            fontWeight: FontWeight.w500,
          ),
        );
        final title = Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: p.text,
            fontSize: Fs.small,
            fontWeight: FontWeight.w600,
          ),
        );
        return AnimatedContainer(
          duration: Motion.fast,
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              (over ? p.accent : color).withValues(alpha: over ? .11 : .043),
              p.bgSecondary,
            ),
            border: Border.all(color: over ? p.accent : p.separator),
            borderRadius: BorderRadius.circular(Rad.xl),
          ),
          child: collapsed
              ? InkWell(
                  onTap: toggle,
                  borderRadius: BorderRadius.circular(Rad.xl),
                  child: Column(
                    spacing: 10,
                    children: [
                      const SizedBox(height: 4),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: p.textMuted,
                      ),
                      Icon(visual.icon, color: color, size: 16),
                      count,
                      Flexible(
                        child: RotatedBox(quarterTurns: 1, child: title),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 6, 6),
                      child: Row(
                        spacing: 6,
                        children: [
                          Icon(visual.icon, size: 16, color: color),
                          Expanded(
                            child: Row(
                              spacing: 6,
                              children: [
                                Flexible(child: title),
                                count,
                              ],
                            ),
                          ),
                          AppIconButton(
                            boxSize: 28,
                            icon: LucideIcons.plus,
                            tooltip: '${context.tr('New note')} · $label',
                            onPressed: () => _create(status),
                          ),
                          AppIconButton(
                            boxSize: 28,
                            icon: LucideIcons.chevronsLeft,
                            tooltip: context.tr('Collapse'),
                            onPressed: toggle,
                          ),
                        ],
                      ),
                    ),
                    if (_adding == status) _composer(status),
                    Expanded(
                      child: ListView.builder(
                        primary: false,
                        key: PageStorageKey('lane-list-${status.name}'),
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        itemCount: notes.length + 1,
                        itemBuilder: (context, i) {
                          if (i == notes.length) {
                            if (_adding == status) {
                              return const SizedBox.shrink();
                            }
                            return TextButton.icon(
                              key: ValueKey('board-add-${status.name}'),
                              onPressed: () {
                                if (ref
                                    .read(searchTextProvider)
                                    .trim()
                                    .isNotEmpty) {
                                  _create(status);
                                } else {
                                  setState(() => _adding = status);
                                }
                              },
                              icon: Icon(
                                LucideIcons.plus,
                                size: 15,
                                color: p.textMuted,
                              ),
                              label: Text(
                                context.tr('New note'),
                                style: TextStyle(color: p.textMuted),
                              ),
                            );
                          }
                          final note = notes[i];
                          final hasTasks =
                              !note.isLocked && noteTasks(note).isNotEmpty;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: SizedBox(
                              height:
                                  166 +
                                  (note.coverImage == null ? 0 : 84) +
                                  (hasTasks ? 22 : 0) +
                                  (MediaQuery.textScalerOf(context).scale(102) -
                                          102)
                                      .clamp(0.0, double.infinity),
                              child: _NoteCard(
                                key: ValueKey(note.id),
                                note: note,
                                board: true,
                                onShowEditor: widget.onOpen,
                                onOpen: () {
                                  openSearchResult(ref, note);
                                  widget.onOpen?.call();
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
