import 'dart:math' as math;
import 'dart:ui';

import 'canvas_model.dart';

extension CanvasSideGeometry on CanvasSide {
  Offset get direction => switch (this) {
    CanvasSide.left => const Offset(-1, 0),
    CanvasSide.top => const Offset(0, -1),
    CanvasSide.right => const Offset(1, 0),
    CanvasSide.bottom => const Offset(0, 1),
  };
  CanvasSide get opposite => CanvasSide.values[(index + 2) % 4];
}

Offset anchorPoint(CanvasNode node, CanvasSide side, [String? column]) {
  final r = node.rect;
  final index = node.columns.indexWhere((c) => c.id == column);
  if (index >= 0 && (side == CanvasSide.left || side == CanvasSide.right)) {
    final y =
        r.top + CanvasNode.tableHeader + CanvasNode.rowHeight * (index + .5);
    return Offset(side == CanvasSide.left ? r.left : r.right, y);
  }
  return switch (side) {
    CanvasSide.left => r.centerLeft,
    CanvasSide.top => r.topCenter,
    CanvasSide.right => r.centerRight,
    CanvasSide.bottom => r.bottomCenter,
  };
}

CanvasSide nearestSide(CanvasNode node, Offset p, {String? column}) {
  final sides = column == null
      ? CanvasSide.values
      : [CanvasSide.left, CanvasSide.right];
  return sides.reduce(
    (a, b) =>
        (p - anchorPoint(node, a, column)).distanceSquared <=
            (p - anchorPoint(node, b, column)).distanceSquared
        ? a
        : b,
  );
}

class CanvasEdgeGeometry {
  CanvasEdgeGeometry(
    this.path,
    this.from,
    this.to,
    this.start,
    this.end, {
    this.points = const [],
    this.controls = const [],
  });
  final Path path;
  final Offset from, to;
  final CanvasSide start, end;
  final List<Offset> points, controls;

  Offset get midpoint {
    final metric = path.computeMetrics().firstOrNull;
    return metric?.getTangentForOffset(metric.length / 2)?.position ?? from;
  }
}

final _edgeGeometryCache =
    Expando<
      ({
        Rect from,
        Rect to,
        Offset start,
        Offset end,
        CanvasSide startSide,
        CanvasSide endSide,
        CanvasEdgeGeometry geometry,
      })
    >();

CanvasEdgeGeometry? edgeGeometry(CanvasDocument doc, CanvasEdge edge) {
  final a = doc.byId[edge.from.node], b = doc.byId[edge.to.node];
  if (a == null || b == null) return null;
  final start =
      edge.from.side ?? nearestSide(a, b.rect.center, column: edge.from.column);
  final end =
      edge.to.side ?? nearestSide(b, a.rect.center, column: edge.to.column);
  final from = anchorPoint(a, start, edge.from.column);
  final to = anchorPoint(b, end, edge.to.column);
  final cached = _edgeGeometryCache[edge];
  if (cached != null &&
      cached.from == a.rect &&
      cached.to == b.rect &&
      cached.start == from &&
      cached.end == to &&
      cached.startSide == start &&
      cached.endSide == end) {
    return cached.geometry;
  }
  CanvasEdgeGeometry remember(CanvasEdgeGeometry geometry) {
    _edgeGeometryCache[edge] = (
      from: a.rect,
      to: b.rect,
      start: from,
      end: to,
      startSide: start,
      endSide: end,
      geometry: geometry,
    );
    return geometry;
  }

  final path = Path()..moveTo(from.dx, from.dy);
  if (edge.route == CanvasRoute.straight) {
    path.lineTo(to.dx, to.dy);
    return remember(
      CanvasEdgeGeometry(path, from, to, start, end, points: [from, to]),
    );
  }
  if (edge.route == CanvasRoute.curved) {
    final reach = ((to - from).distance * .42).clamp(32.0, 180.0);
    final p = from + start.direction * reach;
    final q = to + end.direction * reach;
    path.cubicTo(p.dx, p.dy, q.dx, q.dy, to.dx, to.dy);
    return remember(
      CanvasEdgeGeometry(path, from, to, start, end, controls: [p, q]),
    );
  }
  final points = elbowPoints(
    from,
    to,
    start,
    end,
    a.rect,
    b.rect,
    bend: edge.bend,
  );
  return remember(
    CanvasEdgeGeometry(
      roundedElbow(points),
      from,
      to,
      start,
      end,
      points: points,
    ),
  );
}

