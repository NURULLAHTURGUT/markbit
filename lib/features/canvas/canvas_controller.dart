import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../core/util/ids.dart';
import 'canvas_model.dart';
import 'canvas_text.dart';

enum CanvasAlign {
  left,
  center,
  right,
  top,
  middle,
  bottom,
  horizontal,
  vertical,
}

class CanvasController extends ChangeNotifier {
  CanvasController(this.document);

  CanvasDocument document;
  CanvasViewport? _editingView;
  bool _fitted = false;
  bool get fittedToContent => _fitted;

  /// Presenting or reviewing sections must not change the saved camera.
  CanvasDocument get documentForStorage => _fitted
      ? document.copyWith(viewport: const CanvasViewport())
      : document.copyWith(viewport: _editingView ?? document.viewport);

  void enterFocus() => _editingView ??= document.viewport;

  void exitFocus({bool notify = true}) {
    if (_editingView == null) return;
    document = document.copyWith(viewport: _editingView);
    _editingView = null;
    if (notify) {
      _viewportChanges.value++;
      notifyListeners();
    }
  }

  final _sceneChanges = ValueNotifier(0);
  final _viewportChanges = ValueNotifier(0);

  /// Scene, selection and undo state changes.
  Listenable get sceneChanges => _sceneChanges;

  /// Camera changes that leave the scene and selection intact.
  Listenable get viewportChanges => _viewportChanges;

  final selection = <String>{};
  String? edgeId;
  final _undo = <CanvasDocument>[];
  final _redo = <CanvasDocument>[];
  CanvasDocument? _gesture;
  bool _gestureChanged = false;
  VoidCallback? onEdit;
  VoidCallback? flushInline;

  /// Set by the editor: brings the selection into view.
  VoidCallback? reveal;
  bool _revealPending = false;

  /// A note may be sent to a canvas before its editor has mounted.
  void revealSelection() {
    if (reveal == null) {
      _revealPending = true;
    } else {
      reveal!();
    }
  }

  bool takePendingReveal() {
    final pending = _revealPending;
    _revealPending = false;
    return pending;
  }

