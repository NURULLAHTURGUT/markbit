part of 'canvas_editor.dart';

extension _CanvasWorkspace on _CanvasEditorState {
  bool get _vertical => area.width >= 680 && area.height >= 610;
  bool get _hasSelection =>
      controller.selection.isNotEmpty || controller.edgeId != null;
  bool get _showInspector =>
      writable &&
      _hasSelection &&
      inspectorOpen &&
      !finding &&
      !(area.width < 850 && (outlineOpen || libraryOpen));
  double get _leftInset => _vertical && !zen ? 54 : 0;

  /// Fit, insert, and navigate relative to the space left for the drawing.
  Rect get _usableArea {
    final all = _fitArea;
    final panel = _showInspector && area.width >= 650 ? 266.0 : 0.0;
    return Rect.fromLTWH(
      all.left,
      all.top,
      math.max(1, all.width - panel),
      all.height,
    );
  }

  /// The same with the space under the properties panel: opening it must not
  /// make the board smaller.
  Rect get _fitArea {
    final left =
        _leftInset +
        ((libraryOpen || outlineOpen) && area.width >= 650 ? 266 : 0);
    final top = (zen || _vertical ? 0.0 : 54.0) + (finding ? 54 : 0);
    return Rect.fromLTWH(
      left,
      top,
      math.max(1, area.width - left),
      math.max(1, area.height - top - (zen ? 0 : 54)),
    );
  }

  /// Whether the view still is what a fit made it, so that it adapts to the
  /// window; panning and zooming end that.
  bool get _followsWindow =>
      zen ? identical(view, _fitView) : controller.fittedToContent;

  void _refit() {
    // A fit that is still running aims at the new size by itself.
    if (!_followsWindow || _animation.isAnimating) return;
    _fit(
      animate: false,
      around: zen ? _fitAround : null,
      beside: _fitBeside && _showInspector,
    );
    if (_showInspector) _uncover();
  }

  Rect? get _selectionBounds {
    final edge = controller.selectedEdge;
    if (edge != null) return edgeGeometry(doc, edge)?.path.getBounds();
    final nodes = controller.selectedNodes;
    return nodes.isEmpty
        ? null
        : nodes.map((n) => n.rect).reduce((a, b) => a.expandToInclude(b));
  }

  /// Moves the view sideways, only as far as needed, when a panel covers the
  /// selection: the properties on the right or the outline on the left.
  void _uncover({bool left = false}) {
    final world = _selectionBounds;
    if (world == null || area.width < 650) return;
    final low = view.toScreen(world.topLeft).dx;
    final high = view.toScreen(world.bottomRight).dx;
    final free = _usableArea.deflate(Sp.lg);
    final double dx;
    if (left) {
      if (low >= free.left) return;
      dx = math.min(free.left - low, math.max(0, free.right - high));
    } else {
      if (high <= free.right) return;
      dx = math.max(free.right - high, math.min(0, free.left - low));
    }
    if (dx.abs() < .5) return;
    final pushed = _pushed;
    final before = pushed != null && identical(view, pushed.$2)
        ? pushed.$1
        : view;
    _slide(view.offset + Offset(dx, 0), () {
      if (!left) _pushed = (before, view);
    });
  }

  void _selected() {
    if (_described == _toneKey) return;
    _described = _toneKey;
    if (_showInspector) _uncoverSoon();
  }

  /// Uncovers a clicked item, but not under the second click of a double
  /// click.
  void _uncoverSoon() {
    _uncovering?.cancel();
    _uncovering = Timer(const Duration(milliseconds: 360), () {
      if (mounted && drag == null && editing == null && _showInspector) {
        _uncover();
      }
    });
  }

  Future<void> _slide(Offset offset, VoidCallback done) async {
    _stopAnimation();
    final begin = view, fitted = controller.fittedToContent;
    void show(double t) => controller.view(
      CanvasViewport(
        offset: Offset.lerp(begin.offset, offset, t)!,
        zoom: begin.zoom,
      ),
      fitted: fitted,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      show(1);
      done();
    } else if (await _animate(show) && mounted) {
      done();
    }
  }