List<Offset> elbowPoints(
  Offset from,
  Offset to,
  CanvasSide start,
  CanvasSide end,
  Rect a,
  Rect b, {
  double bend = 0,
}) {
  const clearance = 14.0;
  final p = from + start.direction * clearance,
      q = to + end.direction * clearance;
  final union = a.expandToInclude(b);
  final middleX = (p.dx + q.dx) / 2 + bend;
  final middleY = (p.dy + q.dy) / 2 + bend;
  final lanesX = [
    middleX,
    p.dx,
    q.dx,
    union.left - clearance,
    union.right + clearance,
  ];
  final lanesY = [
    middleY,
    p.dy,
    q.dy,
    union.top - clearance,
    union.bottom + clearance,
  ];
  final candidates = <List<Offset>>[
    for (final x in lanesX) [p, Offset(x, p.dy), Offset(x, q.dy), q],
    for (final y in lanesY) [p, Offset(p.dx, y), Offset(q.dx, y), q],
    for (final x in lanesX)
      for (final y in lanesY) ...[
        [p, Offset(x, p.dy), Offset(x, y), Offset(q.dx, y), q],
        [p, Offset(p.dx, y), Offset(x, y), Offset(x, q.dy), q],
      ],
  ];
  bool crosses(Offset x, Offset y, Rect r) {
    if (x.dx == y.dx) {
      return x.dx > r.left &&
          x.dx < r.right &&
          math.max(x.dy, y.dy) > r.top &&
          math.min(x.dy, y.dy) < r.bottom;
    }
    return x.dy > r.top &&
        x.dy < r.bottom &&
        math.max(x.dx, y.dx) > r.left &&
        math.min(x.dx, y.dx) < r.right;
  }

  double score(List<Offset> route) {
    var cost = 0.0;
    for (var i = 1; i < route.length; i++) {
      final x = route[i - 1], y = route[i];
      cost += (x - y).distance;
      if (crosses(x, y, a.inflate(6)) || crosses(x, y, b.inflate(6))) {
        cost += 1e9;
      }
    }
    final hasBend = route.any((p) => p.dx == middleX || p.dy == middleY);
    return cost + (hasBend ? 0 : bend.abs() * 2);
  }

  var best = candidates.first;
  var bestScore = score(best);
  for (final route in candidates.skip(1)) {
    final cost = score(route);
    if (cost < bestScore - .01) {
      best = route;
      bestScore = cost;
    }
  }
  return [from, ...best, to].fold<List<Offset>>([], (out, p) {
    if (out.isNotEmpty && out.last == p) return out;
    if (out.length >= 2) {
      final a = out[out.length - 2], b = out.last;
      if ((a.dx == b.dx && b.dx == p.dx || a.dy == b.dy && b.dy == p.dy) &&
          (a - b).distance + (b - p).distance == (a - p).distance) {
        out.removeLast();
      }
    }
    return out..add(p);
  });
}

Path roundedElbow(List<Offset> points) {
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length - 1; i++) {
    final a = points[i - 1], b = points[i], c = points[i + 1];
    final radius = math.min(
      8.0,
      math.min((a - b).distance, (c - b).distance) / 2,
    );
    final start = b + (a - b) * (radius / (a - b).distance);
    final end = b + (c - b) * (radius / (c - b).distance);
    path.lineTo(start.dx, start.dy);
    path.quadraticBezierTo(b.dx, b.dy, end.dx, end.dy);
  }
  return path..lineTo(points.last.dx, points.last.dy);
}

double segmentDistance(Offset p, Offset a, Offset b) {
  final v = b - a, w = p - a;
  if (v == Offset.zero) return w.distance;
  final t = ((v.dx * w.dx + v.dy * w.dy) / v.distanceSquared).clamp(0.0, 1.0);
  return (p - (a + v * t)).distance;
}

class CanvasGuide {
  const CanvasGuide(this.from, this.to);
  final Offset from, to;
}

