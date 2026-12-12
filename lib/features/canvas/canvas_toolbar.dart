part of 'canvas_editor.dart';

const _alignIcons = [
  LucideIcons.alignHorizontalJustifyStart,
  LucideIcons.alignHorizontalJustifyCenter,
  LucideIcons.alignHorizontalJustifyEnd,
  LucideIcons.alignVerticalJustifyStart,
  LucideIcons.alignVerticalJustifyCenter,
  LucideIcons.alignVerticalJustifyEnd,
  LucideIcons.alignHorizontalSpaceBetween,
  LucideIcons.alignVerticalSpaceBetween,
];

/// A row in a canvas menu: icon, label, optional shortcut and check mark.
class _MenuItem {
  const _MenuItem(
    this.action,
    this.icon, {
    this.shortcut,
    this.enabled = true,
    this.checked,
    this.danger = false,
  });
  final String action;
  final IconData icon;
  final String? shortcut;
  final bool enabled, danger;
  final bool? checked;
}

extension _CanvasToolbar on _CanvasEditorState {
  _Preset? get _activePreset {
    final family = _familyOf(tool);
    final preset = family == null ? null : _presetById[presetOf[family]];
    return preset?.tool == tool ? preset : null;
  }

  _Preset get _connectorPreset =>
      _presetById[presetOf[_Family.connector]] ?? _presetById['arrow']!;

  void _pickPreset(_Preset preset) {
    refresh(() => flyout = null);
    if (preset.run != null) {
      if (writable) preset.run!(this);
      return;
    }
    presetOf[preset.family] = preset.id;
    _choose(preset.tool);
  }

