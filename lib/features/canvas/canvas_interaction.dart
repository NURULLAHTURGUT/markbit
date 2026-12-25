part of 'canvas_editor.dart';

extension _CanvasInteraction on _CanvasEditorState {
  Offset _screen(PointerEvent event) =>
      box?.globalToLocal(event.position) ?? event.localPosition;

  CanvasNode? _nodeAt(
    Offset world, {
    bool insideSection = true,
    String? except,
  }) {
    final nodes = doc.nodes.reversed.where((n) => n.id != except);
    for (final n in nodes) {
      if (n.kind == CanvasKind.section) continue;
      if (n.kind == CanvasKind.line || n.kind == CanvasKind.pen) {
        final points = n.points.map(n.absolutePoint).toList();
        for (var i = 1; i < points.length; i++) {
          if (segmentDistance(world, points[i - 1], points[i]) <=
              6 / view.zoom) {
            return n;
          }
        }
      } else if (n.rect.inflate(2 / view.zoom).contains(world) &&
          canvasNodePath(n).contains(world)) {
        return n;
      }
    }
    return nodes
        .where(
          (n) =>
              n.kind == CanvasKind.section &&
              (insideSection && n.rect.contains(world) ||
                  Rect.fromLTWH(
                    n.rect.left,
                    n.rect.top - 25,
                    n.rect.width,
                    25,
                  ).contains(world)),
        )
        .firstOrNull;
  }

  CanvasEdge? _edgeAt(Offset world) {
    final tolerance = 7 / view.zoom;
    for (final edge in doc.edges.reversed) {
      final a = doc.byId[edge.from.node], b = doc.byId[edge.to.node];
      if (a == null ||
          b == null ||
          !a.rect
              .expandToInclude(b.rect)
              .inflate(180 + edge.bend.abs())
              .contains(world)) {
        continue;
      }
      final g = edgeGeometry(doc, edge);
      if (g == null) continue;
      if (edge.label.isNotEmpty &&
          (g.midpoint - world).distance <= 18 / view.zoom) {
        return edge;
      }
      final metric = g.path.computeMetrics().firstOrNull;
      if (metric == null) continue;
      var previous = g.from;
      final step = math.max(6.0, metric.length / 180);
      for (var d = step; d < metric.length + step; d += step) {
        final point =
            metric.getTangentForOffset(math.min(d, metric.length))?.position ??
            g.to;
        if (segmentDistance(world, previous, point) <= tolerance) return edge;
        previous = point;
      }
    }
    return null;
  }

  int? _columnIndex(CanvasNode n, Offset world) {
    if (n.kind != CanvasKind.table || n.columns.isEmpty) return null;
    final i =
        ((world.dy - n.rect.top - CanvasNode.tableHeader) /
                CanvasNode.rowHeight)
            .floor();
    return i >= 0 && i < n.columns.length ? i : null;
  }

  CanvasAnchor _anchor(CanvasNode n, Offset world) {
    final index = _columnIndex(n, world);
    final column = index == null ? null : n.columns[index].id;
    return CanvasAnchor(
      n.id,
      side: nearestSide(n, world, column: column),
      column: column,
    );
  }

  Offset _anchorWorld(CanvasAnchor a) {
    final n = doc.byId[a.node];
    return n == null
        ? Offset.zero
        : anchorPoint(n, a.side ?? CanvasSide.right, a.column);
  }

  List<CanvasAnchor> _nodeAnchors(CanvasNode n) {
    if (n.kind == CanvasKind.line || n.kind == CanvasKind.pen || n.locked) {
      return [];
    }
    if (n.kind == CanvasKind.table &&
        rowHover != null &&
        tableHover == n.id &&
        rowHover! < n.columns.length) {
      final field = n.columns[rowHover!].id;
      return [
        CanvasAnchor(n.id, side: CanvasSide.left, column: field),
        CanvasAnchor(n.id, side: CanvasSide.right, column: field),
      ];
    }
    return [
      for (final side in CanvasSide.values) CanvasAnchor(n.id, side: side),
    ];
  }

  CanvasNode? get _handleNode => doc.byId[hovered] ?? controller.selectedNode;

  Offset _handlePoint(CanvasAnchor a, {bool plus = false}) =>
      view.toScreen(_anchorWorld(a)) + a.side!.direction * (plus ? 27 : 10);

  /// The resize handles [n] has room for. On a small shape the ones in the
  /// middle of a side would lie under the connection circles.
  Iterable<(int, Alignment)> _resizeSides(CanvasNode n) {
    const room = 44.0;
    final size = n.rect.size * view.zoom;
    return _resizeHandles.indexed.where(
      (h) =>
          (h.$2.x != 0 || size.width >= room) &&
          (h.$2.y != 0 || size.height >= room),
    );
  }

