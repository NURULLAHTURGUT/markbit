import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show instantiateImageCodec;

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
import 'canvas_templates.dart';
import 'canvas_text.dart';
import '../../data/note_image_service.dart';
import '../notelist/note_drag.dart';
import '../shell/note_file_drop.dart';
import '../../core/widgets/kit/text_menu.dart';

part 'canvas_interaction.dart';
part 'canvas_editor_actions.dart';
part 'canvas_presets.dart';
part 'canvas_toolbar.dart';
part 'canvas_workspace.dart';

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
      stroke: kind == CanvasKind.text ? CanvasTone.none : CanvasTone.neutral,
      // There is a separate shape with round corners.
      rounded: kind != CanvasKind.rectangle && kind != CanvasKind.subprocess,
      fill:
          tone ??
          switch (kind) {
            CanvasKind.section ||
            CanvasKind.text ||
            CanvasKind.image => CanvasTone.none,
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
    this.onGraph,
    this.onPickNote,
    this.onCreateNote,
    this.onOpenNote,
    this.noteCardContent,
    this.sectionContent,
    this.onPickHeading,
    this.onOpenHeading,
    this.onPreview,
    this.onFocusMode,
    this.atWindowEdge = false,
    this.readOnly = false,
  });

  final CanvasController controller;
  final String title;
  final ValueChanged<String>? onRename;
  final VoidCallback? onBack, onAi, onShare, onGraph;
  final Future<({String id, String title})?> Function()? onPickNote;
  final ValueChanged<String>? onOpenNote;
  final ValueChanged<CanvasNode>? onPreview;
  final String Function(String title, String body)? onCreateNote;
  final CanvasNoteCardContent? Function(String)? noteCardContent;
  final CanvasNoteCardContent? Function(String, String)? sectionContent;
  final Future<String?> Function(CanvasNode node)? onPickHeading;
  final void Function(String id, String heading)? onOpenHeading;

  /// The canvas went into or left focus mode, where only the board shows.
  final ValueChanged<bool>? onFocusMode;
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
  bool toolLocked = false, libraryOpen = false, inspectorOpen = false;
  bool outlineOpen = false, showGrid = true, zen = false;
  String? presenting;
  final presetOf = Map<_Family, String>.of(_defaultPresets);
  _Family? flyout;
  bool minimap = false, space = false, fitted = false, finding = false;
  final findBar = GlobalKey<CanvasFindBarState>();
  Offset cursor = Offset.zero;
  Size area = Size.zero;
  Rect? _previousArea;

  /// The view the last fit produced; any other view is the user's own.
  CanvasViewport? _fitView;

  /// The part of the board that fit showed; null for all of it.
  Rect? _fitAround;

  /// Whether that fit left room for the open properties panel.
  bool _fitBeside = false;

  /// The view before the properties panel pushed it aside, and after.
  (CanvasViewport, CanvasViewport)? _pushed;
  Timer? _uncovering;

  /// The selection whose colours the selection bar offers.
  String? _toning;

  /// The selection the properties last described.
  String _described = '';

  /// Sections closed in the outline.
  final _closedSections = <String>{};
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
      _projectedScene = source.resolveNoteCards(
        resolve,
        missing,
        resolveSection: widget.sectionContent,
      );
    }
    return _projectedScene!.copyWith(
      edges: source.edges,
      viewport: source.viewport,
      snapToGrid: source.snapToGrid,
    );
  }

  Future<void> _insertNoteCard({Offset? local}) async {
    final original = controller;
    final picked = await widget.onPickNote?.call();
    if (picked == null || !mounted || !writable || controller != original) {
      return;
    }
    final center = view.toWorld(local ?? _usableArea.center);
    final node = canvasNewNode(
      CanvasKind.noteCard,
      center,
      title: picked.title,
      icon: 'note',
    );
    controller.insert(
      node.copyWith(
        rect: Rect.fromCenter(center: center, width: 244, height: 126),
        noteId: picked.id,
      ),
    );
    _choose(_Tool.select);
    _afterCreate();
  }

  RenderBox? get box =>
      surface.currentContext?.findRenderObject() as RenderBox?;
  CanvasViewport get view => doc.viewport;
  bool get writable => !widget.readOnly && !zen;
  bool get mod =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;
  bool get shift => HardwareKeyboard.instance.isShiftPressed;
  String? get _fontFamily => Theme.of(context).textTheme.bodyMedium?.fontFamily;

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
    controller.sceneChanges.addListener(_selected);
    controller.flushInline = _flushInline;
    controller.reveal = _reveal;
    inlineFocus.addListener(_inlineBlur);
    _loadAssets();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.useFont(_fontFamily);
  }

  @override
  void didUpdateWidget(CanvasEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.noteCardContent != widget.noteCardContent ||
        oldWidget.sectionContent != widget.sectionContent) {
      _projectedFrom = null;
    }
    if (oldWidget.controller != controller) {
      final previous = oldWidget.controller;
      if (previous.reveal == _reveal) previous.reveal = null;
      if (drag != null || _animation.isAnimating) {
        _animation.stop();
        scheduleMicrotask(previous.endGesture);
        _resetGesture();
      }
      editing = hovered = presenting = null;
      if (zen) previous.exitFocus(notify: false);
      zen = fitted = finding = false;
      _uncovering?.cancel();
      _previousArea = _fitAround = null;
      _fitView = null;
      _pushed = null;
      _closedSections.clear();
      controller.useFont(_fontFamily);
      tool = _Tool.select;
      flyout = null;
      previous.sceneChanges.removeListener(_loadAssets);
      previous.sceneChanges.removeListener(_selected);
      if (oldWidget.controller.flushInline == _flushInline) {
        oldWidget.controller.flushInline = null;
      }
      controller.sceneChanges.addListener(_loadAssets);
      controller.sceneChanges.addListener(_selected);
      controller.flushInline = _flushInline;
      controller.reveal = _reveal;
      _loadAssets();
    }
  }

  @override
  void dispose() {
    controller.sceneChanges.removeListener(_loadAssets);
    controller.sceneChanges.removeListener(_selected);
    if (controller.flushInline == _flushInline) controller.flushInline = null;
    if (controller.reveal == _reveal) controller.reveal = null;
    if (zen) controller.exitFocus(notify: false);
    if (drag != null || _animation.isAnimating) {
      scheduleMicrotask(controller.endGesture);
    }
    inlineFocus.removeListener(_inlineBlur);
    _uncovering?.cancel();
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
      refresh(() {
        libraryOpen = !libraryOpen;
        outlineOpen = finding = false;
        if (area.width < 850) inspectorOpen = false;
      });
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
          ListenableBuilder(
            listenable: controller.sceneChanges,
            builder: (context, _) => _header(),
          ),
          Expanded(
            child: _dropZone(
              LayoutBuilder(
                builder: (context, constraints) {
                  area = constraints.biggest;
                  if (!fitted && !area.isEmpty) {
                    _previousArea = _fitArea;
                    fitted = true;
                    if (controller.takePendingReveal()) {
                      _reveal();
                    } else if (doc.nodes.isNotEmpty &&
                        (controller.fittedToContent ||
                            doc.viewport.offset == Offset.zero &&
                                doc.viewport.zoom == 1)) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _fit(animate: false);
                      });
                    }
                  }
                  return ListenableBuilder(
                    listenable: controller.sceneChanges,
                    builder: (context, _) {
                      final scene = _withNoteContent(doc);
                      final nextArea = _fitArea;
                      if (nextArea != _previousArea) {
                        _previousArea = nextArea;
                        if (_followsWindow && doc.nodes.isNotEmpty) {
                          final current = controller;
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted &&
                                current == controller &&
                                nextArea == _fitArea &&
                                drag == null) {
                              _refit();
                            }
                          });
                        }
                      }
                      final panelWidth = math
                          .min(254.0, area.width - _leftInset - 24)
                          .clamp(0.0, 254.0);
                      final panelTop = _vertical ? 12.0 : 66.0;
                      final hasRoom =
                          area.height > panelTop + 145 && panelWidth >= 190;
                      Widget buildSurface() => Positioned.fill(
                        child: DragTarget<NoteDragData>(
                          onWillAcceptWithDetails: (event) =>
                              writable && widget.noteCardContent != null,
                          onAcceptWithDetails: (event) => _dropNotes(
                            event.data.ids,
                            box!.globalToLocal(event.offset),
                          ),
                          builder: (context, candidates, _) => DecoratedBox(
                            position: DecorationPosition.foreground,
                            decoration: BoxDecoration(
                              border: candidates.isEmpty
                                  ? null
                                  : Border.all(color: p.accent, width: 2),
                            ),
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
                                        grid: showGrid && !zen,
                                        presentedSection: zen && !finding
                                            ? scene.byId[presenting]?.rect
                                            : null,
                                        assets: assets,
                                        fontFamily: _fontFamily,
                                        selection: zen && !finding
                                            ? const {}
                                            : controller.selection,
                                        selectedEdge: controller.edgeId,
                                        hovered: zen ? null : hovered,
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
                                            editing != null &&
                                                editingRow != null
                                            ? (
                                                editing!,
                                                editingRow!,
                                                editingType,
                                              )
                                            : null,
                                        connecting: _connectorPreview,
                                      ),
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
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
                        if (!zen) ...[
                          if (doc.nodes.isEmpty &&
                              writable &&
                              !finding &&
                              drag != _DragMode.create)
                            _startHere(),
                          Positioned(
                            left: _vertical ? Sp.md : Sp.sm,
                            right: _vertical ? null : Sp.sm,
                            top: Sp.md,
                            bottom: _vertical ? 60 : null,
                            child: Align(
                              alignment: _vertical
                                  ? Alignment.centerLeft
                                  : Alignment.topCenter,
                              child: _toolbar(),
                            ),
                          ),
                          if (hasRoom && libraryOpen && writable)
                            Positioned(
                              left: _leftInset + 12,
                              top: panelTop,
                              bottom: 60,
                              width: panelWidth,
                              child: _panel(
                                CanvasLibrary(
                                  onInsert: (item) {
                                    _insertLibrary(item, _usableArea.center);
                                    if (area.width < 650) {
                                      refresh(() => libraryOpen = false);
                                    }
                                  },
                                  onClose: () =>
                                      refresh(() => libraryOpen = false),
                                ),
                              ),
                            ),
                          if (hasRoom && outlineOpen)
                            Positioned(
                              left: _leftInset + 12,
                              top: panelTop,
                              bottom: 60,
                              width: panelWidth,
                              child: _panel(_outline(scene)),
                            ),
                          if (hasRoom && _showInspector)
                            Positioned(
                              right: Sp.md,
                              top: panelTop,
                              bottom: 60,
                              width: panelWidth,
                              child: _panel(
                                ListenableBuilder(
                                  listenable: assets,
                                  builder: (context, _) => CanvasProperties(
                                    controller,
                                    onClose: _toggleInspector,
                                    imageSize: (n) =>
                                        switch (assets.images[n.image]) {
                                          final image? => Size(
                                            image.width.toDouble(),
                                            image.height.toDouble(),
                                          ),
                                          null => null,
                                        },
                                  ),
                                ),
                              ),
                            ),
                        ],
                        if (finding)
                          Positioned(
                            left: _leftInset + Sp.sm,
                            right: Sp.sm,
                            top: zen ? 12 : panelTop,
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: _panel(
                                CanvasFindBar(
                                  key: findBar,
                                  controller: controller,
                                  scene: scene,
                                  onReveal: (bounds) => _fit(around: bounds),
                                  onClose: _closeFind,
                                ),
                              ),
                            ),
                          ),
                      ];
                      return ListenableBuilder(
                        listenable: controller.viewportChanges,
                        builder: (context, _) => Stack(
                          clipBehavior: Clip.hardEdge,
                          children: [
                            paintedSurface ?? buildSurface(),
                            if (!zen) ..._handles(),
                            ?_inlineEditor(),
                            ...controls,
                            if (!zen) ...[
                              ..._bottomControls(),
                              if (minimap &&
                                  !_showInspector &&
                                  area.height > 245)
                                Positioned(
                                  right: Sp.md,
                                  bottom: 60,
                                  width: math.min(184, area.width * .55),
                                  height: 110,
                                  child: _miniMap(),
                                ),
                              ?_selectionBar(),
                              ?_flyoutPanel(),
                            ],
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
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
        decoration: BoxDecoration(
          color: p.editorBg,
          border: Border(bottom: BorderSide(color: p.separator)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
        child: Row(
          children: [
            if (widget.onBack != null)
              AppIconButton(
                icon: LucideIcons.arrowLeft,
                tooltip: context.tr('Back'),
                onPressed: widget.onBack,
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => Row(
                  children: [
                    if (!zen)
                      AppIconButton(
                        key: const ValueKey('canvas-outline-toggle'),
                        icon: LucideIcons.layers,
                        tooltip: context.tr('Canvas outline'),
                        active: outlineOpen,
                        onPressed: _toggleOutline,
                      ),
                    if (c.maxWidth >= 460) ...[
                      const SizedBox(width: Sp.sm),
                      Icon(LucideIcons.shapes, size: 16, color: p.accent),
                    ],
                    const SizedBox(width: Sp.xs),
                    Expanded(
                      child: widget.onRename == null || zen
                          ? Text(
                              widget.title,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            )
                          : CanvasField(
                              key: const ValueKey('canvas-title'),
                              label: 'Title',
                              value: widget.title,
                              onCommit: widget.onRename!,
                              compact: true,
                            ),
                    ),
                    if (zen && c.maxWidth >= 315) _sectionControls(),
                    if (c.maxWidth >= 620 && !zen)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Sp.md),
                        child: Text(
                          context.tr('{n} items', {'n': doc.nodes.length}),
                          style: TextStyle(
                            fontSize: Fs.caption,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                    if (c.maxWidth >= 320)
                      AppIconButton(
                        icon: LucideIcons.search,
                        tooltip: context.tr('Find on canvas'),
                        active: finding,
                        onPressed: finding ? _closeFind : _openFind,
                      ),
                    if (!widget.readOnly && !zen && c.maxWidth >= 370)
                      AppIconButton(
                        key: const ValueKey('canvas-inspector-toggle'),
                        icon: LucideIcons.slidersHorizontal,
                        tooltip: context.tr(
                          _showInspector
                              ? 'Hide properties'
                              : 'Show properties',
                        ),
                        active: _showInspector,
                        onPressed: _hasSelection ? _toggleInspector : null,
                      ),
                    if ((zen || c.maxWidth >= 430) && !widget.readOnly)
                      AppIconButton(
                        key: const ValueKey('canvas-focus'),
                        icon: zen ? LucideIcons.shrink : LucideIcons.expand,
                        tooltip: context.tr(
                          zen ? 'Exit focus mode' : 'Focus mode',
                        ),
                        active: zen,
                        onPressed: _toggleZen,
                      ),
                    if (widget.onShare != null && !zen && c.maxWidth >= 420)
                      AppIconButton(
                        icon: LucideIcons.share,
                        tooltip: context.tr('Export and share'),
                        onPressed: widget.onShare,
                      ),
                    if (widget.onAi != null && !zen && c.maxWidth >= 360)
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
                  ],
                ),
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
            onPressed: () => _zoom(view.zoom / 1.2, _usableArea.center),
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
            onPressed: () => _zoom(view.zoom * 1.2, _usableArea.center),
          ),
          AppIconButton(
            icon: LucideIcons.scan,
            tooltip: context.tr('Zoom to fit'),
            onPressed: () => _fit(),
          ),
          if (area.width > 375)
            AppIconButton(
              icon: LucideIcons.map,
              tooltip: context.tr('Minimap'),
              active: minimap,
              onPressed: _toggleMinimap,
            ),
        ],
      ),
    ),
  );

  Widget _miniMap() {
    final viewportRect = Rect.fromPoints(
      view.toWorld(_usableArea.topLeft),
      view.toWorld(_usableArea.bottomRight),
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
                offset: _usableArea.center - world * view.zoom,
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