  List<PopupMenuEntry<String>> _menuEntries(List<_MenuItem?> items) {
    final p = context.palette;
    final out = <PopupMenuEntry<String>>[];
    for (final item in items) {
      if (item == null) {
        if (out.isNotEmpty && out.last is! PopupMenuDivider) {
          out.add(const PopupMenuDivider(height: 9));
        }
        continue;
      }
      final color = item.danger ? p.errorFg : p.text;
      out.add(
        AppMenuItem<String>(
          value: item.action,
          enabled: item.enabled,
          height: 32,
          mouseCursor: WidgetStateMouseCursor.clickable,
          child: Row(
            children: [
              Icon(
                item.icon,
                size: 15,
                color: item.enabled
                    ? (item.danger ? p.errorFg : p.textMuted)
                    : p.textFaint,
              ),
              const SizedBox(width: Sp.sm + 2),
              Expanded(
                child: Text(
                  context.tr(item.action),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: Fs.small,
                    color: item.enabled ? color : p.textFaint,
                  ),
                ),
              ),
              if (item.checked == true)
                Padding(
                  padding: const EdgeInsets.only(left: Sp.sm),
                  child: Icon(LucideIcons.check, size: 14, color: p.accent),
                ),
              if (item.shortcut case final key?)
                Padding(
                  padding: const EdgeInsets.only(left: Sp.md),
                  child: Text(
                    key,
                    style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (out.isNotEmpty && out.last is PopupMenuDivider) out.removeLast();
    return out;
  }

  /// Opens a canvas menu under [anchor] (or at [global]).
  Future<void> _openMenu(
    List<_MenuItem?> items, {
    BuildContext? anchor,
    Offset? global,
  }) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    Rect at;
    if (anchor?.findRenderObject() case final RenderBox box?) {
      final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
      at = Rect.fromLTWH(
        topLeft.dx,
        topLeft.dy + box.size.height + 4,
        box.size.width,
        0,
      );
    } else {
      at = overlay.globalToLocal(global ?? Offset.zero) & Size.zero;
    }
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at, Offset.zero & overlay.size),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      items: _menuEntries(items),
    );
    if (action != null && mounted) _action(action);
  }

  List<_MenuItem?> get _canvasMenu => [
    const _MenuItem('Find on canvas', LucideIcons.search, shortcut: 'Ctrl+F'),
    if (widget.onGraph != null)
      const _MenuItem('Show in link graph', LucideIcons.waypoints),
    if (!widget.readOnly)
      _MenuItem(
        zen ? 'Exit focus mode' : 'Focus mode',
        zen ? LucideIcons.minimize : LucideIcons.maximize,
        shortcut: 'Shift+F',
      ),
    if (!zen) ...[
      _MenuItem('Show grid', LucideIcons.grid3x3, checked: showGrid),
      _MenuItem('Minimap', LucideIcons.map, checked: minimap),
      if (widget.onAi != null) const _MenuItem('AI assistant', MarkbitIcons.ai),
      if (widget.onShare != null)
        const _MenuItem('Export and share', LucideIcons.share),
    ],
    null,
    _MenuItem(
      'Snap to grid',
      LucideIcons.grid3x3,
      checked: doc.snapToGrid,
      enabled: writable,
    ),
    _MenuItem('Auto layout', LucideIcons.wandSparkles, enabled: writable),
    null,
    _MenuItem('Import SQL…', LucideIcons.fileInput, enabled: writable),
    const _MenuItem('Export SQL…', LucideIcons.fileOutput),
    null,
    const _MenuItem('Export PNG', LucideIcons.image),
    const _MenuItem('Export transparent PNG', LucideIcons.imageOff),
    const _MenuItem('Export SVG', LucideIcons.fileCode2),
    const _MenuItem('Copy as PNG', LucideIcons.clipboardCopy),
    null,
    const _MenuItem('Keyboard shortcuts', LucideIcons.keyboard, shortcut: '?'),
  ];

  List<_MenuItem?> get _zoomMenu => [
    const _MenuItem('Zoom to fit', LucideIcons.scan, shortcut: 'Shift+1'),
    _MenuItem(
      'Zoom to selection',
      LucideIcons.scanSearch,
      shortcut: 'Shift+2',
      enabled: controller.selection.isNotEmpty,
    ),
    null,
    const _MenuItem('50%', LucideIcons.zoomOut),
    const _MenuItem('100%', LucideIcons.search, shortcut: 'Ctrl+0'),
    const _MenuItem('200%', LucideIcons.zoomIn),
  ];

  Widget _toolbar() {
    final p = context.palette;
    Widget divider() => Container(
      width: _vertical ? 20 : 1,
      height: _vertical ? 1 : 20,
      margin: _vertical
          ? const EdgeInsets.symmetric(vertical: Sp.xs)
          : const EdgeInsets.symmetric(horizontal: Sp.xs + 2),
      color: p.separator,
    );
    Widget single(_Tool t) => _ToolButton(
      key: ValueKey('canvas-tool-${t.name}'),
      icon: t.icon,
      label: context.tr(t.label),
      shortcut: t.key,
      active: tool == t || t == _Tool.library && libraryOpen,
      onTap: () => _tapTool(t),
    );
    final children = writable
        ? [
            single(_Tool.select),
            single(_Tool.hand),
            divider(),
            _familyButton(_Family.shape),
            _familyButton(_Family.card),
            _familyButton(_Family.sticky),
            _familyButton(_Family.text),
            divider(),
            _familyButton(_Family.connector),
            single(_Tool.pen),
            divider(),
            _familyButton(_Family.section),
            _familyButton(_Family.database),
            divider(),
            single(_Tool.library),
            single(_Tool.image),
            if (widget.onPickNote != null)
              _ToolButton(
                key: const ValueKey('canvas-tool-insert-note'),
                icon: LucideIcons.filePlus,
                label: context.tr('Insert note'),
                onTap: _insertNoteCard,
              ),
          ]
        : [single(_Tool.select), single(_Tool.hand)];
    return _panel(
      Padding(
        padding: const EdgeInsets.all(Sp.xs),
        child: SingleChildScrollView(
          scrollDirection: _vertical ? Axis.vertical : Axis.horizontal,
          child: Flex(
            direction: _vertical ? Axis.vertical : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: children,
          ),
        ),
      ),
      radius: Rad.lg + 2,
    );
  }

  /// One button per family: a click picks the family's current variant and
  /// opens the tray of variants below it; a second click puts the tool down
  /// and closes the tray.
  Widget _familyButton(_Family family) {
    final current = _presetById[presetOf[family]]!;
    final active = _familyOf(tool) == family;
    final open = flyout == family;
    void tap() {
      if (open) {
        // A quick second click locks the tool, like on the other tools;
        // a slower one puts it down.
        final quick =
            current.run == null &&
            tool == current.tool &&
            lastToolTap != null &&
            DateTime.now().difference(lastToolTap!) <
                const Duration(milliseconds: 320);
        lastToolTap = null;
        if (quick) {
          _choose(current.tool, lock: !toolLocked);
        } else if (active) {
          _choose(_Tool.select);
        } else {
          refresh(() => flyout = null);
        }
        return;
      }
      if (active) {
        lastToolTap = null;
        _choose(_Tool.select);
        return;
      }
      if (current.run == null) _tapTool(current.tool);
      refresh(() => flyout = family);
    }

    return KeyedSubtree(
      key: ValueKey('canvas-family-${family.name}'),
      child: _ToolButton(
        key: ValueKey('canvas-tool-${current.tool.name}'),
        icon: current.icon,
        label: context.tr(current.label),
        shortcut: current.tool.key,
        active: active,
        open: open,
        variants: true,
        locked: active && toolLocked,
        onTap: tap,
        onMenu: () => refresh(() => flyout = open ? null : family),
      ),
    );
  }

  /// The variants of the open family, under its toolbar button.
  Widget? _flyoutPanel() {
    final family = flyout;
    if (family == null) return null;
    final p = context.palette;
    final presets = _family(family);
    final grid = family == _Family.shape || family == _Family.sticky;
    final current = presetOf[family];
    Widget header() => Padding(
      padding: const EdgeInsets.fromLTRB(Sp.sm, Sp.xs, Sp.sm, Sp.sm),
      child: Text(
        context.tr(family.label),
        style: TextStyle(
          color: p.textMuted,
          fontSize: Fs.caption,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final body = grid
        ? Wrap(
            spacing: Sp.xs,
            runSpacing: Sp.xs,
            children: [
              for (final preset in presets)
                _FlyoutTile(
                  key: ValueKey('canvas-preset-${preset.id}'),
                  preset: preset,
                  selected: preset.id == current,
                  onTap: () => _pickPreset(preset),
                ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, preset) in presets.indexed) ...[
                if (preset.run != null && i > 0 && presets[i - 1].run == null)
                  Divider(height: Sp.md, color: p.border),
                _FlyoutRow(
                  key: ValueKey('canvas-preset-${preset.id}'),
                  preset: preset,
                  selected: preset.id == current && preset.run == null,
                  onTap: () => _pickPreset(preset),
                ),
              ],
            ],
          );
    final width = math.min(area.width - _leftInset - 24, grid ? 384.0 : 304.0);
    if (width < 125 || area.height < 130) return null;
    return Positioned(
      left: _vertical ? _leftInset + 12 : (area.width - width) / 2,
      width: width,
      top: _vertical ? 12 : 66,
      bottom: 12,
      child: Align(
        alignment: _vertical ? Alignment.centerLeft : Alignment.topCenter,
        child: TapRegion(
          onTapOutside: (_) => refresh(() => flyout = null),
          child: Container(
            key: const ValueKey('canvas-flyout'),
            width: width,
            padding: const EdgeInsets.all(Sp.sm),
            decoration: BoxDecoration(
              color: p.elevated,
              borderRadius: BorderRadius.circular(Rad.lg),
              border: Border.all(color: p.border),
              boxShadow: p.shadowDropdown,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [header(), body],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlyoutRow extends StatelessWidget {
  const _FlyoutRow({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });
  final _Preset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      pressScale: 1,
      builder: (context, st) => AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm, vertical: 6),
        decoration: BoxDecoration(
          color: st.hovered ? p.menuHover : null,
          borderRadius: BorderRadius.circular(Rad.md),
        ),
        child: Row(
          spacing: Sp.sm + 2,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? p.accent.withValues(alpha: p.isDark ? .18 : .1)
                    : p.hover,
                borderRadius: BorderRadius.circular(Rad.md),
              ),
              child: Icon(
                preset.icon,
                size: 16,
                color: selected ? p.accent : p.textMuted,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 1,
                children: [
                  Text(
                    context.tr(preset.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontSize: Fs.small,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    context.tr(preset.description),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
                  ),
                ],
              ),
            ),
            if (selected) Icon(LucideIcons.check, size: 14, color: p.accent),
          ],
        ),
      ),
    );
  }
}

class _FlyoutTile extends StatelessWidget {
  const _FlyoutTile({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });
  final _Preset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: context.tr(preset.description),
      waitDuration: const Duration(milliseconds: 500),
      child: AppPressable(
        onTap: onTap,
        pressScale: 1,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          width: 88,
          height: 74,
          padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.sm, Sp.xs, Sp.xs),
          decoration: BoxDecoration(
            color: selected
                ? p.accent.withValues(alpha: p.isDark ? .14 : .08)
                : st.hovered
                ? p.menuHover
                : null,
            borderRadius: BorderRadius.circular(Rad.md),
            border: Border.all(
              color: selected ? p.accent.withValues(alpha: .5) : p.border,
            ),
          ),
          child: Column(
            spacing: Sp.xs + 2,
            children: [
              SizedBox(
                width: 40,
                height: 30,
                child: preset.tone != null
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: canvasTone(
                            p,
                            preset.tone!,
                          ).withValues(alpha: p.isDark ? .45 : .35),
                          borderRadius: BorderRadius.circular(3),
                          boxShadow: p.shadowXs,
                        ),
                      )
                    : CustomPaint(
                        painter: _ShapePreview(
                          preset.kind ?? CanvasKind.rectangle,
                          selected ? p.accent : p.textMuted,
                        ),
                      ),
              ),
              Text(
                context.tr(preset.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? p.text : p.textMuted,
                  fontSize: Fs.caption,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The real outline of a shape kind, drawn small for the flyout.
class _ShapePreview extends CustomPainter {
  _ShapePreview(this.kind, this.color);
  final CanvasKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(1.5);
    final node = CanvasNode(kind: kind, rect: r);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(canvasNodePath(node), paint);
    if (kind == CanvasKind.cylinder) {
      canvas.drawOval(
        Rect.fromLTWH(r.left, r.top, r.width, math.min(r.height / 4, 8)),
        paint,
      );
    }
    if (kind == CanvasKind.subprocess) {
      canvas.drawLine(
        r.topLeft + const Offset(5, 0),
        r.bottomLeft + const Offset(5, 0),
        paint,
      );
      canvas.drawLine(
        r.topRight - const Offset(5, 0),
        r.bottomRight - const Offset(5, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ShapePreview old) =>
      old.kind != kind || old.color != color;
}

/// A canvas toolbar button: one hit area, one hover state. Tools with
/// variants carry a small corner notch instead of a separate chevron.
class _ToolButton extends StatelessWidget {
  const _ToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.shortcut,
    this.active = false,
    this.open = false,
    this.variants = false,
    this.locked = false,
    this.onMenu,
  });
  final IconData icon;
  final String label;
  final String? shortcut;
  final bool active, open, variants, locked;
  final VoidCallback onTap;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tip = shortcut == null ? label : '$label  ·  $shortcut';
    return AppTooltip(
      message: tip,
      child: AppPressable(
        onTap: onTap,
        onSecondaryTapUp: onMenu == null ? null : (_) => onMenu!(),
        semanticLabel: label,
        selected: active,
        builder: (context, st) {
          final wash = p.accent;
          final fg = active
              ? p.onAccent
              : st.hovered || open
              ? p.iconPrimary
              : p.iconSecondary;
          return AppFocusRing(
            visible: st.focused,
            radius: Rad.md,
            color: p.focusRing,
            child: AnimatedContainer(
              duration: Motion.fast,
              curve: Motion.curve,
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: active
                    ? (st.hovered ? Color.lerp(wash, p.text, .09) : wash)
                    : open || st.press
                    ? p.bgTertiary
                    : st.hovered
                    ? p.hover
                    : p.hover.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(Rad.md),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(icon, size: 17, color: fg),
                  if (variants)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: CustomPaint(
                        size: const Size.square(5),
                        painter: _CornerNotch(
                          active ? p.onAccent : p.iconTertiary,
                        ),
                      ),
                    ),
                  if (locked)
                    Positioned(
                      left: 3,
                      bottom: 3,
                      child: Icon(LucideIcons.lock, size: 8, color: p.onAccent),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The small filled triangle in a tool's bottom-right corner that says
/// "this tool has variants".
class _CornerNotch extends CustomPainter {
  const _CornerNotch(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_CornerNotch old) => old.color != color;
}
