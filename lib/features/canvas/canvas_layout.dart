import 'dart:math' as math;
import 'dart:ui';

import 'canvas_model.dart';

CanvasDocument layoutCanvas(CanvasDocument document, Set<String> selection) {
  final included = document.nodes
      .where(
        (n) => !n.locked && (selection.isEmpty || selection.contains(n.id)),
      )
      .map((n) => n.id)
      .toSet();
  final roots = document.nodes
      .where((n) => included.contains(n.id) && !included.contains(n.parent))
      .toList();
  if (roots.isEmpty) return document;
  final rootIds = roots.map((n) => n.id).toSet();
  String rootOf(CanvasNode n) {
    final visited = <String>{};
    while (!rootIds.contains(n.id) && visited.add(n.id)) {
      final parent = document.byId[n.parent];
      if (parent == null || parent.locked) break;
      n = parent;
    }
    return n.id;
  }

  final links = <String, Set<String>>{for (final n in roots) n.id: {}};
  final incoming = <String, int>{for (final n in roots) n.id: 0};
  for (final edge in document.edges) {
    final a = document.byId[edge.from.node], b = document.byId[edge.to.node];
    if (a == null || b == null) continue;
    final from = rootOf(a), to = rootOf(b);
    if (from != to &&
        rootIds.contains(from) &&
        rootIds.contains(to) &&
        links[from]!.add(to)) {
      incoming[to] = incoming[to]! + 1;
    }
  }
  final layer = <String, int>{};
  if (links.values.every((v) => v.isEmpty)) {
    final count = math.sqrt(roots.length).ceil();
    for (final (i, n) in roots.indexed) {
      layer[n.id] = i % count;
    }
  } else {
    final pending = roots.map((n) => n.id).toSet();
    final rank = <String, int>{};
    final ready = pending.where((id) => incoming[id] == 0).toList();
    var next = 0;
    while (pending.isNotEmpty) {
      // Break a cycle at the first unplaced node to keep layout deterministic.
      final id = next < ready.length ? ready[next++] : pending.first;
      if (!pending.remove(id)) continue;
      layer[id] = rank[id] ?? 0;
      for (final to in links[id]!) {
        if (!pending.contains(to)) continue;
        rank[to] = math.max(rank[to] ?? 0, layer[id]! + 1);
        incoming[to] = incoming[to]! - 1;
        if (incoming[to] == 0) ready.add(to);
      }
    }
  }
  final groups = <int, List<CanvasNode>>{};
  for (final n in roots) {
    (groups[layer[n.id]!] ??= []).add(n);
  }
  final bounds = document.subset(rootIds).bounds;
  var x = bounds.left;
  final offsets = <String, Offset>{};
  for (final rank in groups.keys.toList()..sort()) {
    final nodes = groups[rank]!;
    var y = bounds.top + 26;
    var width = 0.0;
    for (final n in nodes) {
      offsets[n.id] = Offset(x, y) - n.rect.topLeft;
      y += n.rect.height + 64;
      width = math.max(width, n.rect.width);
    }
    x += width + 100;
  }
  return document.copyWith(
    nodes: document.nodes.map((n) {
      if (n.locked) return n;
      final root = rootOf(n);
      final delta = offsets[root];
      return delta == null ? n : n.copyWith(rect: n.rect.shift(delta));
    }),
  );
}
