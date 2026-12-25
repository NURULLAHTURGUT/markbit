import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/library_notifier.dart';
import '../../application/persistence_coordinator.dart';
import '../canvas/canvas_model.dart';
import '../canvas/canvas_painters.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_search_field.dart';
import '../../domain/search_query.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/text_menu.dart';

part 'graph_canvas.dart';

/// Notes linked from [note]: `[[Title]]`, `[[id:…]]` and markbit:// links.
Set<String> linkedNoteIds(
  Note note,
  Library lib, {
  bool includeCanvases = false,
}) {
  if (note.isLocked) return const {};
  if (includeCanvases && note.kind == NoteKind.canvas) {
    return {
      for (final id in note.canvas?.linkedNoteIds ?? const <String>{})
        if (id != note.id && lib.notes[id]?.trashed == false) id,
    };
  }
  if (note.kind != NoteKind.markdown) return const {};
  final out = <String>{};
  for (final target in extractWikiLinks(note.body)) {
    final id = target.startsWith('id:')
        ? target.substring(3)
        : lib.findNoteIdByTitle(target);
    if (id != null &&
        id != note.id &&
        lib.notes[id]?.trashed == false &&
        lib.notes[id]?.kind != NoteKind.canvas) {
      out.add(id);
    }
  }
  for (final m in _uriLink.allMatches(note.body)) {
    final id = m[1]!;
    if (id != note.id &&
        lib.notes[id]?.trashed == false &&
        lib.notes[id]?.kind != NoteKind.canvas) {
      out.add(id);
    }
  }
  return out;
}

final _uriLink = RegExp(r'markbit://note/([A-Za-z0-9_-]+)');

/// Undirected links between notes, used by the graph view.
class NoteGraph {
  NoteGraph(this.nodes, this.edges, {this.unlinked = 0});
  final List<Note> nodes;
  final List<(int, int)> edges;

  /// Notes in the library without any link, in the graph or left out of it.
  final int unlinked;

  factory NoteGraph.build(
    Library lib, {
    bool includeUnlinked = false,
    bool includeCanvases = false,
    String? focusId,
    int depth = 1,
  }) {
    final notes = lib.notes.values
        .where(
          (n) => !n.trashed && (includeCanvases || n.kind != NoteKind.canvas),
        )
        .toList();
    final pairs = <(String, String)>{};
    final degree = <String, int>{};
    for (final n in notes) {
      for (final target in linkedNoteIds(
        n,
        lib,
        includeCanvases: includeCanvases,
      )) {
        final a = n.id.compareTo(target) < 0 ? n.id : target;
        final b = a == n.id ? target : n.id;
        if (pairs.add((a, b))) {
          degree[a] = (degree[a] ?? 0) + 1;
          degree[b] = (degree[b] ?? 0) + 1;
        }
      }
    }
    Set<String>? keep;
    if (focusId != null && lib.notes.containsKey(focusId)) {
      // The focused note and everything within [depth] links of it.
      keep = {focusId};
      var frontier = {focusId};
      for (var i = 0; i < depth; i++) {
        final next = <String>{};
        for (final (a, b) in pairs) {
          if (frontier.contains(a) && keep.add(b)) next.add(b);
          if (frontier.contains(b) && keep.add(a)) next.add(a);
        }
        frontier = next;
      }
    }
    final nodes = [
      for (final n in notes)
        if (keep?.contains(n.id) ??
            (includeUnlinked || (degree[n.id] ?? 0) > 0))
          n,
    ]..sort((a, b) => a.id.compareTo(b.id));
    final index = {for (var i = 0; i < nodes.length; i++) nodes[i].id: i};
    final edges = [
      for (final (a, b) in pairs)
        if (index.containsKey(a) && index.containsKey(b))
          (index[a]!, index[b]!),
    ];
    return NoteGraph(
      nodes,
      edges,
      unlinked: notes.where((n) => !degree.containsKey(n.id)).length,
    );
  }
}

Future<void> showGraphView(BuildContext context, {String? focusId}) =>
    showAppDialog<void>(
      context: context,
      builder: (_) => GraphView(focusId: focusId),
    );

/// The link graph, as a page or (around one note) in a dialog.
class GraphView extends ConsumerStatefulWidget {
  const GraphView({super.key, this.focusId});
  final String? focusId;