  /// Where a connector is bent by hand: its middle, or right after its label.
  Offset _bendPoint(CanvasEdge edge, CanvasEdgeGeometry g) {
    final metric = edge.label.isEmpty
        ? null
        : g.path.computeMetrics().firstOrNull;
    final middle = metric?.getTangentForOffset(metric.length / 2);
    if (metric == null || middle == null) return g.midpoint;
    final gap = 9 / view.zoom;
    final label = canvasLabelRect(edge, middle.position, _fontFamily);
    final along =
        (middle.vector.dx.abs() > middle.vector.dy.abs()
                ? label.width
                : label.height) /
            2 +
        gap;
    final at = metric.length / 2 + along;
    final point = at > metric.length - gap * 2
        ? null
        : metric.getTangentForOffset(at)?.position;
    return point == null || label.inflate(gap / 2).contains(point)
        ? label.bottomCenter + Offset(0, gap)
        : point;
  }

  bool _close(Offset a, Offset b, [double radius = 8]) =>
      (a - b).distanceSquared <= radius * radius;

  /// Whether [event] comes from the mouse that holds the current gesture.
  /// A mouse that hovers or presses again has released its buttons, even
  /// when the release itself never arrived (it can be lost outside the
  /// window), so that gesture is over.
  bool _staleGesture(PointerEvent event) =>
      pointer != null &&
      event.kind == PointerDeviceKind.mouse &&
      event.device == pointerDevice;

  void _abandonGesture() {
    controller.endGesture();
    _resetGesture();
  }

  void _hover(PointerHoverEvent event) {
    final local = event.localPosition;
    cursor = local;
    if (_staleGesture(event)) _abandonGesture();
    if (pointer != null) return;
    final world = view.toWorld(local);
    final n = _nodeAt(world, insideSection: false);
    final old = doc.byId[hovered];
    final next =
        n ??
        (old != null &&
                _nodeAnchors(old).any(
                  (a) =>
                      _close(local, _handlePoint(a, plus: true), 14) ||
                      _close(local, _handlePoint(a), 12),
                )
            ? old
            : null);
    final index = next == null ? null : _columnIndex(next, world);
    if (next?.id != hovered || index != rowHover) {
      refresh(() {
        hovered = next?.id;
        tableHover = next?.kind == CanvasKind.table ? next?.id : null;
        rowHover = index;
      });
    }
  }

  void _down(PointerDownEvent event) {
    final local = _screen(event);
    cursor = local;
    _uncovering?.cancel();
    if (flyout != null) refresh(() => flyout = null);
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      _contextMenu(local, event.position);
      return;
    }
    if (_staleGesture(event)) _abandonGesture();
    if (pointer != null) return;
    // A press with the hand always pans; only a click that ends without
    // moving picks up what it landed on (see _handClick).
    handClick =
        tool == _Tool.hand && !space && (event.buttons & kPrimaryButton) != 0;
    final isPan =
        space ||
        tool == _Tool.hand ||
        (event.buttons & kMiddleMouseButton) != 0;
    if (!isPan && (event.buttons & kPrimaryButton) == 0) return;
    _stopAnimation();
    focus.requestFocus();
    if (editing != null) _finishEdit();
    down = end = local;
    pointer = event.pointer;
    pointerDevice = event.device;
    moved = false;
    extend = shift;
    if (isPan) {
      refresh(() => drag = _DragMode.pan);
      return;
    }

    final world = view.toWorld(local);
    if (writable && (tool == _Tool.select || tool == _Tool.connector)) {
      final edge = controller.selectedEdge;
      final g = edge == null ? null : edgeGeometry(doc, edge);
      if (g != null) {
        if (_close(local, view.toScreen(g.from)) ||
            _close(local, view.toScreen(g.to))) {
          reattachFrom = _close(local, view.toScreen(g.from));
          final other = reattachFrom ? edge!.to : edge!.from;
          connecting = CanvasAnchor(
            other.node,
            side: reattachFrom ? g.end : g.start,
            column: other.column,
          );
          changedEdge = edge;
          refresh(() => drag = _DragMode.reattach);
          return;
        }
        if (edge!.route == CanvasRoute.elbow &&
            _close(local, view.toScreen(_bendPoint(edge, g)), 7)) {
          changedEdge = edge;
          controller.beginGesture();
          refresh(() => drag = _DragMode.bend);
          return;
        }
      }
      final selected = controller.selectedNode;
      if (selected != null &&
          !selected.locked &&
          selected.kind != CanvasKind.table) {
        for (final (_, side) in _resizeSides(selected)) {
          final h = view.toScreen(side.withinRect(selected.rect));
          if (_close(local, h, 5)) {
            resizeSide = side;
            resizeNode = selected;
            controller.beginGesture();
            refresh(() => drag = _DragMode.resize);
            return;
          }
        }
      }
      final handleNode = _handleNode;
      if (handleNode != null) {
        for (final anchor in _nodeAnchors(handleNode)) {
          if (_close(local, _handlePoint(anchor, plus: true), 9)) {
            _resetGesture();
            _quickAdd(handleNode, anchor);
            return;
          }
          if (_close(local, _handlePoint(anchor), 7)) {
            connecting = anchor;
            refresh(() => drag = _DragMode.connect);
            return;
          }
        }
      }
    }