  /// Puts the view back once the properties no longer push it aside.
  void _closeInspector() {
    refresh(() => inspectorOpen = false);
    _uncovering?.cancel();
    final pushed = _pushed;
    _pushed = null;
    if (controller.fittedToContent) {
      if (pushed != null || _fitBeside) _fit();
    } else if (pushed != null && identical(view, pushed.$2)) {
      _slide(pushed.$1.offset, () {});
    }
  }

  void _toggleMinimap() {
    refresh(() => minimap = !minimap);
    if (minimap && inspectorOpen) _closeInspector();
  }

  void _openLinkedNote(CanvasNode node) {
    if (node.heading.isNotEmpty && widget.onOpenHeading != null) {
      widget.onOpenHeading!(node.noteId, node.heading);
    } else {
      widget.onOpenNote?.call(node.noteId);
    }
  }

  Future<void> _chooseHeading(CanvasNode node) async {
    final original = controller;
    final heading = await widget.onPickHeading?.call(node);
    if (!mounted ||
        controller != original ||
        !writable ||
        doc.byId[node.id] != node ||
        heading == null ||
        heading == node.heading) {
      return;
    }
    controller.updateNode(node.copyWith(heading: heading));
    focus.requestFocus();
  }

  List<CanvasNode> get _sections =>
      doc.nodes.where((n) => n.kind == CanvasKind.section).toList()
        ..sort((a, b) {
          final dy = a.rect.top.compareTo(b.rect.top);
          return dy != 0 ? dy : a.rect.left.compareTo(b.rect.left);
        });

  void _stepSection(int delta) {
    final sections = _sections;
    if (sections.isEmpty) return;
    final current = sections.indexWhere((s) => s.id == presenting);
    final next =
        sections[current < 0
            ? (delta > 0 ? 0 : sections.length - 1)
            : (current + delta) % sections.length];
    refresh(() => presenting = next.id);
    focus.requestFocus();
    _fit(around: next.rect.inflate(20));
  }