  @override
  ConsumerState<GraphView> createState() => _GraphViewState();
}

class _GraphViewState extends ConsumerState<GraphView> {
  bool _unlinked = false;
  late bool _local = widget.focusId != null;
  bool _canvases = true;
  final _search = TextEditingController();
  int _match = 0;
  (Library, bool, String?, bool)? _graphKey;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  late NoteGraph _graph;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lib = ref.watch(libraryProvider);
    final current = widget.focusId ?? ref.watch(openNoteIdProvider);
    final currentCanvas = lib.notes[current]?.kind == NoteKind.canvas;
    final local = _local && (!currentCanvas || _canvases);
    final key = (lib, _unlinked, local ? current : null, _canvases);
    if (key != _graphKey) {
      _graphKey = key;
      _graph = NoteGraph.build(
        lib,
        includeUnlinked: _unlinked,
        includeCanvases: _canvases,
        focusId: key.$3,
        depth: 2,
      );
    }
    final graph = _graph;
    final query = foldSearch(_search.text.trim());
    final hits = [
      if (query.isNotEmpty)
        for (final (index, note) in graph.nodes.indexed)
          if (foldSearch(note.displayTitle).contains(query)) index,
    ];
    final index = hits.isEmpty ? null : hits[_match % hits.length];
    void open(String id) {
      final open = ref.read(openNoteProvider.notifier);
      closeToolView(context);
      open.open(id);
    }

    Future<void> createCanvas() async {
      final focus = local ? current : null;
      final anchor = lib.notes[focus];
      final doc = graph.toCanvas(focusId: focus);
      final name = await showAppDialog<String>(
        context: context,
        builder: (_) => _CreateGraphCanvas(
          doc,
          anchor == null
              ? context.tr('Link graph')
              : '${anchor.displayTitle} · ${context.tr('Link graph')}',
        ),
      );
      if (name == null || !context.mounted) return;
      ref.read(persistenceProvider).flushEditors();
      final canvas = ref
          .read(libraryProvider.notifier)
          .createNote(
            kind: NoteKind.canvas,
            title: name,
            body: doc.encode(),
            notebookId: anchor?.notebookId,
          );
      open(canvas.id);
    }

