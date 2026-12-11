import '../../core/util/file_dialogs.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/markbit_icons.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/kit/tooltip.dart';
import '../../core/util/friendly_error.dart';
import '../../core/widgets/window_frame.dart';
import '../dialogs/dialogs.dart';
import 'canvas_controller.dart';
import 'canvas_export.dart';
import 'canvas_find.dart';
import 'canvas_geometry.dart';
import 'canvas_layout.dart';
import 'canvas_library.dart';
import 'canvas_model.dart';
import 'canvas_painters.dart';
import 'canvas_properties.dart';
import 'canvas_sql.dart';

part 'canvas_interaction.dart';
part 'canvas_editor_actions.dart';
part 'canvas_presets.dart';
part 'canvas_toolbar.dart';

({CanvasDocument document, String text})? _canvasClipboard;

enum _Tool {
  select('Select', 'V', LucideIcons.mousePointer2),
  hand('Hand', 'H', LucideIcons.hand),
  rectangle('Rectangle', 'R', LucideIcons.square, CanvasKind.rectangle),
  ellipse('Ellipse', 'O', LucideIcons.circle, CanvasKind.ellipse),
  diamond('Diamond', 'D', LucideIcons.diamond, CanvasKind.diamond),
  card('Card', 'C', LucideIcons.idCard, CanvasKind.card),
  sticky('Sticky note', 'S', LucideIcons.stickyNote, CanvasKind.sticky),
  text('Text', 'T', LucideIcons.type, CanvasKind.text),
  connector('Connector', 'A', LucideIcons.arrowUpRight),
  line('Line', 'L', LucideIcons.minus, CanvasKind.line),
  pen('Pen', 'P', LucideIcons.pen, CanvasKind.pen),
  section('Section', 'F', LucideIcons.frame, CanvasKind.section),
  table('Table', 'E', LucideIcons.table2, CanvasKind.table),
  library('Library', 'K', LucideIcons.libraryBig),
  image('Image', 'I', LucideIcons.image);

  const _Tool(this.label, this.key, this.icon, [this.kind]);
  final String label, key;
  final IconData icon;
  final CanvasKind? kind;
}

enum _DragMode {
  pan,
  moving,
  resize,
  marquee,
  create,
  connect,
  reattach,
  bend,
  reorder,
}

const _resizeHandles = [
  Alignment.topLeft,
  Alignment.topCenter,
  Alignment.topRight,
  Alignment.centerLeft,
  Alignment.centerRight,
  Alignment.bottomLeft,
  Alignment.bottomCenter,
  Alignment.bottomRight,
];

CanvasNode canvasNewNode(
  CanvasKind kind,
  Offset topLeft, {
  String title = '',
  CanvasTone? tone,
  String icon = '',
  Rect? rect,
}) {
  final size = switch (kind) {
    CanvasKind.card || CanvasKind.noteCard => const Size(206, 96),
    CanvasKind.sticky => const Size.square(140),
    CanvasKind.text => _initialTextSize(title),
    CanvasKind.section => const Size(320, 236),
    CanvasKind.table => const Size(232, 120),
    CanvasKind.image => const Size(240, 160),
    CanvasKind.line => const Size(116, 1),
    CanvasKind.pen => const Size(2, 2),
    _ => const Size(150, 88),
  };
  final n = CanvasNode(
    kind: kind,
    rect: rect ?? (topLeft & size),
    title: title,
    icon: icon,
    points: kind == CanvasKind.pen || kind == CanvasKind.line
        ? const [Offset(0, .5), Offset(1, .5)]
        : const [],
    style: CanvasStyle(
      fill:
          tone ??
          switch (kind) {
            CanvasKind.section => CanvasTone.none,
            CanvasKind.sticky => CanvasTone.amber,
            CanvasKind.table => CanvasTone.blue,
            _ => CanvasTone.neutral,
          },
    ),
    columns: kind == CanvasKind.table
        ? [
            CanvasColumn(
              name: 'id',
              type: 'INTEGER',
              primary: true,
              nullable: false,
            ),
          ]
        : const [],
  );
  return kind == CanvasKind.table ? n.fitTable() : n;
}