(Offset, List<CanvasGuide>) snapCanvas(
  Rect moving,
  Iterable<Rect> targets, {
  double tolerance = 6,
  bool grid = false,
  double spacing = 20,
}) {
  double correctionX = double.infinity, correctionY = double.infinity;
  CanvasGuide? guideX, guideY;
  final rects = targets.toList();
  for (final target in rects) {
    for (final x in [moving.left, moving.center.dx, moving.right]) {
      for (final t in [target.left, target.center.dx, target.right]) {
        final delta = t - x;
        if (delta.abs() <= tolerance && delta.abs() < correctionX.abs()) {
          correctionX = delta;
          guideX = CanvasGuide(
            Offset(t, math.min(target.top, moving.top) - 12),
            Offset(t, math.max(target.bottom, moving.bottom) + 12),
          );
        }
      }
    }
    for (final y in [moving.top, moving.center.dy, moving.bottom]) {
      for (final t in [target.top, target.center.dy, target.bottom]) {
        final delta = t - y;
        if (delta.abs() <= tolerance && delta.abs() < correctionY.abs()) {
          correctionY = delta;
          guideY = CanvasGuide(
            Offset(math.min(target.left, moving.left) - 12, t),
            Offset(math.max(target.right, moving.right) + 12, t),
          );
        }
      }
    }
  }
  // Match the gap between adjacent neighbors on the same horizontal or vertical band.
  void equalSpacing(bool horizontal) {
    Rect orient(Rect r) =>
        horizontal ? r : Rect.fromLTRB(r.top, r.left, r.bottom, r.right);
    final m = orient(moving);
    final row =
        rects
            .map(orient)
            .where((r) => r.top < m.bottom && r.bottom > m.top)
            .toList()
          ..sort((a, b) => a.left.compareTo(b.left));
    for (var i = 1; i < row.length; i++) {
      final a = row[i - 1], b = row[i];
      final gap = b.left - a.right;
      if (gap <= 0) continue;
      for (final x in [
        a.left - gap - m.width,
        b.right + gap,
        if (gap >= m.width) a.right + (gap - m.width) / 2,
      ]) {
        final delta = x - m.left;
        if (delta.abs() > tolerance ||
            delta.abs() >= (horizontal ? correctionX : correctionY).abs()) {
          continue;
        }
        final y = m.center.dy;
        final low = math.min(a.right, x);
        final high = math.max(b.left, x + m.width);
        if (horizontal) {
          correctionX = delta;
          guideX = CanvasGuide(Offset(low, y), Offset(high, y));
        } else {
          correctionY = delta;
          guideY = CanvasGuide(Offset(y, low), Offset(y, high));
        }
      }
    }
  }

  equalSpacing(true);
  equalSpacing(false);
  double fallback(double value) =>
      grid ? (value / spacing).round() * spacing - value : 0;
  return (
    Offset(
      correctionX.isFinite ? correctionX : fallback(moving.left),
      correctionY.isFinite ? correctionY : fallback(moving.top),
    ),
    [?guideX, ?guideY],
  );
}

CanvasViewport fitCanvas(
  Rect bounds,
  Size size, {
  double padding = 56,
  double maximum = 4,
  double minimum = .1,
}) {
  if (bounds.isEmpty) return const CanvasViewport();
  final zoom = math
      .min(
        (size.width - 2 * padding) / bounds.width,
        (size.height - 2 * padding) / bounds.height,
      )
      .clamp(minimum, maximum);
  return CanvasViewport(
    offset: size.center(Offset.zero) - bounds.center * zoom,
    zoom: zoom,
  );
}

List<Offset> simplifyStroke(List<Offset> points, {double tolerance = 1.4}) {
  if (points.length <= 2) return points;
  final kept = <int>{0, points.length - 1};
  final ranges = [(0, points.length - 1)];
  while (ranges.isNotEmpty) {
    final (start, end) = ranges.removeLast();
    var furthest = tolerance;
    int? index;
    for (var i = start + 1; i < end; i++) {
      final distance = segmentDistance(points[i], points[start], points[end]);
      if (distance > furthest) {
        furthest = distance;
        index = i;
      }
    }
    if (index != null) {
      kept.add(index);
      ranges.addAll([(start, index), (index, end)]);
    }
  }
  return (kept.toList()..sort()).map((i) => points[i]).toList();
}