  Widget _sectionControls() {
    final sections = _sections;
    if (sections.isEmpty) return const SizedBox.shrink();
    final i = sections.indexWhere((n) => n.id == presenting);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconButton(
          icon: LucideIcons.chevronLeft,
          tooltip: context.tr('Previous'),
          boxSize: 30,
          onPressed: () => _stepSection(-1),
        ),
        Text(
          i < 0 ? context.tr('All') : '${i + 1} / ${sections.length}',
          style: TextStyle(
            color: context.palette.textMuted,
            fontSize: Fs.caption,
          ),
        ),
        AppIconButton(
          icon: LucideIcons.chevronRight,
          tooltip: context.tr('Next'),
          boxSize: 30,
          onPressed: () => _stepSection(1),
        ),
        AppIconButton(
          icon: LucideIcons.scan,
          tooltip: context.tr('Zoom to fit'),
          boxSize: 30,
          onPressed: () => _fit(),
        ),
      ],
    );
  }

  void _toggleZen() {
    if (widget.readOnly) return;
    _flushInline();
    _stopAnimation();
    if (drag != null) _cancel();
    if (!zen) controller.enterFocus();
    controller.select();
    refresh(() {
      presenting = null;
      zen = !zen;
      libraryOpen = outlineOpen = finding = inspectorOpen = false;
    });
    _choose(zen ? _Tool.hand : _Tool.select);
    widget.onFocusMode?.call(zen);
    if (zen) {
      _fit();
    } else {
      controller.exitFocus();
    }
  }

  void _toggleOutline() {
    _choose(_Tool.select);
    refresh(() {
      outlineOpen = !outlineOpen;
      libraryOpen = finding = false;
      if (area.width < 850) inspectorOpen = false;
    });
    if (!controller.fittedToContent &&
        outlineOpen &&
        controller.selection.isNotEmpty) {
      _uncover(left: true);
    }
  }

  void _toggleInspector() {
    if (inspectorOpen && _showInspector) {
      _closeInspector();
      return;
    }
    refresh(() {
      inspectorOpen = true;
      minimap = finding = false;
      if (area.width < 850) outlineOpen = libraryOpen = false;
    });
    _uncover();
  }

  void _dropNotes(List<String> ids, Offset local) {
    if (!writable) return;
    final center = view.toWorld(local);
    final added = <CanvasNode>[];
    for (final id in ids.toSet()) {
      final note = widget.noteCardContent?.call(id);
      if (note == null) continue;
      final at =
          center +
          Offset(264.0 * (added.length % 3), 148.0 * (added.length ~/ 3));
      added.add(
        CanvasNode(
          kind: CanvasKind.noteCard,
          noteId: id,
          title: note.title,
          icon: 'note',
          parent: controller.parentAt(at),
          rect: Rect.fromCenter(center: at, width: 244, height: 126),
        ),
      );
    }
    if (added.isEmpty) return;
    _choose(_Tool.select);
    controller.commit(doc.copyWith(nodes: [...doc.nodes, ...added]));
    controller.select(ids: {for (final n in added) n.id});
    if (added.length > 1) _fit(selection: true);
  }

  bool _canConvert(CanvasNode n) =>
      writable &&
      widget.onCreateNote != null &&
      !n.locked &&
      (n.kind == CanvasKind.card ||
          n.kind == CanvasKind.sticky ||
          n.kind == CanvasKind.text) &&
      [n.title, n.description, n.footer].any((v) => v.trim().isNotEmpty);

  Future<void> _convert(CanvasNode node) async {
    if (!_canConvert(node)) return;
    final original = controller;
    final suggested = node.title
        .trim()
        .split('\n')
        .first
        .characters
        .take(80)
        .toString();
    final title = await promptText(
      context,
      title: context.tr('Convert to note'),
      hint: context.tr('Title'),
      initial: suggested,
    );
    if (!mounted ||
        title == null ||
        title.trim().isEmpty ||
        original != controller ||
        doc.byId[node.id] != node ||
        !_canConvert(node)) {
      return;
    }
    final body = [
      if (node.kind != CanvasKind.card || node.title.trim() != title.trim())
        node.title,
      node.description,
      node.footer,
    ].where((s) => s.trim().isNotEmpty).join('\n\n');
    final id = widget.onCreateNote!(title.trim(), body);
    // Keep the node identity, anchors, group and section. Content comes
    // from the note resolver, never from a cached copy in the diagram.
    controller.updateNode(
      CanvasNode(
        id: node.id,
        kind: CanvasKind.noteCard,
        rect: Rect.fromLTWH(
          node.rect.left,
          node.rect.top,
          math.max(200, node.rect.width),
          math.max(100, node.rect.height),
        ),
        title: title.trim(),
        noteId: id,
        icon: 'note',
        style: node.style,
        group: node.group,
        parent: node.parent,
      ),
    );
    showToast(
      context,
      context.tr('Note created'),
      actionLabel: context.tr('Open'),
      onAction: () => widget.onOpenNote?.call(id),
    );
    focus.requestFocus();
  }

  void _startNode(CanvasKind kind, {Offset? local}) {
    _choose(_Tool.select);
    final at = view.toWorld(local ?? _usableArea.center);
    final n = canvasNewNode(kind, at);
    controller.insert(n.copyWith(rect: n.rect.shift(at - n.rect.center)));
    _startEdit(n.id);
  }

  /// Ways to begin on an empty board. They stay until something is on it,
  /// but step back while a drawing tool is in hand.
  Widget _startHere() {
    final free = _usableArea;
    if (area.height < 320 || free.width < 310) return const SizedBox.shrink();
    final p = context.palette;
    final center = free.center;
    final narrow = free.width < 500;
    final drawing = tool != _Tool.select && tool != _Tool.hand;
    Widget option(IconData icon, String label, Color color, VoidCallback run) =>
        AppPressable(
          semanticLabel: context.tr(label),
          onTap: run,
          builder: (context, s) => AnimatedContainer(
            duration: Motion.fast,
            width: narrow ? 91 : 124,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            decoration: BoxDecoration(
              color: s.hovered ? p.menuHover : p.surface,
              borderRadius: BorderRadius.circular(Rad.lg),
              boxShadow: p.shadowXs,
              border: Border.all(
                color: s.hovered || s.focused ? p.accent : p.border,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 9,
              children: [
                Icon(icon, size: 21, color: color),
                Text(
                  context.tr(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        );
    return Positioned(
      key: const ValueKey('canvas-start'),
      left: free.left + 4,
      width: free.width - 8,
      top: center.dy - (area.height >= 450 ? 126 : 20),
      child: IgnorePointer(
        ignoring: drawing,
        child: AnimatedOpacity(
          duration: Motion.fast,
          opacity: drawing ? .3 : 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (area.height >= 450)
                IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: CustomPaint(
                      painter: _CanvasMotif(p),
                      size: const Size(180, 88),
                    ),
                  ),
                ),
              IgnorePointer(
                child: Text(
                  context.tr('Double-click anywhere to write'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 16,
                    letterSpacing: -.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: Sp.xl + Sp.lg),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: narrow ? 6 : 10,
                children: [
                  option(
                    LucideIcons.stickyNote,
                    'Sticky note',
                    p.warning,
                    () => _startNode(CanvasKind.sticky),
                  ),
                  if (widget.onPickNote != null)
                    option(
                      LucideIcons.filePlus,
                      'Insert note',
                      p.accentText,
                      _insertNoteCard,
                    ),
                  Builder(
                    builder: (anchor) => option(
                      LucideIcons.layoutTemplate,
                      'Templates',
                      p.synType,
                      () => _openMenu([
                        for (final t in CanvasTemplate.values.skip(1))
                          _MenuItem(t.label, LucideIcons.shapes),
                      ], anchor: anchor),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Row by row from left to right. Items next to each other are one row even
  /// when their tops differ a little.
  List<CanvasNode> _readingOrder(Iterable<CanvasNode> nodes) {
    int by(double a, double b, double c, double d) =>
        a == b ? c.compareTo(d) : a.compareTo(b);
    final rows = <List<CanvasNode>>[];
    for (final n in [
      ...nodes,
    ]..sort((a, b) => by(a.rect.top, b.rect.top, a.rect.left, b.rect.left))) {
      if (rows.isNotEmpty && n.rect.top < rows.last.first.rect.center.dy) {
        rows.last.add(n);
      } else {
        rows.add([n]);
      }
    }
    return [
      for (final row in rows)
        ...row..sort(
          (a, b) => by(a.rect.left, b.rect.left, a.rect.top, b.rect.top),
        ),
    ];
  }

  /// The board as a list with sections first and their items under them.
  List<({CanvasNode node, int depth, int items})> _outlineRows(
    CanvasDocument scene,
  ) {
    String? parentOf(CanvasNode n) {
      // Sections that lie in each other (a damaged file) go to the top.
      final above = {n.id};
      for (var s = scene.byId[n.parent]; s != null; s = scene.byId[s.parent]) {
        if (!above.add(s.id)) return null;
      }
      return scene.byId[n.parent]?.id;
    }

    final inside = <String?, List<CanvasNode>>{};
    for (final n in scene.nodes) {
      (inside[parentOf(n)] ??= []).add(n);
    }
    final rows = <({CanvasNode node, int depth, int items})>[];
    void add(String? parent, int depth) {
      final nodes = inside[parent] ?? const <CanvasNode>[];
      bool section(CanvasNode n) => n.kind == CanvasKind.section;
      for (final n in [
        ..._readingOrder(nodes.where(section)),
        ..._readingOrder(nodes.where((n) => !section(n))),
      ]) {
        rows.add((node: n, depth: depth, items: inside[n.id]?.length ?? 0));
        if (!_closedSections.contains(n.id)) add(n.id, depth + 1);
      }
    }

    add(null, 0);
    return rows;
  }

  Widget _outlineRow(CanvasNode n, int depth, int items) {
    final p = context.palette;
    final selected = controller.selection.contains(n.id);
    final closed = _closedSections.contains(n.id);
    final label = n.title.trim().isEmpty
        ? context.tr(n.kind.label)
        : n.title.trim();
    final color = n.kind.isLine
        ? n.style.stroke
        : n.style.fill == CanvasTone.none
        ? n.style.stroke
        : n.style.fill;
    return AppPressable(
      key: ValueKey('outline-${n.id}'),
      selected: selected,
      semanticLabel: label,
      onTap: () {
        _choose(_Tool.select);
        if (area.width < 650) refresh(() => outlineOpen = false);
        controller.select(ids: controller.groupOf(n));
        _fit(around: n.rect);
      },
      builder: (context, s) => Container(
        height: Density.row,
        padding: const EdgeInsets.only(left: 2, right: Sp.sm),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Rad.md),
          color: selected
              ? p.ghostBg
              : s.hovered || s.focused
              ? p.hover
              : null,
        ),
        child: Row(
          children: [
            // One line for every section the item lies in.
            for (var i = 0; i < depth; i++)
              Container(
                width: 14,
                margin: const EdgeInsets.only(left: 9),
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: p.border)),
                ),
              ),
            if (items > 0)
              AppPressable(
                key: ValueKey('outline-toggle-${n.id}'),
                semanticLabel: context.tr(closed ? 'Expand' : 'Collapse'),
                onTap: () => refresh(
                  () => closed
                      ? _closedSections.remove(n.id)
                      : _closedSections.add(n.id),
                ),
                pressScale: 1,
                builder: (context, s) => SizedBox(
                  width: 20,
                  height: Density.row,
                  child: AnimatedRotation(
                    turns: closed ? -.25 : 0,
                    duration: Motion.fast,
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 14,
                      color: s.hovered || s.focused ? p.text : p.textMuted,
                    ),
                  ),
                ),
              )
            else if (depth == 0)
              const SizedBox(width: 20),
            SizedBox(
              width: 16,
              child: Center(
                child: canvasKindGlyph(
                  n.kind,
                  size: 15,
                  color: color.index <= CanvasTone.neutral.index
                      ? p.textMuted
                      : canvasTone(p, color),
                ),
              ),
            ),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: Text(
                label.replaceAll('\n', ' '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Fs.small,
                  fontWeight: n.kind == CanvasKind.section
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: selected ? p.ghostFg : p.text,
                ),
              ),
            ),
            if (n.locked)
              Padding(
                padding: const EdgeInsets.only(left: Sp.xs),
                child: Icon(LucideIcons.lock, size: 13, color: p.textMuted),
              ),
            if (items > 0)
              Padding(
                padding: const EdgeInsets.only(left: Sp.sm),
                child: Text(
                  '$items',
                  style: TextStyle(
                    fontSize: Fs.caption,
                    color: p.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _outline(CanvasDocument scene) {
    final p = context.palette;
    final rows = _outlineRows(scene);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('Canvas outline'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              AppIconButton(
                icon: LucideIcons.search,
                tooltip: context.tr('Find on canvas'),
                onPressed: _openFind,
              ),
              AppIconButton(
                icon: LucideIcons.x,
                tooltip: context.tr('Close'),
                onPressed: _toggleOutline,
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Sp.xl),
                    child: Text(
                      context.tr('Items you add to the canvas appear here.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(6),
                  itemCount: rows.length,
                  itemBuilder: (context, i) =>
                      _outlineRow(rows[i].node, rows[i].depth, rows[i].items),
                ),
        ),
      ],
    );
  }

  List<Widget> _bottomControls() => [
    if (writable && area.width >= 330)
      Positioned(
        left: Sp.md,
        bottom: Sp.md,
        child: _panel(
          Padding(
            padding: const EdgeInsets.all(Sp.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconButton(
                  icon: LucideIcons.undo2,
                  tooltip: context.tr('Undo'),
                  onPressed: controller.canUndo ? controller.undo : null,
                ),
                AppIconButton(
                  icon: LucideIcons.redo2,
                  tooltip: context.tr('Redo'),
                  onPressed: controller.canRedo ? controller.redo : null,
                ),
                if (area.width > 475) ...[
                  SizedBox(
                    height: 16,
                    child: VerticalDivider(
                      width: 12,
                      color: context.palette.border,
                    ),
                  ),
                  AppIconButton(
                    icon: LucideIcons.magnet,
                    tooltip: context.tr('Snap to grid'),
                    active: doc.snapToGrid,
                    onPressed: () => _action('Snap to grid'),
                  ),
                  AppIconButton(
                    icon: LucideIcons.wandSparkles,
                    tooltip: context.tr('Auto layout'),
                    onPressed: doc.nodes.length > 1 ? _layout : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    Positioned(right: Sp.md, bottom: Sp.md, child: _zoomBar()),
  ];

  Widget? _selectionBar() {
    if (!writable ||
        !_hasSelection ||
        drag != null ||
        tool != _Tool.select ||
        finding ||
        flyout != null ||
        editing != null ||
        _showInspector ||
        area.height < 250 ||
        (area.width < 650 && (libraryOpen || outlineOpen))) {
      return null;
    }
    final node = controller.selectedNode;
    final edge = controller.selectedEdge;
    final nodes = controller.selection
        .map((id) => doc.byId[id])
        .nonNulls
        .toList();
    final locked = nodes.isNotEmpty && nodes.every((n) => n.locked);
    final geometry = edge == null ? null : edgeGeometry(doc, edge);
    if (nodes.isEmpty && geometry == null) return null;
    final world = geometry != null
        ? Rect.fromCenter(center: geometry.midpoint, width: 30, height: 20)
        : nodes.map((n) => n.rect).reduce((a, b) => a.expandToInclude(b));
    final r = Rect.fromPoints(
      view.toScreen(world.topLeft),
      view.toScreen(world.bottomRight),
    );
    final safe = _usableArea.deflate(8);
    if (!r.overlaps(safe) || safe.width < 180) return null;
    final above = r.top - 82, below = r.bottom + 42;
    final y = above >= safe.top
        ? above
        : below + 38 <= safe.bottom
        ? below
        : safe.top;
    final note = node?.kind == CanvasKind.noteCard;
    final grouped = controller.isGrouped;
    final colors = nodes.any((n) => n.kind != CanvasKind.image) || edge != null;
    final toning = !locked && colors && _toning == _toneKey;
    Widget action(IconData icon, String label, VoidCallback run) =>
        AppIconButton(
          icon: icon,
          tooltip: context.tr(label),
          onPressed: run,
          boxSize: 30,
        );
    final buttons = <Widget>[
      if (toning) ...[
        action(
          LucideIcons.chevronLeft,
          'Back',
          () => refresh(() => _toning = null),
        ),
        const SizedBox(width: Sp.xs),
        CanvasTones(
          key: const ValueKey('canvas-colours'),
          selected: controller.tone,
          none: edge == null && nodes.any((n) => !n.kind.isLine),
          ink: edge == null && nodes.every((n) => n.kind.isLine),
          onPick: (tone) {
            controller.recolor(tone);
            focus.requestFocus();
          },
        ),
        const SizedBox(width: Sp.xs),
      ] else if (note && widget.onOpenNote != null)
        action(
          LucideIcons.externalLink,
          'Open note',
          () => _openLinkedNote(node!),
        )
      else if (!locked &&
          (node != null &&
                  ![
                    CanvasKind.image,
                    CanvasKind.line,
                    CanvasKind.pen,
                  ].contains(node.kind) ||
              edge != null))
        action(
          LucideIcons.pencil,
          'Edit',
          () => _startEdit(node?.id ?? edge!.id),
        ),
      if (!toning) ...[
        if (note && widget.onPreview != null)
          action(LucideIcons.eye, 'Preview', () => widget.onPreview!(node!)),
        if (note && !locked && widget.onPickHeading != null)
          action(
            LucideIcons.heading,
            'Show section',
            () => _chooseHeading(node!),
          ),
        if (node != null && _canConvert(node))
          action(LucideIcons.filePlus, 'Convert to note', () => _convert(node)),
        if (nodes.length > 1 && !locked)
          action(
            grouped ? LucideIcons.ungroup : LucideIcons.group,
            grouped ? 'Ungroup' : 'Group',
            () => controller.group(!grouped),
          ),
        if (nodes.length > 1 && !locked)
          Builder(
            builder: (anchor) => action(
              LucideIcons.alignHorizontalJustifyStart,
              'Align and distribute',
              () => _openMenu([
                for (final (i, label) in canvasAlignLabels.indexed)
                  if (i < 6 || nodes.length >= 3)
                    _MenuItem(label, _alignIcons[i]),
              ], anchor: anchor),
            ),
          ),
        if (!locked && colors)
          action(
            LucideIcons.palette,
            'Colour',
            () => refresh(() => _toning = _toneKey),
          ),
        if (!locked)
          action(
            LucideIcons.slidersHorizontal,
            'Show properties',
            _toggleInspector,
          ),
        if (edge == null)
          action(
            locked ? LucideIcons.lockOpen : LucideIcons.lock,
            locked ? 'Unlock' : 'Lock',
            controller.lock,
          ),
        if (edge == null)
          action(LucideIcons.copyPlus, 'Duplicate', controller.duplicate),
        if (!locked) action(LucideIcons.trash2, 'Delete', controller.delete),
      ],
    ];
    final width = math.min(
      safe.width,
      toning
          ? 30 + Sp.xs * 2 + CanvasTones.width + 10
          : buttons.length * 30.0 + 8,
    );
    return Positioned(
      left: (r.center.dx - width / 2).clamp(safe.left, safe.right - width),
      top: y,
      width: width,
      child: _panel(
        Padding(
          key: const ValueKey('canvas-selection-actions'),
          padding: const EdgeInsets.all(4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
          ),
        ),
      ),
    );
  }

  /// Another selection starts with the usual actions again.
  String get _toneKey =>
      controller.edgeId ?? (controller.selection.toList()..sort()).join(' ');
}

class _CanvasMotif extends CustomPainter {
  const _CanvasMotif(this.palette);
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final line = Paint()
      ..color = p.textMuted.withValues(alpha: .6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawPath(
      Path()
        ..moveTo(36, 45)
        ..cubicTo(66, 45, 56, 26, 86, 26)
        ..moveTo(101, 25)
        ..cubicTo(131, 25, 112, 65, 144, 65),
      line,
    );
    void card(Offset center, double angle, Color tone, Size size) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: size.width,
        height: size.height,
      );
      final r = RRect.fromRectAndRadius(rect, const Radius.circular(7));
      canvas.drawRRect(
        r.shift(const Offset(0, 3)),
        Paint()..color = p.text.withValues(alpha: .05),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..color = Color.alphaBlend(tone.withValues(alpha: .14), p.surface),
      );
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = tone.withValues(alpha: .65)
          ..strokeWidth = 1.25,
      );
      final ink = Paint()
        ..strokeCap = StrokeCap.round
        ..color = tone.withValues(alpha: .75)
        ..strokeWidth = 2.5;
      for (final (i, k) in [1.0, .62, .8].indexed) {
        final start = rect.topLeft + Offset(8, 10.0 + i * 6);
        canvas.drawLine(start, start + Offset((size.width - 16) * k, 0), ink);
      }
      canvas.restore();
    }

    card(const Offset(25, 50), -.13, p.warning, const Size(42, 42));
    card(const Offset(90, 24), .04, p.accent, const Size(53, 36));
    card(const Offset(154, 62), .13, p.synType, const Size(42, 41));
  }

  @override
  bool shouldRepaint(_CanvasMotif oldDelegate) =>
      oldDelegate.palette != palette;
}