Size _initialTextSize(String title) {
  final lines = title.split('\n');
  final length = lines.fold(0, (max, line) => math.max(max, line.length));
  final width = (length * 7.2 + 22).clamp(180.0, 370.0);
  final charactersPerLine = ((width - 20) / 7.2).floor();
  final rows = lines.fold(
    0,
    (sum, line) => sum + math.max(1, (line.length / charactersPerLine).ceil()),
  );
  return Size(width, (rows * 18.0 + 14).clamp(48.0, 900.0));
}

class CanvasEditor extends StatefulWidget {
  const CanvasEditor({
    super.key,
    required this.controller,
    this.title = '',
    this.onRename,
    this.onBack,
    this.onAi,
    this.onShare,
    this.onPickNote,
    this.onOpenNote,
    this.noteCardContent,
    this.atWindowEdge = false,
    this.readOnly = false,
  });

  final CanvasController controller;
  final String title;
  final ValueChanged<String>? onRename;
  final VoidCallback? onBack, onAi, onShare;
  final Future<({String id, String title})?> Function()? onPickNote;
  final ValueChanged<String>? onOpenNote;
  final CanvasNoteCardContent? Function(String)? noteCardContent;
  final bool atWindowEdge, readOnly;

  @override
  State<CanvasEditor> createState() => _CanvasEditorState();
}