    final hit = _nodeAt(world, insideSection: tool == _Tool.select);
    if (writable && tool == _Tool.connector) {
      if (hit != null && !hit.locked) {
        connecting = _anchor(hit, world);
        refresh(() => drag = _DragMode.connect);
      } else {
        _resetGesture();
      }
      return;
    }
    if (writable && tool.kind != null) {
      pen
        ..clear()
        ..add(world);
      refresh(() => drag = _DragMode.create);
      return;
    }

    if (hit != null &&
        hit.kind == CanvasKind.table &&
        writable &&
        !hit.locked) {
      final row = _columnIndex(hit, world);
      final r = hit.rect;
      if (row != null) {
        if (world.dx > r.right - 19) {
          final cols = [...hit.columns]..removeAt(row);
          controller.updateNode(hit.copyWith(columns: cols).fitTable());
          _resetGesture();
          return;
        }
        if (world.dx < r.left + 10) {
          reorderNode = hit;
          reorderIndex = row;
          controller.beginGesture();
          refresh(() => drag = _DragMode.reorder);
          return;
        }
      } else if (world.dy >=
          r.top +
              CanvasNode.tableHeader +
              CanvasNode.rowHeight * hit.columns.length) {
        _addColumn(hit);
        _resetGesture();
        return;
      }
    }
    final edge = (hit == null || hit.kind == CanvasKind.section)
        ? _edgeAt(world)
        : null;
    if (edge != null) {
      controller.select(edge: edge.id);
    } else if (hit != null &&
        (hit.kind != CanvasKind.section ||
            world.dy < hit.rect.top + 14 / view.zoom ||
            controller.selection.contains(hit.id))) {
      final ids = controller.groupOf(hit);
      if (extend || !controller.selection.contains(hit.id)) {
        controller.select(ids: ids, extend: extend);
      }
      if (writable && !hit.locked && controller.selection.contains(hit.id)) {
        duplicateOnDrag = HardwareKeyboard.instance.isAltPressed;
        _prepareMove();
        controller.beginGesture();
        refresh(() => drag = _DragMode.moving);
      }
    } else {
      marqueeStart = extend ? {...controller.selection} : {};
      if (!extend) controller.select();
      refresh(() => drag = _DragMode.marquee);
    }
  }

  void _prepareMove() {
    moveRects = {
      for (final id in controller.descendants(controller.selection))
        if (doc.byId[id] case final n? when !n.locked) id: n.rect,
    };
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != pointer || down == null) return;
    final local = _screen(event);
    cursor = local;
    final world = view.toWorld(local);
    final delta = (local - down!) / view.zoom;
    final previous = end!;
    end = local;
    if ((local - down!).distance > 3) moved = true;
    if (!moved &&
        drag != _DragMode.pan &&
        drag != _DragMode.connect &&
        drag != _DragMode.reattach) {
      return;
    }
    switch (drag) {
      case _DragMode.pan:
        controller.view(
          CanvasViewport(
            offset: view.offset + local - previous,
            zoom: view.zoom,
          ),
        );
      case _DragMode.moving:
        if (duplicateOnDrag) {
          final copy = controller.selectedDocument;
          controller.paste(copy, copy.bounds.topLeft);
          _prepareMove();
          duplicateOnDrag = false;
        }
        if (moveRects.isEmpty) return;
        final bounds = moveRects.values
            .reduce((a, b) => a.expandToInclude(b))
            .shift(delta);
        final (snap, lines) = snapCanvas(
          bounds,
          doc.nodes
              .where(
                (n) =>
                    !moveRects.containsKey(n.id) &&
                    n.kind != CanvasKind.section,
              )
              .map((n) => n.rect),
          tolerance: 6 / view.zoom,
          grid: doc.snapToGrid,
        );
        guides = lines;
        controller.move(
          moveRects.map((id, rect) => MapEntry(id, rect.shift(delta + snap))),
        );
      case _DragMode.resize:
        final original = resizeNode!;
        final side = resizeSide!;
        final r = original.rect;
        var width = math.max(20.0, r.width + delta.dx * side.x);
        var height = math.max(20.0, r.height + delta.dy * side.y);
        // A picture keeps its proportions unless Shift is held; everything
        // else keeps them only then.
        final keep = original.kind == CanvasKind.image ? !shift : shift;
        if (keep && r.width > 0 && r.height > 0) {
          final scale = side.x == 0
              ? height / r.height
              : side.y == 0
              ? width / r.width
              : math.max(width / r.width, height / r.height);
          width = r.width * scale;
          height = r.height * scale;
        }
        if (original.kind == CanvasKind.text) {
          final needed = controller.textBoxHeight(original, width);
          final hugs =
              side.y == 0 &&
              r.height <= controller.textBoxHeight(original, r.width);
          height = hugs ? needed : math.max(height, needed);
        }
        final x = side.x < 0
            ? r.right - width
            : side.x == 0
            ? r.center.dx - width / 2
            : r.left;
        final y = side.y < 0
            ? r.bottom - height
            : side.y == 0
            ? r.center.dy - height / 2
            : r.top;
        controller.updateNode(
          original.copyWith(rect: Rect.fromLTWH(x, y, width, height)),
        );
      case _DragMode.marquee:
        final r = Rect.fromPoints(view.toWorld(down!), world);
        controller.select(
          ids: {
            ...marqueeStart,
            for (final n in doc.nodes)
              if (r.contains(n.rect.topLeft) && r.contains(n.rect.bottomRight))
                n.id,
          },
        );
      case _DragMode.create:
        if (tool == _Tool.pen && (pen.last - world).distance >= 1 / view.zoom) {
          pen.add(world);
        }
        refresh(() {});
      case _DragMode.connect:
      case _DragMode.reattach:
        final hit = _nodeAt(
          world,
          insideSection: false,
          except: connecting?.column == null ? connecting?.node : null,
        );
        final a = hit == null ? null : _anchor(hit, world);
        refresh(
          () => target =
              a?.node == connecting?.node && a?.column == connecting?.column
              ? null
              : a,
        );
      case _DragMode.bend:
        final edge = changedEdge!;
        controller.updateEdge(
          edge.copyWith(
            bend:
                edge.bend +
                (delta.dx.abs() > delta.dy.abs() ? delta.dx : delta.dy),
          ),
        );
      case _DragMode.reorder:
        final n = reorderNode;
        final i = n == null ? null : _columnIndex(n, world);
        if (n != null && i != null && i != reorderIndex) {
          final cols = [...n.columns];
          cols.insert(i, cols.removeAt(reorderIndex!));
          reorderNode = n.copyWith(columns: cols);
          reorderIndex = i;
          controller.updateNode(reorderNode!);
        }
      case null:
        break;
    }
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != pointer || down == null) return;
    final local = _screen(event);
    final world = view.toWorld(local);
    if (moved && drag == _DragMode.moving) controller.reparentSelection();
    if (drag == _DragMode.create) {
      end = local;
      final node =
          _creationPreview(finalStroke: true) ?? _newNode(view.toWorld(down!));
      controller.insert(node);
      _afterCreate();
      // Name it right away, the way whiteboards let you type after placing.
      if (const {
        CanvasKind.text,
        CanvasKind.sticky,
        CanvasKind.card,
        CanvasKind.section,
        CanvasKind.table,
      }.contains(node.kind)) {
        _startEdit(node.id);
      }
    } else if (drag == _DragMode.connect && connecting != null && moved) {
      final source = connecting!;
      final destination = target;
      if (destination != null) {
        controller.connect(
          source,
          destination,
          template: tool == _Tool.connector ? _connectorPreset.edge : null,
        );
      } else if (doc.byId[source.node] case final n?) {
        _quickAdd(n, source, at: world);
      }
      _afterCreate();
    } else if (drag == _DragMode.reattach &&
        target != null &&
        changedEdge != null) {
      final edge = changedEdge!;
      controller.updateEdge(
        reattachFrom ? edge.copyWith(from: target) : edge.copyWith(to: target),
      );
    } else if (handClick && drag == _DragMode.pan && !moved) {
      _handClick(local, world);
    } else if (!moved &&
        drag != _DragMode.pan &&
        drag != _DragMode.connect &&
        drag != _DragMode.resize &&
        drag != _DragMode.bend &&
        drag != _DragMode.reorder) {
      final now = DateTime.now();
      if (_secondClick(local)) {
        _doubleClick(world);
        lastTap = null;
      } else {
        lastTap = now;
        lastTapPoint = local;
        // A plain click on empty canvas lets go of the selection tool, so
        // the next drag moves the view.
        if (drag == _DragMode.marquee && tool == _Tool.select && !extend) {
          refresh(() => tool = _Tool.hand);
        }
      }
    }
    controller.endGesture();
    _resetGesture();
    if (!moved && _showInspector) _uncoverSoon();
  }

  /// Whether a click at [local] completes a double click.
  bool _secondClick(Offset local) =>
      lastTap != null &&
      DateTime.now().difference(lastTap!) < const Duration(milliseconds: 340) &&
      _close(local, lastTapPoint!, 9);

  /// A double click at [world]: opens a note card, edits a shape, a table
  /// cell or a connector label, or adds text on empty canvas.
  void _doubleClick(Offset world) {
    final hit = _nodeAt(world, insideSection: false);
    final edge = hit == null ? _edgeAt(world) : null;
    if (hit?.kind == CanvasKind.noteCard) {
      _openLinkedNote(hit!);
    } else if (writable && hit != null && !hit.locked) {
      final row = _columnIndex(hit, world);
      _startEdit(
        hit.id,
        row: row,
        type: row != null && world.dx > hit.rect.left + hit.tableTypeX - 6,
      );
    } else if (writable && edge != null) {
      _startEdit(edge.id);
    } else if (writable && hit == null) {
      final node = canvasNewNode(CanvasKind.text, world - const Offset(45, 16));
      controller.insert(node);
      _startEdit(node.id);
    }
  }

  /// A click (not a drag) with the hand. On a shape, a connector or a
  /// section's title it switches to Select and selects what was clicked; the
  /// second click of a double click switches too and does what a double
  /// click does in Select. Elsewhere it only remembers the click.
  void _handClick(Offset local, Offset world) {
    final hit = _nodeAt(world, insideSection: false);
    final edge = hit == null ? _edgeAt(world) : null;
    final second = _secondClick(local);
    if (hit == null && edge == null && !second) {
      lastTap = DateTime.now();
      lastTapPoint = local;
      return;
    }
    if (!zen) refresh(() => tool = _Tool.select);
    if (second) {
      _doubleClick(world);
      lastTap = null;
      return;
    }
    if (edge != null) {
      controller.select(edge: edge.id);
    } else {
      controller.select(ids: controller.groupOf(hit!));
    }
    lastTap = DateTime.now();
    lastTapPoint = local;
  }

  void _cancel() {
    controller.endGesture(cancel: true);
    _resetGesture();
  }

  void _resetGesture() => refresh(() {
    pointer = null;
    down = end = null;
    drag = null;
    resizeSide = null;
    resizeNode = null;
    reorderNode = null;
    reorderIndex = null;
    connecting = target = null;
    changedEdge = null;
    guides = [];
    pen.clear();
  });

  String _defaultTitle(CanvasKind kind) => switch (kind) {
    CanvasKind.card ||
    CanvasKind.section ||
    CanvasKind.table => context.tr(kind.label),
    _ => '',
  };

  CanvasNode? _creationPreview({bool finalStroke = false}) {
    if (drag != _DragMode.create || !moved || down == null || end == null) {
      return null;
    }
    final kind = tool.kind!;
    final first = view.toWorld(down!), last = view.toWorld(end!);
    if (kind == CanvasKind.line || kind == CanvasKind.pen) {
      final trace = kind == CanvasKind.line ? [first, last] : [...pen, last];
      final points = finalStroke
          ? simplifyStroke(trace, tolerance: 1.6 / view.zoom)
          : trace;
      final bounds = points.fold(
        first & const Size(1, 1),
        (r, p) => r.expandToInclude(p & const Size(1, 1)),
      );
      return CanvasNode(
        id: 'preview',
        kind: kind,
        rect: bounds,
        points: points
            .map(
              (p) => Offset(
                (p.dx - bounds.left) / bounds.width,
                (p.dy - bounds.top) / bounds.height,
              ),
            )
            .toList(),
      ).copyWith(id: finalStroke ? canvasNewNode(kind, first).id : null);
    }
    final r = Rect.fromPoints(first, last);
    final width = math.max(24.0, r.width), height = math.max(24.0, r.height);
    final ratio = shift ? math.max(width, height) : null;
    return _newNode(
      r.center,
      rect: Rect.fromLTWH(r.left, r.top, ratio ?? width, ratio ?? height),
    );
  }

  /// A node for the active tool and variant: dragged to [rect], or at its
  /// natural size centred on [at] after a plain click.
  CanvasNode _newNode(Offset at, {Rect? rect}) {
    final preset = _activePreset;
    if (preset?.node case final build?) {
      final size = preset!.size ?? const Size(150, 88);
      final node = build(
        context.tr,
        rect ??
            Rect.fromCenter(center: at, width: size.width, height: size.height),
      );
      return rect == null || node.kind != CanvasKind.table
          ? node
          : node.copyWith(
              rect: node.rect.shift(rect.topLeft - node.rect.topLeft),
            );
    }
    final kind = tool.kind!;
    return canvasNewNode(
      kind,
      rect?.topLeft ?? at,
      title: _defaultTitle(kind),
      rect: rect,
    );
  }

  (Offset, Offset)? get _connectorPreview {
    if (connecting == null || end == null) return null;
    return (
      _anchorWorld(connecting!),
      target == null ? view.toWorld(end!) : _anchorWorld(target!),
    );
  }

  void _quickAdd(CanvasNode original, CanvasAnchor from, {Offset? at}) {
    final side = from.side ?? CanvasSide.right;
    final rect = original.rect;
    final center =
        at ??
        (rect.center +
            Offset(
              side.direction.dx * (rect.width + 60),
              side.direction.dy * (rect.height + 60),
            ));
    // A new linked note card needs a target. Start a regular card
    // instead of creating a dangling reference from the quick-add handle.
    final kind = original.kind == CanvasKind.noteCard
        ? CanvasKind.card
        : original.kind;
    final n = canvasNewNode(
      kind,
      center,
      title: _defaultTitle(kind),
      tone: original.style.fill,
      icon: original.icon,
    );
    final newNode = n.copyWith(
      rect: Rect.fromCenter(
        center: center,
        width: rect.width,
        height: rect.height,
      ),
      style: original.style,
    );
    final field = from.column == null ? null : newNode.columns.firstOrNull?.id;
    controller.insert(
      newNode,
      edge: CanvasEdge(
        from: from,
        to: CanvasAnchor(newNode.id, side: side.opposite, column: field),
        start: field == null ? CanvasMarker.none : CanvasMarker.one,
        end: field == null ? CanvasMarker.arrow : CanvasMarker.many,
      ),
    );
    _startEdit(newNode.id);
  }

  void _insertLibrary(CanvasLibraryItem item, Offset local) {
    if (!writable) return;
    final world = view.toWorld(local);
    final node = canvasNewNode(
      item.kind,
      world,
      title: context.tr(item.label),
      icon: item.icon,
      tone: item.tone,
    );
    controller.insert(
      node.copyWith(rect: node.rect.shift(world - node.rect.center)),
    );
    focus.requestFocus();
  }

  void _addColumn(CanvasNode node) {
    final column = CanvasColumn(name: context.tr('Column'));
    controller.updateNode(
      node.copyWith(columns: [...node.columns, column]).fitTable(),
    );
    _startEdit(node.id, row: node.columns.length);
  }

  List<Widget> _handles() {
    if (!writable ||
        drag == _DragMode.pan ||
        editing != null ||
        tool != _Tool.select && tool != _Tool.connector) {
      return [];
    }
    final p = context.palette;
    Widget marker(
      Offset point, {
      required double size,
      required String key,
      bool round = true,
      bool plus = false,
    }) => Positioned(
      left: point.dx - size / 2,
      top: point.dy - size / 2,
      child: IgnorePointer(
        child: Container(
          key: ValueKey(key),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: p.surface,
            border: Border.all(
              color: plus ? p.border : p.accent.withValues(alpha: .88),
            ),
            borderRadius: BorderRadius.circular(round ? Rad.pill : 2),
          ),
          child: plus
              ? Icon(LucideIcons.plus, size: 10, color: p.accent)
              : null,
        ),
      ),
    );
    final node = controller.selectedNode;
    final hoveredNode = _handleNode;
    final edge = controller.selectedEdge;
    final g = edge == null ? null : edgeGeometry(doc, edge);
    final handles = <Widget>[
      if (node != null && node.kind != CanvasKind.table && !node.locked)
        for (final (i, side) in _resizeSides(node))
          marker(
            view.toScreen(side.withinRect(node.rect)),
            size: 7,
            round: false,
            key: 'canvas-resize-$i',
          ),
      if (g != null) ...[
        marker(view.toScreen(g.from), size: 8, key: 'canvas-edge-start'),
        marker(view.toScreen(g.to), size: 8, key: 'canvas-edge-end'),
        if (edge!.route == CanvasRoute.elbow)
          marker(
            view.toScreen(_bendPoint(edge, g)),
            size: 8,
            round: false,
            key: 'canvas-edge-midpoint',
          ),
      ],
      if (hoveredNode != null && (drag == null || drag == _DragMode.connect))
        for (final a in _nodeAnchors(hoveredNode)) ...[
          marker(
            _handlePoint(a),
            size: 8,
            key: 'canvas-anchor-${a.side!.name}',
          ),
          if (drag == null)
            marker(
              _handlePoint(a, plus: true),
              size: 17,
              plus: true,
              key: 'canvas-quick-add-${a.side!.name}',
            ),
        ],
    ];
    if (doc.byId[tableHover] case final table?
        when !table.locked && view.zoom >= .55) {
      final local = view.toScreen(table.rect.topLeft);
      final width = table.rect.width * view.zoom;
      final i = rowHover;
      if (i != null) {
        final y =
            local.dy +
            (CanvasNode.tableHeader + (i + .5) * CanvasNode.rowHeight) *
                view.zoom;
        handles.addAll([
          Positioned(
            left: local.dx + 1,
            top: y - 6,
            child: IgnorePointer(
              child: Icon(
                LucideIcons.gripVertical,
                size: 11,
                color: p.textFaint,
              ),
            ),
          ),
          Positioned(
            left: local.dx + width - 19,
            top: y - 7,
            child: IgnorePointer(
              child: ColoredBox(
                color: p.bgSecondary,
                child: Icon(LucideIcons.x, size: 12, color: p.textMuted),
              ),
            ),
          ),
        ]);
      }
      handles.add(
        Positioned(
          left: local.dx + 10,
          top:
              local.dy +
              (CanvasNode.tableHeader +
                      (table.columns.length + .06) * CanvasNode.rowHeight) *
                  view.zoom,
          child: IgnorePointer(
            child: Text(
              '+ ${context.tr('Add column')}',
              style: TextStyle(fontSize: Fs.micro * view.zoom, color: p.accent),
            ),
          ),
        ),
      );
    }
    return handles;
  }

  void _startEdit(
    String id, {
    int? row,
    bool type = false,
    bool selectAll = true,
  }) {
    final n = doc.byId[id];
    if (!writable || n?.locked == true || n?.kind == CanvasKind.noteCard) {
      return;
    }
    final edge = doc.edges.where((e) => e.id == id).firstOrNull;
    final field = n != null && row != null && row < n.columns.length
        ? n.columns[row]
        : null;
    final value = field != null
        ? (type ? field.type : field.name)
        : n?.title ?? edge?.label ?? '';
    refresh(() {
      editing = id;
      editingRow = row;
      editingType = type;
    });
    inline.value = TextEditingValue(
      text: value,
      selection: selectAll
          ? TextSelection(baseOffset: 0, extentOffset: value.length)
          : TextSelection.collapsed(offset: value.length),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editing == id) {
        inlineFocus.requestFocus();
      }
    });
  }

  void _finishEdit({bool requestFocus = true, bool cancel = false}) {
    final id = editing, row = editingRow;
    if (id == null) return;
    final type = editingType;
    refresh(() {
      editing = null;
      editingRow = null;
    });
    if (!cancel) {
      final n = doc.byId[id], value = inline.text;
      if (n != null &&
          n.kind == CanvasKind.table &&
          row != null &&
          row < n.columns.length) {
        final cols = [...n.columns];
        if ((type ? cols[row].type : cols[row].name) != value) {
          cols[row] = type
              ? cols[row].copyWith(type: value)
              : cols[row].copyWith(name: value);
          controller.updateNode(n.copyWith(columns: cols).fitTable());
        }
      } else if (n != null && n.title != value) {
        final updated = n.copyWith(title: value);
        controller.updateNode(
          n.kind == CanvasKind.table ? updated.fitTable() : updated,
        );
      } else {
        final edge = doc.edges.where((e) => e.id == id).firstOrNull;
        if (edge != null && edge.label != value) {
          controller.updateEdge(edge.copyWith(label: value));
        }
      }
    }
    if (requestFocus) focus.requestFocus();
  }

  Widget? _inlineEditor() {
    final id = editing;
    if (id == null) return null;
    final p = context.palette;
    final n = doc.byId[id];
    final row = editingRow;
    // Each field sits exactly on the text the painter would draw, with the
    // same size and weight, so editing never shifts or doubles the label.
    Rect r;
    var size = n?.style.textSize ?? Fs.caption;
    var weight = FontWeight.w600;
    var align = n?.style.align ?? TextAlign.center;
    var mono = false;
    var multiline = false;
    var pad = 6.0;
    if (n == null) {
      final edge = doc.edges.where((e) => e.id == id).firstOrNull;
      final g = edge == null ? null : edgeGeometry(doc, edge);
      if (g == null) return null;
      r = Rect.fromCenter(center: g.midpoint, width: 150, height: 26);
      size = Fs.caption;
      weight = FontWeight.w500;
      align = TextAlign.center;
    } else {
      final b = n.rect;
      switch (n.kind) {
        case CanvasKind.section:
          r = Rect.fromLTWH(
            b.left + (n.prefix.isEmpty ? 0 : 22) - pad,
            b.top - 28,
            math.max(160, math.min(b.width, 320)),
            26,
          );
          size = Fs.body;
          align = TextAlign.left;
        case CanvasKind.card:
          final x = b.left + n.cardTitleX;
          r = Rect.fromLTRB(x - pad, b.top + 11, b.right - 8, b.top + 37);
          align = TextAlign.left;
        case CanvasKind.table when row != null:
          final top =
              b.top + CanvasNode.tableHeader + row * CanvasNode.rowHeight;
          if (editingType) {
            r = Rect.fromLTWH(
              b.left + n.tableTypeX - pad,
              top + 2,
              b.width - n.tableTypeX - n.tableFlagsWidth + pad * 2,
              CanvasNode.rowHeight - 4,
            );
            size = Fs.micro;
            mono = true;
            weight = FontWeight.w400;
          } else {
            r = Rect.fromLTWH(
              b.left + 12 - pad,
              top + 2,
              n.tableTypeX - 22 + pad * 2,
              CanvasNode.rowHeight - 4,
            );
            size = Fs.caption;
            weight = FontWeight.w400;
          }
          align = TextAlign.left;
        case CanvasKind.table:
          r = Rect.fromLTRB(
            b.left + 34 - pad,
            b.top + 6,
            b.right - 8,
            b.top + 32,
          );
          size = Fs.small;
          align = TextAlign.left;
        default:
          multiline = true;
          weight = n.textWeight;
          size = n.textSize;
          final inset = n.kind == CanvasKind.diamond ? b.width * .2 : 4.0;
          r = Rect.fromLTRB(
            b.left + inset,
            b.top + 4,
            b.right - inset,
            b.bottom - 4,
          );
      }
    }
    final zoom = view.zoom;
    final at = view.toScreen(r.topLeft);
    final style = TextStyle(
      fontSize: size * zoom,
      fontWeight: weight,
      height: 1.25,
      color: n == null || n.kind == CanvasKind.table ? p.text : canvasInk(p, n),
      fontFamily: mono ? AppTheme.monoFallback.first : _fontFamily,
      fontFamilyFallback: mono ? AppTheme.monoFallback : null,
    );
    final height = math.max(18.0, r.height * zoom);
    // A text box grows while it is written, over what is painted below it.
    final grows = n?.kind == CanvasKind.text;
    return Positioned(
      left: at.dx,
      top: at.dy,
      width: math.max(40, r.width * zoom),
      height: grows ? null : height,
      child: Focus(
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            _finishEdit();
            return KeyEventResult.handled;
          }
          if (row != null &&
              (event.logicalKey == LogicalKeyboardKey.tab ||
                  event.logicalKey == LogicalKeyboardKey.enter)) {
            final next = (row * 2 + (editingType ? 1 : 0) + (shift ? -1 : 1));
            _finishEdit(requestFocus: false);
            final latest = doc.byId[id];
            if (latest != null &&
                next >= 0 &&
                next < latest.columns.length * 2) {
              _startEdit(id, row: next ~/ 2, type: next.isOdd);
            } else if (latest != null &&
                event.logicalKey == LogicalKeyboardKey.enter &&
                !shift) {
              // Enter on the last field starts the next column.
              _addColumn(latest);
            } else {
              focus.requestFocus();
            }
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Container(
          constraints: grows ? BoxConstraints(minHeight: height) : null,
          decoration: BoxDecoration(
            color: row != null || n?.kind == CanvasKind.section || n == null
                ? p.editorBg
                : grows
                ? canvasFill(p, n)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(Rad.sm),
            border: Border.all(color: p.accent, width: 1.5),
          ),
          alignment: multiline ? Alignment.center : Alignment.centerLeft,
          child: Material(
            type: MaterialType.transparency,
            child: TextField(
              contextMenuBuilder: fieldMenu,
              key: const ValueKey('canvas-inline-editor'),
              controller: inline,
              focusNode: inlineFocus,
              minLines: 1,
              maxLines: multiline ? null : 1,
              textAlign: align,
              textAlignVertical: TextAlignVertical.center,
              cursorColor: p.accent,
              cursorWidth: 1.5,
              onSubmitted: multiline ? null : (_) => _finishEdit(),
              style: style,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: (pad - 1.5) * zoom,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
