part of 'graph_view.dart';

/// Freeze the visible graph topology, keeping each card linked to its note.
/// Layers grow out from the chosen note or the largest hub in each component.
extension GraphCanvas on NoteGraph {
  CanvasDocument toCanvas({String? focusId}) {
    final links = List.generate(nodes.length, (_) => <int>[]);
    for (final (a, b) in edges) {
      links[a].add(b);
      links[b].add(a);
    }
    final roots = List.generate(nodes.length, (i) => i)
      ..sort((a, b) {
        final degree = links[b].length.compareTo(links[a].length);
        return degree != 0 ? degree : a.compareTo(b);
      });
    final focus = nodes.indexWhere((n) => n.id == focusId);
    final seen = <int>{};
    final positions = List.filled(nodes.length, Offset.zero);
    final loose = <int>[];
    var top = 0.0;
    for (final root in [if (focus >= 0) focus, ...roots]) {
      if (!seen.add(root)) continue;
      if (links[root].isEmpty) {
        loose.add(root);
        continue;
      }
      final columns = <List<int>>[];
      var next = [root];
      var rows = 1;
      while (next.isNotEmpty) {
        columns.add(next);
        rows = math.max(rows, next.length);
        next = [
          for (final i in next)
            for (final j in links[i])
              if (seen.add(j)) j,
        ];
      }
      for (final (column, ids) in columns.indexed) {
        for (final (row, id) in ids.indexed) {
          positions[id] = Offset(
            column * 348.0,
            top + ((rows - ids.length) / 2 + row) * 188,
          );
        }
      }
      top += rows * 188 + 42;
    }
    final width = math.sqrt(loose.length).ceil();
    for (final (k, i) in loose.indexed) {
      positions[i] = Offset((k % width) * 292.0, top + (k ~/ width) * 164);
    }
    final cards = [
      for (final (i, note) in nodes.indexed)
        CanvasNode(
          kind: CanvasKind.noteCard,
          noteId: note.id,
          title: note.displayTitle,
          rect: positions[i] & const Size(244, 126),
          icon: switch (note.kind) {
            NoteKind.code => 'terminal',
            NoteKind.canvas => 'branch',
            NoteKind.markdown => 'note',
          },
          style: CanvasStyle(
            fill: i == focus
                ? CanvasTone.blue
                : note.kind == NoteKind.canvas
                ? CanvasTone.violet
                : CanvasTone.neutral,
          ),
        ),
    ];
    return CanvasDocument(
      nodes: cards,
      edges: [
        for (final (a, b) in edges)
          CanvasEdge(
            from: CanvasAnchor(cards[a].id),
            to: CanvasAnchor(cards[b].id),
            route: CanvasRoute.curved,
            end: CanvasMarker.none,
          ),
      ],
    );
  }
}

class _CreateGraphCanvas extends StatefulWidget {
  const _CreateGraphCanvas(this.document, this.name);
  final CanvasDocument document;
  final String name;
  @override
  State<_CreateGraphCanvas> createState() => _CreateGraphCanvasState();
}

class _CreateGraphCanvasState extends State<_CreateGraphCanvas> {
  late final _title = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _create() {
    final name = _title.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppDialog(
      icon: LucideIcons.shapes,
      title: context.tr('New canvas'),
      subtitle: context.tr('{n} items', {'n': widget.document.nodes.length}),
      width: 560,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: Sp.md,
        children: [
          TextField(
            contextMenuBuilder: fieldMenu,
            controller: _title,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _create(),
            decoration: InputDecoration(hintText: context.tr('Canvas name')),
          ),
          Container(
            height: 248,
            decoration: BoxDecoration(
              border: Border.all(color: p.border),
              borderRadius: BorderRadius.circular(Rad.lg),
            ),
            clipBehavior: Clip.antiAlias,
            child: CanvasThumbnail(widget.document),
          ),
        ],
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: _title.text.trim().isEmpty ? null : _create,
          child: Text(context.tr('Create')),
        ),
      ],
    );
  }
}