class _CanvasEditorState extends State<CanvasEditor>
    with SingleTickerProviderStateMixin {
  final focus = FocusNode(debugLabel: 'Canvas');
  final surface = GlobalKey();
  final assets = CanvasAssets();
  final inline = TextEditingController();
  final inlineFocus = FocusNode();
  late final _animation = AnimationController(
    vsync: this,
    duration: Motion.normal,
  );
  _Tool tool = _Tool.select;
  DateTime? lastToolTap;
  bool toolLocked = false, libraryOpen = false, inspectorOpen = true;
  final presetOf = Map<_Family, String>.of(_defaultPresets);
  final flyoutLinks = {for (final f in _Family.values) f: LayerLink()};
  _Family? flyout;
  bool minimap = false, space = false, fitted = false, finding = false;
  final findBar = GlobalKey<CanvasFindBarState>();
  Offset cursor = Offset.zero;
  Size area = Size.zero;
  String? hovered, editing;
  int? editingRow;
  bool editingType = false;
  String? tableHover;
  int? rowHover;
  int? pointer, pointerDevice;
  DateTime? lastTap;
  Offset? lastTapPoint;
  Offset? down, end;
  bool moved = false, duplicateOnDrag = false, extend = false;

  /// The gesture is a primary press with the hand; if it ends without
  /// moving it is a click, which can switch to Select (see `_handClick`).
  bool handClick = false;
  _DragMode? drag;
  Map<String, Rect> moveRects = {};
  final pen = <Offset>[];
  CanvasAnchor? connecting, target;
  CanvasEdge? changedEdge;
  bool reattachFrom = false;
  Alignment? resizeSide;
  CanvasNode? resizeNode;
  CanvasNode? reorderNode;
  int? reorderIndex;
  Set<String> marqueeStart = {};
  List<CanvasGuide> guides = [];
  CanvasViewport? pinchView;
  Offset? pinchOrigin;

  CanvasController get controller => widget.controller;
  CanvasDocument get doc => controller.document;
  List<CanvasNode>? _projectedFrom;
  CanvasDocument? _projectedScene;
  String? _projectedMissing;

  CanvasDocument _withNoteContent(CanvasDocument source) {
    final resolve = widget.noteCardContent;
    if (resolve == null) return source;
    final missing = context.tr('Note not found');
    if (!identical(source.nodes, _projectedFrom) ||
        missing != _projectedMissing) {
      _projectedFrom = source.nodes;
      _projectedMissing = missing;
      _projectedScene = source.resolveNoteCards(resolve, missing);
    }
    return _projectedScene!.copyWith(
      edges: source.edges,
      viewport: source.viewport,
      snapToGrid: source.snapToGrid,
    );
  }

  Future<void> _insertNoteCard() async {
    final picked = await widget.onPickNote?.call();
    if (picked == null || !mounted || !writable) return;
    final center = view.toWorld(area.center(Offset.zero));
    final node = canvasNewNode(
      CanvasKind.noteCard,
      center,
      title: picked.title,
      icon: 'note',
    );
    controller.insert(
      node.copyWith(
        rect: Rect.fromCenter(
          center: center,
          width: node.rect.width,
          height: node.rect.height,
        ),
        noteId: picked.id,
      ),
    );
    _choose(_Tool.select);
    _afterCreate();
  }

  RenderBox? get box =>
      surface.currentContext?.findRenderObject() as RenderBox?;
  CanvasViewport get view => doc.viewport;
  bool get writable => !widget.readOnly;
  bool get mod =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;
  bool get shift => HardwareKeyboard.instance.isShiftPressed;

  void refresh(VoidCallback change) {
    if (mounted) setState(change);
  }

  void _loadAssets() {
    final nodes = doc.nodes;
    assets.load(doc).then((_) {
      // Only for the board still on screen: an export of a selection
      // loads a subset and must not free the rest.
      if (mounted && identical(doc.nodes, nodes)) assets.prune(nodes);
    });
  }

  @override
  void initState() {
    super.initState();
    controller.sceneChanges.addListener(_loadAssets);
    controller.flushInline = _flushInline;
    controller.reveal = _reveal;
    inlineFocus.addListener(_inlineBlur);
    _loadAssets();
  }

  @override
  void didUpdateWidget(CanvasEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteCardContent != widget.noteCardContent) {
      _projectedFrom = null;
    }
    if (oldWidget.controller != controller) {
      oldWidget.controller.sceneChanges.removeListener(_loadAssets);
      if (oldWidget.controller.flushInline == _flushInline) {
        oldWidget.controller.flushInline = null;
      }
      controller.sceneChanges.addListener(_loadAssets);
      controller.flushInline = _flushInline;
      controller.reveal = _reveal;
      _loadAssets();
    }
  }

  @override
  void dispose() {
    controller.sceneChanges.removeListener(_loadAssets);
    if (controller.flushInline == _flushInline) controller.flushInline = null;
    if (controller.reveal == _reveal) controller.reveal = null;
    if (drag != null || _animation.isAnimating) {
      scheduleMicrotask(controller.endGesture);
    }
    inlineFocus.removeListener(_inlineBlur);
    _animation.dispose();
    inlineFocus.dispose();
    inline.dispose();
    focus.dispose();
    assets.dispose();
    super.dispose();
  }

  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _fit(selection: true);
  });

  void _flushInline() {
    if (editing != null) _finishEdit(requestFocus: false);
  }

  void _inlineBlur() {
    if (!inlineFocus.hasFocus && editing != null) {
      _finishEdit(requestFocus: false);
    }
  }

  void _tapTool(_Tool choice) {
    final now = DateTime.now();
    final again = choice == tool;
    final quick =
        again &&
        lastToolTap != null &&
        now.difference(lastToolTap!) < const Duration(milliseconds: 320);
    lastToolTap = now;
    // Clicking the active tool again puts it down; a quick double click
    // locks it instead.
    if (again && !quick && choice != _Tool.select) {
      _choose(_Tool.select);
      return;
    }
    _choose(choice, lock: quick && !toolLocked);
  }

  void _choose(_Tool choice, {bool lock = false}) {
    if (flyout != null) refresh(() => flyout = null);
    // A shape shortcut (R, O, D) picks that exact shape.
    if (const {
          _Tool.rectangle,
          _Tool.ellipse,
          _Tool.diamond,
        }.contains(choice) &&
        _presetById[presetOf[_Family.shape]]?.tool != choice) {
      presetOf[_Family.shape] = choice.name;
    }
    if (choice == _Tool.line) presetOf[_Family.connector] = 'free-line';
    if (choice == _Tool.connector &&
        _presetById[presetOf[_Family.connector]]?.tool != _Tool.connector) {
      presetOf[_Family.connector] = 'arrow';
    }
    if (choice == _Tool.library) {
      refresh(() => libraryOpen = !libraryOpen);
      return;
    }
    if (choice == _Tool.image) {
      if (writable) _pickImage();
      return;
    }
    if (!writable && choice != _Tool.select && choice != _Tool.hand) return;
    focus.requestFocus();
    refresh(() {
      toolLocked = lock;
      tool = choice;
    });
  }

  void _afterCreate() {
    if (!toolLocked) refresh(() => tool = _Tool.select);
    if (area.width < 650) refresh(() => inspectorOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: (_, event) => _key(event),
      child: Column(
        children: [
          _header(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                area = constraints.biggest;
                if (!fitted && !area.isEmpty) {
                  fitted = true;
                  if (doc.nodes.isNotEmpty &&
                      doc.viewport.offset == Offset.zero &&
                      doc.viewport.zoom == 1) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _fit(animate: false);
                    });
                  }
                }
                return ListenableBuilder(
                  listenable: controller.sceneChanges,
                  builder: (context, _) {
                    final scene = _withNoteContent(doc);
                    final selected =
                        controller.selection.isNotEmpty ||
                        controller.edgeId != null;
                    final showInspector =
                        selected &&
                        inspectorOpen &&
                        area.height > 180 &&
                        !(libraryOpen && area.width < 600);
                    final panelWidth = math.min(236.0, area.width * .58);
                    Widget buildSurface() => Positioned.fill(
                      child: DragTarget<CanvasLibraryItem>(
                        onWillAcceptWithDetails: (_) => writable,
                        onAcceptWithDetails: (event) => _insertLibrary(
                          event.data,
                          box!.globalToLocal(event.offset),
                        ),
                        builder: (context, _, _) => MouseRegion(
                          cursor:
                              space ||
                                  tool == _Tool.hand ||
                                  drag == _DragMode.pan
                              ? (drag == _DragMode.pan
                                    ? SystemMouseCursors.grabbing
                                    : SystemMouseCursors.grab)
                              : tool == _Tool.select
                              ? SystemMouseCursors.basic
                              : SystemMouseCursors.precise,
                          onHover: _hover,
                          onExit: (_) => refresh(() {
                            hovered = null;
                            rowHover = null;
                            tableHover = null;
                          }),
                          child: Listener(
                            key: surface,
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: _down,
                            onPointerMove: _move,
                            onPointerUp: _up,
                            onPointerCancel: (_) => _cancel(),
                            onPointerSignal: _scroll,
                            onPointerPanZoomStart: _pinchStart,
                            onPointerPanZoomUpdate: _pinchUpdate,
                            onPointerPanZoomEnd: (_) {
                              pinchView = null;
                              pinchOrigin = null;
                            },
                            child: RepaintBoundary(
                              child: CustomPaint(
                                key: const ValueKey('canvas-surface'),
                                painter: CanvasScenePainter(
                                  document: () =>
                                      scene.copyWith(viewport: view),
                                  repaint: controller.viewportChanges,
                                  palette: p,
                                  assets: assets,
                                  fontFamily: Theme.of(
                                    context,
                                  ).textTheme.bodyMedium?.fontFamily,
                                  selection: controller.selection,
                                  selectedEdge: controller.edgeId,
                                  hovered: hovered,
                                  target: target?.node,
                                  guides: guides,
                                  marquee:
                                      drag == _DragMode.marquee &&
                                          down != null &&
                                          end != null
                                      ? Rect.fromPoints(
                                          view.toWorld(down!),
                                          view.toWorld(end!),
                                        )
                                      : null,
                                  inProgress: _creationPreview(),
                                  hideLabel: editingRow == null
                                      ? editing
                                      : null,
                                  hideCell:
                                      editing != null && editingRow != null
                                      ? (editing!, editingRow!, editingType)
                                      : null,
                                  connecting: _connectorPreview,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    // World-space previews can depend on the previous pointer
                    // positions in screen coordinates. Rebuild those while
                    // drawing; ordinary pan and zoom only repaint the surface.
                    final hasPreview =
                        drag == _DragMode.marquee ||
                        drag == _DragMode.create ||
                        connecting != null;
                    final paintedSurface = hasPreview ? null : buildSurface();
                    final controls = <Widget>[
                      Positioned(
                        left: Sp.sm,
                        right: Sp.sm,
                        top: Sp.md,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: _toolbar(),
                        ),
                      ),
                      if (finding)
                        Positioned(
                          left: Sp.sm,
                          right: Sp.sm,
                          top: 64,
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: _panel(
                              CanvasFindBar(
                                key: findBar,
                                controller: controller,
                                onReveal: (bounds) => _fit(around: bounds),
                                onClose: _closeFind,
                              ),
                            ),
                          ),
                        ),
                      ?_flyoutPanel(),
                      if (libraryOpen && writable && area.height > 180)
                        Positioned(
                          left: Sp.md,
                          top: 64,
                          bottom: 62,
                          width: panelWidth,
                          child: _panel(
                            CanvasLibrary(
                              onInsert: (item) {
                                _insertLibrary(item, area.center(Offset.zero));
                              },
                              onClose: () => refresh(() => libraryOpen = false),
                            ),
                          ),
                        ),
                      if (showInspector && writable)
                        Positioned(
                          right: Sp.md,
                          top: 64,
                          bottom: 62,
                          width: panelWidth,
                          child: _panel(
                            CanvasProperties(
                              controller,
                              onClose: () =>
                                  refresh(() => inspectorOpen = false),
                            ),
                          ),
                        ),
                    ];
                    final minimapToggle = Positioned(
                      right: Sp.md,
                      bottom: Sp.md,
                      child: _panel(
                        AppIconButton(
                          icon: LucideIcons.map,
                          tooltip: context.tr('Minimap'),
                          active: minimap,
                          onPressed: () => refresh(() => minimap = !minimap),
                        ),
                      ),
                    );
                    return ListenableBuilder(
                      listenable: controller.viewportChanges,
                      builder: (context, _) => Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          paintedSurface ?? buildSurface(),
                          ..._handles(),
                          ?_inlineEditor(),
                          ...controls,
                          Positioned(
                            left: Sp.md,
                            bottom: Sp.md,
                            child: _zoomBar(),
                          ),
                          if (minimap)
                            Positioned(
                              right: Sp.md,
                              bottom: 55,
                              width: math.min(184, area.width * .55),
                              height: 110,
                              child: _miniMap(),
                            ),
                          minimapToggle,
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final p = context.palette;
    return WindowDragArea(
      child: Container(
        height: Density.toolbar,
        color: p.editorBg.withValues(alpha: .96),
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
        child: Row(
          children: [
            if (widget.onBack != null)
              AppIconButton(
                icon: LucideIcons.arrowLeft,
                tooltip: context.tr('Back'),
                onPressed: widget.onBack,
              ),
            Icon(LucideIcons.shapes, size: 16, color: p.accent),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: widget.onRename == null
                  ? Text(widget.title, overflow: TextOverflow.ellipsis)
                  : CanvasField(
                      key: const ValueKey('canvas-title'),
                      label: 'Title',
                      value: widget.title,
                      onCommit: widget.onRename!,
                      compact: true,
                    ),
            ),
            const SizedBox(width: Sp.sm),
            AppIconButton(
              key: const ValueKey('canvas-inspector-toggle'),
              icon: inspectorOpen
                  ? LucideIcons.panelRightClose
                  : LucideIcons.panelRightOpen,
              tooltip: context.tr(
                inspectorOpen ? 'Hide properties' : 'Show properties',
              ),
              onPressed: () => refresh(() => inspectorOpen = !inspectorOpen),
            ),
            if (widget.onShare != null)
              AppIconButton(
                icon: LucideIcons.share,
                tooltip: context.tr('Export and share'),
                onPressed: widget.onShare,
              ),
            if (widget.onAi != null)
              AppIconButton(
                icon: MarkbitIcons.ai,
                tooltip: context.tr('AI assistant'),
                onPressed: widget.onAi,
              ),
            Builder(
              builder: (anchor) => AppIconButton(
                key: const ValueKey('canvas-more'),
                icon: LucideIcons.ellipsis,
                tooltip: context.tr('Canvas actions'),
                onPressed: () => _openMenu(_canvasMenu, anchor: anchor),
              ),
            ),
            if (widget.atWindowEdge) const CaptionSpace(),
          ],
        ),
      ),
    );
  }

  Widget _panel(Widget content, {double radius = Rad.lg}) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: p.shadowDropdown,
      ),
      child: Material(
        color: p.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: p.border),
        ),
        child: content,
      ),
    );
  }

  Widget _zoomBar() => _panel(
    Padding(
      padding: const EdgeInsets.all(Sp.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            icon: LucideIcons.minus,
            tooltip: context.tr('Zoom out'),
            onPressed: () => _zoom(view.zoom / 1.2, area.center(Offset.zero)),
          ),
          Builder(
            builder: (anchor) => AppPressable(
              key: const ValueKey('canvas-zoom-menu'),
              onTap: () => _openMenu(_zoomMenu, anchor: anchor),
              pressScale: 1,
              semanticLabel: context.tr('Zoom'),
              builder: (context, st) => AnimatedContainer(
                duration: Motion.fast,
                width: 52,
                height: Density.controlSm,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: st.hovered ? context.palette.hover : null,
                  borderRadius: BorderRadius.circular(Rad.md),
                ),
                child: Text(
                  '${(view.zoom * 100).round()}%',
                  style: TextStyle(
                    fontSize: Fs.caption,
                    fontWeight: FontWeight.w600,
                    color: context.palette.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          AppIconButton(
            icon: LucideIcons.plus,
            tooltip: context.tr('Zoom in'),
            onPressed: () => _zoom(view.zoom * 1.2, area.center(Offset.zero)),
          ),
          Container(
            width: 1,
            height: 15,
            margin: const EdgeInsets.symmetric(horizontal: Sp.xs),
            color: context.palette.border,
          ),
          AppIconButton(
            icon: LucideIcons.undo2,
            tooltip: context.tr('Undo'),
            onPressed: writable && controller.canUndo ? controller.undo : null,
          ),
          AppIconButton(
            icon: LucideIcons.redo2,
            tooltip: context.tr('Redo'),
            onPressed: writable && controller.canRedo ? controller.redo : null,
          ),
        ],
      ),
    ),
  );

  Widget _miniMap() {
    final viewportRect = Rect.fromPoints(
      view.toWorld(Offset.zero),
      view.toWorld(Offset(area.width, area.height)),
    );
    return _panel(
      LayoutBuilder(
        builder: (context, c) {
          void navigate(Offset local) {
            final map = fitCanvas(
              doc.bounds,
              c.biggest,
              padding: c.maxWidth <= 90 ? 5 : 12,
              maximum: 1,
              minimum: .0001,
            );
            final world = map.toWorld(local);
            controller.view(
              CanvasViewport(
                offset: area.center(Offset.zero) - world * view.zoom,
                zoom: view.zoom,
              ),
            );
          }

          return GestureDetector(
            onTapDown: (d) => navigate(d.localPosition),
            onPanUpdate: (d) => navigate(d.localPosition),
            child: CanvasThumbnail(
              _withNoteContent(doc),
              viewportRect: viewportRect,
            ),
          );
        },
      ),
    );
  }
}
