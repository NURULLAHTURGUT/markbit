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
    final left =
        _leftInset +
        ((libraryOpen || outlineOpen) && area.width >= 650 ? 266 : 0);
    final right = _showInspector && area.width >= 650 ? 266.0 : 0.0;
    final top = (zen || _vertical ? 0.0 : 54.0) + (finding ? 54 : 0);
    return Rect.fromLTWH(
      left,
      top,
      math.max(1, area.width - left - right),
      math.max(1, area.height - top - (zen ? 0 : 54)),
    );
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
        area.width >= 650 &&
        controller.selection.isNotEmpty) {
      final r = controller.selectedDocument.bounds;
      if (view.toScreen(r.topLeft).dx < _usableArea.left + 12) _fit(around: r);
    }
  }

  void _toggleInspector() {
    refresh(() {
      inspectorOpen = !inspectorOpen;
      if (inspectorOpen) {
        minimap = finding = false;
        if (area.width < 850) outlineOpen = libraryOpen = false;
      }
    });
    if (!controller.fittedToContent && _showInspector && area.width >= 650) {
      final r = controller.selectedDocument.bounds;
      if (view.toScreen(r.bottomRight).dx > _usableArea.right - 12) {
        _fit(around: r);
      }
    }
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

  Widget _startHere() {
    if (area.height < 320 || area.width < 310) return const SizedBox.shrink();
    final p = context.palette;
    final center = _usableArea.center;
    Widget option(IconData icon, String label, Color color, VoidCallback run) =>
        AppPressable(
          semanticLabel: context.tr(label),
          onTap: run,
          builder: (context, s) => AnimatedContainer(
            duration: Motion.fast,
            width: area.width < 500 ? 91 : 124,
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
      left: _leftInset + 4,
      right: 4,
      top: center.dy - (area.height >= 450 ? 126 : 20),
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
            spacing: area.width < 500 ? 6 : 10,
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
    );
  }

  Widget _outline(CanvasDocument scene) {
    final p = context.palette;
    final nodes = [...scene.nodes]
      ..sort((a, b) {
        if ((a.kind == CanvasKind.section) != (b.kind == CanvasKind.section)) {
          return a.kind == CanvasKind.section ? -1 : 1;
        }
        final dy = a.rect.top.compareTo(b.rect.top);
        return dy == 0 ? a.rect.left.compareTo(b.rect.left) : dy;
      });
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
          child: nodes.isEmpty
              ? Center(child: Text(context.tr('{n} items', {'n': 0})))
              : ListView.builder(
                  padding: const EdgeInsets.all(6),
                  itemCount: nodes.length,
                  itemBuilder: (context, i) {
                    final n = nodes[i], parent = scene.byId[n.parent];
                    final selected = controller.selection.contains(n.id);
                    final label = n.title.trim().isEmpty
                        ? context.tr(n.kind.label)
                        : n.title.trim();
                    return AppPressable(
                      key: ValueKey('outline-${n.id}'),
                      selected: selected,
                      semanticLabel: label,
                      onTap: () {
                        _choose(_Tool.select);
                        if (area.width < 650) {
                          refresh(() => outlineOpen = false);
                        }
                        controller.select(ids: controller.groupOf(n));
                        _fit(around: n.rect);
                      },
                      builder: (context, s) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Rad.md),
                          color: selected
                              ? p.ghostBg
                              : s.hovered || s.focused
                              ? p.hover
                              : null,
                        ),
                        child: Row(
                          spacing: 9,
                          children: [
                            Icon(
                              canvasKindIcons[n.kind] ?? LucideIcons.box,
                              size: 16,
                              color: n.style.fill == CanvasTone.none
                                  ? p.textMuted
                                  : canvasTone(p, n.style.fill),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: Fs.small,
                                      fontWeight: n.kind == CanvasKind.section
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: selected ? p.ghostFg : p.text,
                                    ),
                                  ),
                                  if (parent != null && parent.title.isNotEmpty)
                                    Text(
                                      parent.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: Fs.caption,
                                        color: p.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (n.locked)
                              Icon(
                                LucideIcons.lock,
                                size: 13,
                                color: p.textMuted,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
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
                    icon: LucideIcons.grid3x3,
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
    final grouped =
        nodes.isNotEmpty &&
        nodes.first.group != null &&
        nodes.every((n) => n.group == nodes.first.group);
    final colors =
        nodes.isNotEmpty &&
            nodes.any(
              (n) => n.kind != CanvasKind.image && n.kind != CanvasKind.text,
            ) ||
        edge != null;
    Widget action(IconData icon, String label, VoidCallback run) =>
        AppIconButton(
          icon: icon,
          tooltip: context.tr(label),
          onPressed: run,
          boxSize: 30,
        );
    final buttons = <Widget>[
      if (note && widget.onOpenNote != null)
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
        Builder(
          builder: (anchor) =>
              action(LucideIcons.palette, 'Colour', () => _chooseTone(anchor)),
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
    ];
    final width = math.min(safe.width, buttons.length * 30.0 + 8);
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

  Future<void> _chooseTone(BuildContext anchor) async {
    final p = context.palette;
    final box = anchor.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(
      box.size.bottomLeft(Offset.zero),
      ancestor: overlay,
    );
    final tone = await showMenu<CanvasTone>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        for (final t in CanvasTone.values)
          if (t != CanvasTone.none || controller.selectedEdge == null)
            AppMenuItem(
              value: t,
              height: 32,
              child: Row(
                spacing: 10,
                children: [
                  Icon(
                    t == CanvasTone.none ? LucideIcons.ban : LucideIcons.circle,
                    size: 16,
                    color: t == CanvasTone.none
                        ? p.textMuted
                        : canvasTone(p, t),
                  ),
                  Text(context.tr(canvasToneLabels[t.index])),
                ],
              ),
            ),
      ],
    );
    if (!mounted || !writable || tone == null) return;
    controller.recolor(tone);
    focus.requestFocus();
  }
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