  @override
  void dispose() {
    _gesture = null;
    onEdit = null;
    flushInline = null;
    reveal = null;
    _sceneChanges.dispose();
    _viewportChanges.dispose();
    super.dispose();
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  CanvasNode? get selectedNode =>
      selection.length == 1 ? document.byId[selection.single] : null;
  CanvasEdge? get selectedEdge =>
      document.edges.where((e) => e.id == edgeId).firstOrNull;

  void select({Set<String> ids = const {}, String? edge, bool extend = false}) {
    if (!extend) selection.clear();
    for (final id in ids) {
      if (extend && selection.contains(id)) {
        selection.remove(id);
      } else {
        selection.add(id);
      }
    }
    edgeId = edge;
    _notifyScene();
  }

  Set<String> groupOf(CanvasNode node) => node.group == null
      ? {node.id}
      : document.nodes
            .where((n) => n.group == node.group)
            .map((n) => n.id)
            .toSet();

  Set<String> descendants(Set<String> ids, {bool includeLocked = false}) {
    final result = {...ids};
    var previous = -1;
    while (previous != result.length) {
      previous = result.length;
      for (final n in document.nodes) {
        if ((includeLocked || !n.locked) && result.contains(n.parent)) {
          result.add(n.id);
        }
      }
    }
    return result;
  }

  /// The font the canvas is drawn with, to measure text boxes.
  String? _textFont;
  bool _measured = false;

  /// Set by the editor before it draws. Boxes that are too small for their
  /// text (boards from before they grew) get their height now.
  void useFont(String? fontFamily) {
    if (_measured && fontFamily == _textFont) return;
    _measured = true;
    _textFont = fontFamily;
    document = _fitTexts(document, all: true);
  }

  /// Text boxes that changed grow with their text. One that fitted its text
  /// exactly also shrinks with it; one the user made taller stays as it is.
  CanvasDocument _fitTexts(CanvasDocument next, {bool all = false}) {
    final before = document.byId;
    final fitted = <String, CanvasNode>{};
    for (final n in next.nodes) {
      final old = all ? null : before[n.id];
      if (n.kind != CanvasKind.text || identical(n, old)) continue;
      final sameText =
          old != null &&
          old.title == n.title &&
          old.bold == n.bold &&
          old.textSize == n.textSize;
      final sameSize = old?.rect.size == n.rect.size;
      if (sameText && sameSize) continue;
      final needed = n.textBoxHeight(_textFont);
      final hugs =
          old != null &&
          sameSize &&
          (old.rect.height - old.textBoxHeight(_textFont)).abs() < .5;
      final height = hugs ? needed : math.max(n.rect.height, needed);
      if (height == n.rect.height) continue;
      fitted[n.id] = n.copyWith(
        rect: Rect.fromLTWH(n.rect.left, n.rect.top, n.rect.width, height),
      );
    }
    return fitted.isEmpty
        ? next
        : next.copyWith(nodes: next.nodes.map((n) => fitted[n.id] ?? n));
  }

  /// The height a text box needs at [width], for resizing it by hand.
  double textBoxHeight(CanvasNode n, double width) => n
      .copyWith(rect: Rect.fromLTWH(0, 0, width, n.rect.height))
      .textBoxHeight(_textFont);

  void _replace(CanvasDocument next) {
    document = next;
    selection.retainAll(document.byId.keys);
    if (selectedEdge == null) edgeId = null;
    _notifyScene();
  }

  void _notifyScene() {
    _sceneChanges.value++;
    notifyListeners();
  }

  void _remember(CanvasDocument before) {
    _undo.add(before);
    if (_undo.length > 256) _undo.removeAt(0);
    _redo.clear();
  }

  void commit(CanvasDocument next) {
    if (identical(document, next)) return;
    next = _fitTexts(next);
    if (_gesture != null) {
      _gestureChanged = true;
      _replace(next);
      return;
    }
    _remember(document);
    _replace(next);
    onEdit?.call();
  }

  void beginGesture() {
    _gesture ??= document;
  }

  void endGesture({bool cancel = false}) {
    final before = _gesture;
    _gesture = null;
    if (before == null || !_gestureChanged) return;
    _gestureChanged = false;
    if (cancel) {
      _replace(before.copyWith(viewport: document.viewport));
      return;
    }
    _remember(before);
    _notifyScene();
    onEdit?.call();
  }

  void replaceFromStorage(CanvasDocument next) {
    _fitted = false;
    if (_editingView != null) _editingView = next.viewport;
    _gesture = null;
    _gestureChanged = false;
    _undo.clear();
    _redo.clear();
    _replace(_fitTexts(next, all: true));
  }

  void view(CanvasViewport viewport, {bool fitted = false}) {
    // Auto-fit depends on the host window. Persist only the intent to fit
    // and keep an explicit pan or zoom exactly where the user left it.
    final changed =
        !fitted ||
        (!_fitted &&
            (document.viewport.offset != Offset.zero ||
                document.viewport.zoom != 1));
    if (_editingView == null) _fitted = fitted;
    document = document.copyWith(viewport: viewport);
    _viewportChanges.value++;
    notifyListeners();
    if (_editingView == null && changed) onEdit?.call();
  }

  void undo() {
    if (!canUndo) return;
    _redo.add(document);
    _replace(_undo.removeLast().copyWith(viewport: document.viewport));
    onEdit?.call();
  }

  void redo() {
    if (!canRedo) return;
    _undo.add(document);
    _replace(_redo.removeLast().copyWith(viewport: document.viewport));
    onEdit?.call();
  }

  void updateNode(CanvasNode node) {
    if (document.byId[node.id]?.locked != false) return;
    commit(
      document.copyWith(
        nodes: document.nodes.map((n) => n.id == node.id ? node : n),
        edges: document.edges.where(
          (e) =>
              (e.from.node != node.id ||
                  e.from.column == null ||
                  node.columns.any((c) => c.id == e.from.column)) &&
              (e.to.node != node.id ||
                  e.to.column == null ||
                  node.columns.any((c) => c.id == e.to.column)),
        ),
      ),
    );
  }

  String? parentAt(Offset point, {Set<String> except = const {}}) => document
      .nodes
      .reversed
      .where(
        (n) =>
            n.kind == CanvasKind.section &&
            !n.locked &&
            !except.contains(n.id) &&
            n.rect.contains(point),
      )
      .firstOrNull
      ?.id;

  void insert(CanvasNode node, {CanvasEdge? edge}) {
    node = node.copyWith(parent: parentAt(node.rect.center));
    commit(
      document.copyWith(
        nodes: [...document.nodes, node],
        edges: [...document.edges, ?edge],
      ),
    );
    select(ids: {node.id});
  }

  void connect(
    CanvasAnchor from,
    CanvasAnchor to, {
    CanvasEdge Function(CanvasAnchor from, CanvasAnchor to)? template,
  }) {
    if (from.node == to.node &&
        (from.column == null || from.column == to.column)) {
      return;
    }
    final relational = from.column != null && to.column != null;
    final edge = !relational && template != null
        ? template(from, to)
        : CanvasEdge(
            from: from,
            to: to,
            start: relational ? CanvasMarker.one : CanvasMarker.none,
            end: relational ? CanvasMarker.many : CanvasMarker.arrow,
          );
    final nodes = relational
        ? document.nodes.map((n) {
            if (n.id != to.node) return n;
            return n.copyWith(
              columns: n.columns
                  .map((c) => c.id == to.column ? c.copyWith(foreign: true) : c)
                  .toList(),
            );
          })
        : document.nodes;
    commit(document.copyWith(nodes: nodes, edges: [...document.edges, edge]));
    select(edge: edge.id);
  }

  void updateEdge(CanvasEdge edge) => commit(
    document.copyWith(
      edges: document.edges.map((e) => e.id == edge.id ? edge : e),
    ),
  );

  void delete() {
    final ids = selection
        .where((id) => document.byId[id]?.locked == false)
        .toSet();
    if (ids.isEmpty && edgeId == null) return;
    commit(
      document.copyWith(
        nodes: document.nodes
            .where((n) => !ids.contains(n.id))
            .map((n) => ids.contains(n.parent) ? n.copyWith(parent: null) : n),
        edges: document.edges.where(
          (e) =>
              e.id != edgeId &&
              !ids.contains(e.from.node) &&
              !ids.contains(e.to.node),
        ),
      ),
    );
  }

  CanvasDocument get selectedDocument {
    final edge = selectedEdge;
    if (edge != null && selection.isEmpty) {
      return document
          .subset({edge.from.node, edge.to.node})
          .copyWith(edges: [edge]);
    }
    return document.subset(descendants(selection, includeLocked: true));
  }

  void paste(CanvasDocument source, Offset topLeft) {
    final ids = {for (final n in source.nodes) n.id: newId()};
    if (ids.isEmpty) return;
    final groups = {
      for (final n in source.nodes)
        if (n.group != null) n.group: newId(),
    };
    final offset = topLeft - source.bounds.topLeft;
    final nodes = source.nodes.map(
      (n) => n.copyWith(
        id: ids[n.id],
        parent: ids[n.parent],
        group: groups[n.group],
        locked: false,
        rect: n.rect.shift(offset),
      ),
    );
    CanvasAnchor anchor(CanvasAnchor a) =>
        CanvasAnchor(ids[a.node]!, side: a.side, column: a.column);
    commit(
      document.copyWith(
        nodes: [...document.nodes, ...nodes],
        edges: [
          ...document.edges,
          for (final e in source.edges)
            if (ids.containsKey(e.from.node) && ids.containsKey(e.to.node))
              e.copyWith(id: newId(), from: anchor(e.from), to: anchor(e.to)),
        ],
      ),
    );
    select(
      ids: source.nodes
          .where((n) => !ids.containsKey(n.parent))
          .map((n) => ids[n.id]!)
          .toSet(),
    );
  }

  /// Adds [source] to the right of what is already on the board (or in view
  /// on an empty board), selects it and brings it into view.
  void place(CanvasDocument source) {
    if (source.nodes.isEmpty) return;
    final topLeft = document.nodes.isEmpty
        ? document.viewport.toWorld(const Offset(80, 96))
        : Offset(document.bounds.right + 160, document.bounds.top);
    paste(source, topLeft);
    revealSelection();
  }

  void duplicate() {
    final copied = selectedDocument;
    paste(copied, copied.bounds.topLeft + const Offset(24, 24));
  }

  void move(Map<String, Rect> rects) {
    if (rects.entries.every(
      (entry) => document.byId[entry.key]?.rect == entry.value,
    )) {
      return;
    }
    commit(
      document.copyWith(
        nodes: document.nodes.map((n) {
          final next = rects[n.id];
          return next != null && next != n.rect && !n.locked
              ? n.copyWith(rect: next)
              : n;
        }),
      ),
    );
  }

  void reparentSelection() {
    final except = descendants(selection, includeLocked: true);
    commit(
      document.copyWith(
        nodes: document.nodes.map(
          (n) =>
              selection.contains(n.id) &&
                  !n.locked &&
                  !selection.contains(n.parent)
              ? n.copyWith(parent: parentAt(n.rect.center, except: except))
              : n,
        ),
      ),
    );
  }

  void nudge(Offset delta) {
    move({
      for (final id in descendants(selection))
        if (document.byId[id] case final n? when !n.locked)
          id: n.rect.shift(delta),
    });
  }

  List<CanvasNode> get selectedNodes => [
    for (final n in document.nodes)
      if (selection.contains(n.id)) n,
  ];

  /// Whether the selection is one whole group already.
  bool get isGrouped {
    final nodes = selectedNodes;
    return nodes.isNotEmpty &&
        nodes.first.group != null &&
        nodes.every((n) => n.group == nodes.first.group);
  }

  bool get canGroup => selection.length > 1 && !isGrouped;
  bool get canUngroup => selectedNodes.any((n) => n.group != null);

  void group(bool enabled) {
    if (enabled ? !canGroup : !canUngroup) return;
    final id = enabled ? newId() : null;
    commit(
      document.copyWith(
        nodes: document.nodes.map(
          (n) =>
              selection.contains(n.id) && !n.locked ? n.copyWith(group: id) : n,
        ),
      ),
    );
  }

  /// Changes the look of the unlocked items in [ids] as one step.
  void restyle(Set<String> ids, CanvasStyle Function(CanvasStyle) change) {
    final changed = <String, CanvasNode>{
      for (final n in document.nodes)
        if (ids.contains(n.id) && !n.locked)
          if (change(n.style) case final style when style != n.style)
            n.id: n.copyWith(style: style),
    };
    if (changed.isEmpty) return;
    commit(
      document.copyWith(nodes: document.nodes.map((n) => changed[n.id] ?? n)),
    );
  }

  /// The colour [recolor] would change, or null when the items differ.
  CanvasTone? get tone {
    final edge = selectedEdge;
    if (edge != null) return edge.tone;
    final tones = {
      for (final n in selectedNodes)
        if (n.kind != CanvasKind.image)
          n.kind.isLine ? n.style.stroke : n.style.fill,
    };
    return tones.length == 1 ? tones.single : null;
  }

  void recolor(CanvasTone tone) {
    final edge = selectedEdge;
    if (edge != null) {
      if (tone != CanvasTone.none && edge.tone != tone) {
        updateEdge(edge.copyWith(tone: tone));
      }
      return;
    }
    final updates = <String, CanvasNode>{};
    for (final id in selection) {
      final node = document.byId[id];
      if (node == null || node.locked || node.kind == CanvasKind.image) {
        continue;
      }
      final line = node.kind.isLine;
      if (line && tone == CanvasTone.none ||
          (line ? node.style.stroke : node.style.fill) == tone) {
        continue;
      }
      updates[id] = node.copyWith(
        style: line
            ? node.style.copyWith(stroke: tone)
            : node.style.copyWith(fill: tone),
      );
    }
    if (updates.isNotEmpty) {
      commit(
        document.copyWith(nodes: document.nodes.map((n) => updates[n.id] ?? n)),
      );
    }
  }

  void lock() {
    if (selection.isEmpty) return;
    final lock = selection.any((id) => document.byId[id]?.locked == false);
    commit(
      document.copyWith(
        nodes: document.nodes.map(
          (n) => selection.contains(n.id) ? n.copyWith(locked: lock) : n,
        ),
      ),
    );
  }

  /// Moves the selection one step in front of or behind its neighbours, or
  /// with [all] in front of or behind everything.
  void order(bool forward, {bool all = false}) {
    if (selection.isEmpty) return;
    final nodes = [...document.nodes];
    bool selected(CanvasNode n) => selection.contains(n.id) && !n.locked;
    if (all) {
      final picked = nodes.where(selected).toList();
      final rest = nodes.where((n) => !selected(n)).toList();
      final next = forward ? [...rest, ...picked] : [...picked, ...rest];
      if (!listEquals(next, nodes)) commit(document.copyWith(nodes: next));
      return;
    }
    var changed = false;
    final delta = forward ? 1 : -1;
    for (
      var i = forward ? nodes.length - 2 : 1;
      forward ? i >= 0 : i < nodes.length;
      i -= delta
    ) {
      final next = i + delta;
      if (selected(nodes[i]) && !selected(nodes[next])) {
        final node = nodes[i];
        nodes[i] = nodes[next];
        nodes[next] = node;
        changed = true;
      }
    }
    if (changed) commit(document.copyWith(nodes: nodes));
  }

  void align(CanvasAlign mode) {
    final nodes = document.nodes
        .where(
          (n) =>
              selection.contains(n.id) &&
              !n.locked &&
              !selection.contains(n.parent),
        )
        .toList();
    if (nodes.length < 2) return;
    final bounds = nodes
        .map((n) => n.rect)
        .reduce((a, b) => a.expandToInclude(b));
    final rects = <String, Rect>{};
    if (mode == CanvasAlign.horizontal || mode == CanvasAlign.vertical) {
      final horizontal = mode == CanvasAlign.horizontal;
      double start(Rect r) => horizontal ? r.left : r.top;
      double span(Rect r) => horizontal ? r.width : r.height;
      nodes.sort((a, b) => start(a.rect).compareTo(start(b.rect)));
      final gap = math.max(
        0.0,
        (span(bounds) - nodes.fold(0.0, (sum, n) => sum + span(n.rect))) /
            (nodes.length - 1),
      );
      var cursor = start(bounds);
      for (final n in nodes) {
        rects[n.id] = n.rect.shift(
          horizontal
              ? Offset(cursor - n.rect.left, 0)
              : Offset(0, cursor - n.rect.top),
        );
        cursor += span(n.rect) + gap;
      }
    } else {
      for (final n in nodes) {
        final r = n.rect;
        rects[n.id] = r.shift(switch (mode) {
          CanvasAlign.left => Offset(bounds.left - r.left, 0),
          CanvasAlign.center => Offset(bounds.center.dx - r.center.dx, 0),
          CanvasAlign.right => Offset(bounds.right - r.right, 0),
          CanvasAlign.top => Offset(0, bounds.top - r.top),
          CanvasAlign.middle => Offset(0, bounds.center.dy - r.center.dy),
          CanvasAlign.bottom => Offset(0, bounds.bottom - r.bottom),
          _ => Offset.zero,
        });
      }
    }
    for (final n in nodes) {
      final delta = rects[n.id]!.topLeft - n.rect.topLeft;
      for (final id in descendants({n.id}).difference({n.id})) {
        rects.putIfAbsent(id, () => document.byId[id]!.rect.shift(delta));
      }
    }
    move(rects);
  }
}