    Widget chip(
      String label,
      IconData icon,
      bool active,
      ValueChanged<bool> toggle, {
      int count = 0,
    }) => FilterChip(
      mouseCursor: WidgetStateMouseCursor.clickable,
      avatar: Icon(icon, size: 14, color: active ? p.accentText : p.textMuted),
      avatarBoxConstraints: const BoxConstraints.tightFor(
        width: Density.icon + Sp.xs,
        height: Density.icon,
      ),
      labelPadding: const EdgeInsets.symmetric(horizontal: Sp.xs),
      showCheckmark: false,
      label: Text(
        count == 0 ? context.tr(label) : '${context.tr(label)} ($count)',
      ),
      selected: active,
      onSelected: (value) => setState(() {
        _match = 0;
        toggle(value);
      }),
    );
    final size = MediaQuery.sizeOf(context);
    return AppDialog(
      icon: LucideIcons.waypoints,
      title: context.tr('Link graph'),
      subtitle: context.tr('{n} notes, {e} links. Click a note to open it.', {
        'n': graph.nodes.length,
        'e': graph.edges.length,
      }),
      headerActions: [
        if (graph.nodes.isNotEmpty)
          if (size.width >= 760)
            OutlinedButton.icon(
              key: const ValueKey('graph-to-canvas'),
              onPressed: createCanvas,
              icon: const Icon(LucideIcons.shapes, size: 16),
              label: Text(context.tr('New canvas')),
            )
          else
            AppIconButton(
              key: const ValueKey('graph-to-canvas'),
              icon: LucideIcons.shapes,
              tooltip: context.tr('New canvas'),
              onPressed: createCanvas,
            ),
      ],
      width: math.min(1120, size.width - 48),
      height: math.min(760, size.height - 48),
      scrollable: false,
      bodyPadding: EdgeInsets.zero,
      content: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.sm, Sp.lg, Sp.sm),
            child: LayoutBuilder(
              builder: (context, box) {
                final narrow = box.maxWidth < 720;
                final search = AppSearchField(
                  controller: _search,
                  hint: context.tr('Search notes'),
                  onChanged: (_) => setState(() => _match = 0),
                  onSubmitted: (_) {
                    if (index != null) open(graph.nodes[index].id);
                  },
                  trailing: query.isEmpty
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              hits.isEmpty
                                  ? '0'
                                  : '${_match % hits.length + 1} / ${hits.length}',
                              style: TextStyle(
                                fontSize: Fs.caption,
                                color: p.textMuted,
                              ),
                            ),
                            if (hits.length > 1)
                              AppIconButton(
                                icon: LucideIcons.chevronDown,
                                tooltip: context.tr('Next match'),
                                onPressed: () => setState(() => _match++),
                              ),
                            AppIconButton(
                              icon: LucideIcons.x,
                              tooltip: context.tr('Clear search'),
                              onPressed: () => setState(() {
                                _search.clear();
                                _match = 0;
                              }),
                            ),
                          ],
                        ),
                );
                final filters = SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: Sp.sm,
                    children: [
                      if (current != null && (!currentCanvas || _canvases))
                        chip(
                          'Around this note',
                          LucideIcons.focus,
                          local,
                          (v) => _local = v,
                        ),
                      // Around one note there are only linked notes.
                      if (!local && (graph.unlinked > 0 || _unlinked))
                        chip(
                          'Unlinked notes',
                          LucideIcons.circleDashed,
                          _unlinked,
                          (v) => _unlinked = v,
                          count: graph.unlinked,
                        ),
                      if (lib.notes.values.any(
                        (n) => n.kind == NoteKind.canvas && !n.trashed,
                      ))
                        chip(
                          'Canvas',
                          LucideIcons.shapes,
                          _canvases,
                          (v) => _canvases = v,
                        ),
                    ],
                  ),
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: Sp.xs,
                    children: [search, filters],
                  );
                }
                return Row(
                  spacing: Sp.md,
                  children: [
                    SizedBox(width: box.maxWidth * .34, child: search),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: filters,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Divider(height: 1, color: p.separator),
          Expanded(
            child: graph.nodes.isEmpty
                ? DialogEmptyState(
                    icon: LucideIcons.waypoints,
                    message: context.tr(
                      'No links yet. Link notes with [[Note title]] to see them here.',
                    ),
                    actionLabel: graph.unlinked == 0
                        ? null
                        : context.tr('Show unlinked notes'),
                    onAction: () => setState(() => _unlinked = true),
                  )
                : ColoredBox(
                    color: p.editorBg,
                    child: _GraphCanvas(
                      key: ObjectKey(graph),
                      graph: graph,
                      match: index,
                      currentId: current,
                      library: lib,
                      onOpen: open,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _GraphCanvas extends StatefulWidget {
  const _GraphCanvas({
    super.key,
    required this.graph,
    required this.match,
    required this.currentId,
    required this.library,
    required this.onOpen,
  });

  final NoteGraph graph;
  final String? currentId;
  final Library library;
  final ValueChanged<String> onOpen;
  final int? match;

  @override
  State<_GraphCanvas> createState() => _GraphCanvasState();
}

class _GraphCanvasState extends State<_GraphCanvas>
    with SingleTickerProviderStateMixin {
  static const double _world = 2400;
  late final List<Offset> _pos;
  late final List<Offset> _vel;
  late final List<int> _degree;
  late final Ticker _ticker;
  final _view = TransformationController();
  double _heat = 1;
  int? _hover;
  final _labels = <int, Rect>{};
  bool _centered = false;
  Size _viewport = Size.zero;
  bool _moved = false;

  @override
  void initState() {
    super.initState();
    final n = widget.graph.nodes.length;
    final random = math.Random(7);
    const c = Offset(_world / 2, _world / 2);
    final spread = 60.0 * math.sqrt(n + 1);
    _pos = [
      for (var i = 0; i < n; i++)
        c +
            Offset.fromDirection(
              random.nextDouble() * math.pi * 2,
              random.nextDouble() * spread,
            ),
    ];
    _vel = List.filled(n, Offset.zero);
    _degree = List.filled(n, 0);
    for (final (a, b) in widget.graph.edges) {
      _degree[a]++;
      _degree[b]++;
    }
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _view.dispose();
    super.dispose();
  }

  /// A few steps of a force layout per frame until it settles.
  void _tick(Duration _) {
    for (var s = 0; s < 3; s++) {
      _step();
    }
    _heat *= .947;
    if (_heat < .02) {
      _ticker.stop();
      if (!_moved && !_viewport.isEmpty) _fit();
    }
    if (mounted) setState(() {});
  }

  void _step() {
    final n = _pos.length;
    final force = List<Offset>.filled(n, Offset.zero);
    const repulsion = 9000.0;
    const spring = .02;
    const length = 110.0;
    const reach = 600.0;
    void repel(int i, int j) {
      var d = _pos[i] - _pos[j];
      var dist2 = d.distanceSquared;
      if (dist2 < 1) {
        d = Offset(i.toDouble() - j, 1);
        dist2 = d.distanceSquared;
      }
      if (dist2 > reach * reach) return;
      final f = d / math.sqrt(dist2) * (repulsion / dist2);
      force[i] += f;
      force[j] -= f;
    }

    if (n <= 200) {
      for (var i = 0; i < n; i++) {
        for (var j = i + 1; j < n; j++) {
          repel(i, j);
        }
      }
    } else {
      // Large graphs: only nodes in neighbouring cells of a [reach]-sized
      // grid can push each other, so skip comparing every pair.
      (int, int) cellOf(Offset p) =>
          ((p.dx / reach).floor(), (p.dy / reach).floor());
      final grid = <(int, int), List<int>>{};
      for (var i = 0; i < n; i++) {
        (grid[cellOf(_pos[i])] ??= []).add(i);
      }
      for (var i = 0; i < n; i++) {
        final (cx, cy) = cellOf(_pos[i]);
        for (var dx = -1; dx <= 1; dx++) {
          for (var dy = -1; dy <= 1; dy++) {
            for (final j in grid[(cx + dx, cy + dy)] ?? const <int>[]) {
              if (j > i) repel(i, j);
            }
          }
        }
      }
    }
    for (final (a, b) in widget.graph.edges) {
      final d = _pos[b] - _pos[a];
      final dist = math.max(d.distance, .01);
      final f = d / dist * ((dist - length) * spring);
      force[a] += f;
      force[b] -= f;
    }
    const center = Offset(_world / 2, _world / 2);
    for (var i = 0; i < n; i++) {
      force[i] += (center - _pos[i]) * .004;
      _vel[i] = (_vel[i] + force[i]) * .6;
      final step = _vel[i];
      final limit = 30 * _heat + 1;
      _pos[i] += step.distance > limit ? step / step.distance * limit : step;
    }
  }

  double _radius(int i) => 6 + math.min(14, _degree[i] * 2.0);

  int? _hit(Offset local) {
    for (var i = _pos.length - 1; i >= 0; i--) {
      if ((_pos[i] - local).distance <= _radius(i) + 4) return i;
    }
    for (final label in _labels.entries) {
      if (label.value.contains(local)) return label.key;
    }
    return null;
  }

  @override
  void didUpdateWidget(_GraphCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.match != widget.match) {
      _moved = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
    }
  }

  void _fit() {
    if (_pos.isEmpty || _viewport.isEmpty) return;
    Rect bounds = Rect.fromPoints(_pos.first, _pos.first);
    for (final point in _pos) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    final selected = widget.match;
    final zoom = selected == null
        ? math
              .min(
                _viewport.width / (bounds.width + 186),
                _viewport.height / (bounds.height + 140),
              )
              .clamp(.2, 1.35)
        : 1.35;
    final center = selected == null ? bounds.center : _pos[selected];
    _view.value = Matrix4.translationValues(
      _viewport.width / 2 - center.dx * zoom,
      _viewport.height / 2 - center.dy * zoom,
      0,
    )..scaleByDouble(zoom, zoom, 1, 1);
  }

  void _zoom(double factor) {
    _moved = true;
    final center = _viewport.center(Offset.zero);
    final world = _view.toScene(center);
    final zoom = (_view.value.getMaxScaleOnAxis() * factor).clamp(.2, 3.0);
    _view.value = Matrix4.translationValues(
      center.dx - world.dx * zoom,
      center.dy - world.dy * zoom,
      0,
    )..scaleByDouble(zoom, zoom, 1, 1);
  }

  void _center(Size viewport) {
    _viewport = viewport;
    if (_centered || _pos.isEmpty) return;
    _centered = true;
    final current = widget.graph.nodes.indexWhere(
      (n) => n.id == widget.currentId,
    );
    final focus = current >= 0
        ? _pos[current]
        : const Offset(_world / 2, _world / 2);
    _view.value = Matrix4.translationValues(
      viewport.width / 2 - focus.dx,
      viewport.height / 2 - focus.dy,
      0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        _center(constraints.biggest);
        return Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              onInteractionStart: (_) => _moved = true,
              transformationController: _view,
              constrained: false,
              minScale: .2,
              maxScale: 3,
              boundaryMargin: const EdgeInsets.all(_world),
              child: MouseRegion(
                cursor: _hover == null
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.click,
                onHover: (e) {
                  final hit = _hit(e.localPosition);
                  if (hit != _hover) setState(() => _hover = hit);
                },
                onExit: (_) => setState(() => _hover = null),
                child: GestureDetector(
                  onTapUp: (d) {
                    final hit = _hit(d.localPosition);
                    if (hit != null) widget.onOpen(widget.graph.nodes[hit].id);
                  },
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(_world, _world),
                      painter: _GraphPainter(
                        graph: widget.graph,
                        positions: _pos,
                        radius: _radius,
                        hover: _hover ?? widget.match,
                        currentId: widget.currentId,
                        inboxId: widget.library.inbox.id,
                        palette: p,
                        fontFamily: Theme.of(
                          context,
                        ).textTheme.bodyMedium?.fontFamily,
                        labels: _labels,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (constraints.maxWidth >= 560 && constraints.maxHeight >= 320)
              Positioned(
                left: Sp.md,
                bottom: Sp.md,
                child: _GraphLegend(
                  graph: widget.graph,
                  library: widget.library,
                  currentId: widget.currentId,
                ),
              ),
            Positioned(
              bottom: Sp.md,
              right: Sp.md,
              child: Container(
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border.all(color: p.border),
                  borderRadius: BorderRadius.circular(Rad.lg),
                  boxShadow: p.shadowXs,
                ),
                padding: const EdgeInsets.all(Sp.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIconButton(
                      icon: LucideIcons.minus,
                      tooltip: context.tr('Zoom out'),
                      onPressed: () => _zoom(1 / 1.2),
                    ),
                    AppIconButton(
                      icon: LucideIcons.plus,
                      tooltip: context.tr('Zoom in'),
                      onPressed: () => _zoom(1.2),
                    ),
                    AppIconButton(
                      icon: LucideIcons.scan,
                      tooltip: context.tr('Zoom to fit'),
                      onPressed: _fit,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Says what the colours and shapes in the graph stand for.
class _GraphLegend extends StatelessWidget {
  const _GraphLegend({
    required this.graph,
    required this.library,
    required this.currentId,
  });

  final NoteGraph graph;
  final Library library;
  final String? currentId;

  static const _most = 6;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final counts = <String, int>{};
    var canvases = 0;
    var current = false;
    for (final note in graph.nodes) {
      if (note.id == currentId) current = true;
      if (note.kind == NoteKind.canvas) {
        canvases++;
      } else {
        final id = library.notebook(note.notebookId)?.id ?? library.inbox.id;
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    final notebooks = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final rest = notebooks.length - _most;

    Widget row(Color? color, String label, {int? count, bool square = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 10,
                child: color == null
                    ? null
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(square ? 2 : 5),
                        ),
                      ),
              ),
              const SizedBox(width: Sp.sm),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.text, fontSize: Fs.caption),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: Sp.sm),
                Text(
                  '$count',
                  style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                ),
              ],
            ],
          ),
        );

    return IgnorePointer(
      child: Container(
        key: const ValueKey('graph-legend'),
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: Sp.md, vertical: Sp.sm),
        decoration: BoxDecoration(
          color: p.surface.withValues(alpha: .94),
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(Rad.lg),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final id in notebooks.take(_most))
              row(
                AppPalette.notebookColor(id),
                id == library.inbox.id
                    ? context.tr('General')
                    : library.notebook(id)!.name,
                count: counts[id],
              ),
            if (rest > 0) row(null, context.tr('+{n} more', {'n': rest})),
            if (canvases > 0)
              row(
                p.synType,
                context.tr('Canvas'),
                count: canvases,
                square: true,
              ),
            if (current) row(p.accent, context.tr('Current note')),
          ],
        ),
      ),
    );
  }
}

class _GraphPainter extends CustomPainter {
  _GraphPainter({
    required this.graph,
    required this.positions,
    required this.radius,
    required this.hover,
    required this.currentId,
    required this.inboxId,
    required this.palette,
    required this.labels,
    required this.fontFamily,
  });
  final String? fontFamily;
  final Map<int, Rect> labels;

  final NoteGraph graph;
  final List<Offset> positions;
  final double Function(int) radius;
  final int? hover;
  final String? currentId;
  final String inboxId;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final neighbours = <int>{};
    if (hover != null) {
      for (final (a, b) in graph.edges) {
        if (a == hover) neighbours.add(b);
        if (b == hover) neighbours.add(a);
      }
    }
    final dim = hover != null;
    final edge = Paint()..strokeWidth = 1.2;
    for (final (a, b) in graph.edges) {
      final lit = a == hover || b == hover;
      edge.color = lit
          ? p.accent.withValues(alpha: .9)
          : p.textFaint.withValues(alpha: dim ? .12 : .35);
      canvas.drawLine(positions[a], positions[b], edge);
    }
    final many = graph.nodes.length > 60;
    for (var i = 0; i < graph.nodes.length; i++) {
      final note = graph.nodes[i];
      final current = note.id == currentId;
      final lit = i == hover || neighbours.contains(i) || !dim;
      final base = note.kind == NoteKind.canvas
          ? p.synType
          : current
          ? p.accent
          : AppPalette.notebookColor(note.notebookId ?? inboxId);
      final r = radius(i);
      final fill = Paint()..color = base.withValues(alpha: lit ? 1 : .25);
      if (note.kind == NoteKind.canvas) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCircle(center: positions[i], radius: r),
            const Radius.circular(3),
          ),
          fill,
        );
      } else {
        canvas.drawCircle(positions[i], r, fill);
      }
      if (current || i == hover) {
        canvas.drawCircle(
          positions[i],
          r + 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = p.text.withValues(alpha: .8),
        );
      }
    }
    // Reserve space for the selected note before placing nearby labels.
    // Keep very dense graphs readable and bound the number of text layouts.
    labels.clear();
    final currentIndex = graph.nodes.indexWhere((n) => n.id == currentId);
    final order = <int>{
      ?hover,
      if (currentIndex >= 0) currentIndex,
      ...neighbours,
      for (var i = 0; i < positions.length; i++)
        if (!many || radius(i) >= 14) i,
    };
    for (final i in order.take(100)) {
      final note = graph.nodes[i];
      final current = i == currentIndex;
      final lit = i == hover || neighbours.contains(i) || !dim;
      final r = radius(i);
      final tp = TextPainter(
        text: TextSpan(
          text: note.displayTitle,
          style: TextStyle(
            fontFamily: fontFamily,
            color: p.text.withValues(alpha: lit ? .95 : .3),
            fontSize: i == hover ? Fs.small + 1 : Fs.small,
            fontWeight: i == hover || current
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 180);
      final offsets = [
        Offset(-tp.width / 2, r + 6),
        Offset(-tp.width / 2, -r - 6 - tp.height),
        Offset(r + 7, -tp.height / 2),
        Offset(-tp.width - r - 7, -tp.height / 2),
      ];
      for (final offset in offsets) {
        final origin = positions[i] + offset;
        final box = (origin & tp.size).inflate(3);
        if (labels.values.any((l) => l.overlaps(box))) continue;
        if (positions.length <= 240 &&
            positions.indexed.any(
              (pair) =>
                  pair.$1 != i &&
                  box.overlaps(
                    Rect.fromCircle(
                      center: pair.$2,
                      radius: radius(pair.$1) + 2,
                    ),
                  ),
            )) {
          continue;
        }
        labels[i] = box;
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(5)),
          Paint()..color = p.editorBg.withValues(alpha: .93),
        );
        tp.paint(canvas, origin);
        break;
      }
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(_GraphPainter old) => true;
}
