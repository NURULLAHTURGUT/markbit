part of 'canvas_editor.dart';

extension _CanvasEditorActions on _CanvasEditorState {
  Future<void> _contextMenu(Offset local, Offset global) async {
    final hit = _nodeAt(view.toWorld(local), insideSection: false);
    final edge = hit == null ? _edgeAt(view.toWorld(local)) : null;
    if (hit != null && !controller.selection.contains(hit.id)) {
      controller.select(ids: controller.groupOf(hit));
    } else if (edge != null) {
      controller.select(edge: edge.id);
    }
    if (hit == null && edge == null) controller.select();
    final selected =
        controller.selection.isNotEmpty || controller.edgeId != null;
    final nodes = controller.selection.isNotEmpty;
    final locked =
        nodes &&
        controller.selection.every((id) => doc.byId[id]?.locked == true);
    await _openMenu(global: global, [
      if (!selected && writable) ...[
        const _MenuItem('Sticky note', LucideIcons.stickyNote),
        if (widget.onPickNote != null)
          const _MenuItem('Insert note', LucideIcons.filePlus),
        null,
      ],
      if (controller.selectedNode?.kind == CanvasKind.noteCard &&
          widget.onPreview != null)
        const _MenuItem('Preview', LucideIcons.eye, shortcut: 'Alt+Enter'),
      if (controller.selectedNode case final n? when _canConvert(n))
        const _MenuItem('Convert to note', LucideIcons.filePlus),
      if (nodes)
        const _MenuItem(
          'Zoom to selection',
          LucideIcons.scanSearch,
          shortcut: 'Shift+2',
        ),
      if (writable && selected && !_showInspector)
        const _MenuItem('Show properties', LucideIcons.slidersHorizontal),
      if (selected) ...[
        const _MenuItem('Copy', LucideIcons.copy, shortcut: 'Ctrl+C'),
        _MenuItem(
          'Cut',
          LucideIcons.scissors,
          shortcut: 'Ctrl+X',
          enabled: writable,
        ),
        _MenuItem(
          'Duplicate',
          LucideIcons.copyPlus,
          shortcut: 'Ctrl+D',
          enabled: writable,
        ),
      ],
      _MenuItem(
        'Paste',
        LucideIcons.clipboardPaste,
        shortcut: 'Ctrl+V',
        enabled: writable,
      ),
      null,
      if (nodes) ...[
        _MenuItem(
          'Group',
          LucideIcons.group,
          shortcut: 'Ctrl+G',
          enabled: writable && controller.canGroup,
        ),
        _MenuItem(
          'Ungroup',
          LucideIcons.ungroup,
          shortcut: 'Ctrl+Shift+G',
          enabled: writable && controller.canUngroup,
        ),
        _MenuItem(
          locked ? 'Unlock' : 'Lock',
          locked ? LucideIcons.lockOpen : LucideIcons.lock,
          enabled: writable,
        ),
        null,
        _MenuItem(
          'Bring to front',
          LucideIcons.bringToFront,
          shortcut: 'Ctrl+Shift+]',
          enabled: writable,
        ),
        _MenuItem(
          'Bring forward',
          LucideIcons.arrowUp,
          shortcut: 'Ctrl+]',
          enabled: writable,
        ),
        _MenuItem(
          'Send backward',
          LucideIcons.arrowDown,
          shortcut: 'Ctrl+[',
          enabled: writable,
        ),
        _MenuItem(
          'Send to back',
          LucideIcons.sendToBack,
          shortcut: 'Ctrl+Shift+[',
          enabled: writable,
        ),
        null,
      ],
      if (controller.selection.length > 1) ...[
        for (final (i, label) in canvasAlignLabels.indexed)
          _MenuItem(
            label,
            _alignIcons[i],
            enabled: writable && (i < 6 || controller.selection.length > 2),
          ),
        null,
      ],
      _MenuItem(
        'Select all',
        LucideIcons.boxSelect,
        shortcut: 'Ctrl+A',
        enabled: doc.nodes.isNotEmpty,
      ),
      _MenuItem(
        'Auto layout',
        LucideIcons.wandSparkles,
        enabled: writable && doc.nodes.length > 1,
      ),
      const _MenuItem('Copy as PNG', LucideIcons.clipboardCopy),
      if (selected) ...[
        null,
        _MenuItem(
          'Delete',
          LucideIcons.trash2,
          shortcut: 'Del',
          enabled: writable,
          danger: true,
        ),
      ],
    ]);
  }

  void _action(String action) {
    final template = CanvasTemplate.values
        .skip(1)
        .where((t) => t.label == action)
        .firstOrNull;
    if (template != null && writable) {
      final source = template.build(context.tr);
      controller.paste(
        source,
        view.toWorld(_usableArea.center) -
            source.bounds.size.center(Offset.zero),
      );
      controller.select();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit();
      });
      return;
    }
    final align = canvasAlignLabels.indexOf(action);
    if (align >= 0) {
      if (writable) controller.align(CanvasAlign.values[align]);
      return;
    }
    switch (action) {
      case 'Focus mode' || 'Exit focus mode':
        _toggleZen();
      case 'Show in link graph':
        widget.onGraph?.call();
      case 'Preview':
        final selected = controller.selectedNode;
        if (selected?.kind == CanvasKind.noteCard) {
          widget.onPreview?.call(selected!);
        }
      case 'Find on canvas':
        _openFind();
      case 'Show grid':
        refresh(() => showGrid = !showGrid);
      case 'Minimap':
        _toggleMinimap();
      case 'AI assistant':
        widget.onAi?.call();
      case 'Export and share':
        widget.onShare?.call();
      case 'Show properties':
        if (writable) _toggleInspector();
      case 'Sticky note':
        if (writable) _startNode(CanvasKind.sticky, local: cursor);
      case 'Insert note':
        if (writable) _insertNoteCard(local: cursor);
      case 'Convert to note':
        if (controller.selectedNode case final node?) _convert(node);
      case 'Select all':
        controller.select(ids: doc.byId.keys.toSet());
      case 'Undo':
        if (writable) controller.undo();
      case 'Redo':
        if (writable) controller.redo();
      case 'Copy':
        _copy();
      case 'Cut':
        if (writable) {
          _copy();
          controller.delete();
        }
      case 'Paste':
        if (writable) _paste();
      case 'Duplicate':
        if (writable) controller.duplicate();
      case 'Delete':
        if (writable) controller.delete();
      case 'Group':
        if (writable) controller.group(true);
      case 'Ungroup':
        if (writable) controller.group(false);
      case 'Lock / unlock' || 'Lock' || 'Unlock':
        if (writable) controller.lock();
      case 'Bring to front':
        if (writable) controller.order(true, all: true);
      case 'Bring forward':
        if (writable) controller.order(true);
      case 'Send backward':
        if (writable) controller.order(false);
      case 'Send to back':
        if (writable) controller.order(false, all: true);
      case 'Auto layout':
        if (writable) _layout();
      case 'Snap to grid':
        if (writable) {
          controller.commit(doc.copyWith(snapToGrid: !doc.snapToGrid));
        }
      case 'Import SQL…':
        if (writable) _importSql();
      case 'Export SQL…':
        _exportSql();
      case 'Export PNG':
        _export('png');
      case 'Export transparent PNG':
        _export('png', background: false);
      case 'Export SVG':
        _export('svg', background: false);
      case 'Copy as PNG':
        _export('png', copy: true, background: false);
      case 'Keyboard shortcuts':
        _shortcuts();
      case 'Zoom to fit':
        _fit();
      case 'Zoom to selection':
        _fit(selection: true);
      case '50%':
      case '100%':
      case '200%':
        _zoom(
          double.parse(action.replaceAll('%', '')) / 100,
          area.center(Offset.zero),
        );
    }
  }

  KeyEventResult _key(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space && focus.hasPrimaryFocus) {
      refresh(() => space = event is! KeyUpEvent);
      return KeyEventResult.handled;
    }
    // Ctrl+F also reaches here from the find field itself.
    if (mod &&
        key == LogicalKeyboardKey.keyF &&
        event is KeyDownEvent &&
        editing == null) {
      _openFind();
      return KeyEventResult.handled;
    }
    if (!focus.hasPrimaryFocus || event is KeyUpEvent || editing != null) {
      return KeyEventResult.ignored;
    }
    if (!mod &&
        shift &&
        key == LogicalKeyboardKey.keyF &&
        event is KeyDownEvent &&
        !widget.readOnly) {
      _toggleZen();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter &&
        HardwareKeyboard.instance.isAltPressed &&
        controller.selectedNode?.kind == CanvasKind.noteCard &&
        widget.onPreview != null) {
      if (event is KeyDownEvent) _action('Preview');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (flyout != null) {
        // First Escape only closes the variant tray; the tool stays.
        refresh(() => flyout = null);
      } else if (drag != null) {
        _cancel();
      } else if (_toning != null && _toning == _toneKey && _hasSelection) {
        refresh(() => _toning = null);
      } else if (finding) {
        _closeFind();
      } else if (zen) {
        _toggleZen();
      } else if (outlineOpen || libraryOpen || _showInspector) {
        refresh(() => outlineOpen = libraryOpen = false);
        if (inspectorOpen) _closeInspector();
      } else {
        controller.select();
        _choose(_Tool.select);
      }
      return KeyEventResult.handled;
    }
    if (!mod &&
        (event.character == '?' || key == LogicalKeyboardKey.slash && shift)) {
      _shortcuts();
      return KeyEventResult.handled;
    }
    if (mod &&
        (key == LogicalKeyboardKey.digit0 ||
            key == LogicalKeyboardKey.numpad0)) {
      _zoom(1, area.center(Offset.zero));
      return KeyEventResult.handled;
    }
    if (shift &&
        !mod &&
        (key == LogicalKeyboardKey.digit1 ||
            key == LogicalKeyboardKey.digit2)) {
      _fit(selection: key == LogicalKeyboardKey.digit2);
      return KeyEventResult.handled;
    }
    if (zen) {
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight) {
        _stepSection(key == LogicalKeyboardKey.arrowLeft ? -1 : 1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (!mod && !HardwareKeyboard.instance.isAltPressed) {
      if (writable && key == LogicalKeyboardKey.enter && _hasSelection) {
        final node = controller.selectedNode;
        if (node?.kind == CanvasKind.noteCard) {
          _openLinkedNote(node!);
        } else if (node != null || controller.edgeId != null) {
          _startEdit(node?.id ?? controller.edgeId!);
        }
        return KeyEventResult.handled;
      }
      final choice = _Tool.values
          .where((t) => t.key.toLowerCase() == key.keyLabel.toLowerCase())
          .firstOrNull;
      if (choice != null && !shift) {
        if (event is KeyDownEvent) _choose(choice);
        return KeyEventResult.handled;
      }
    }
    if (mod && key == LogicalKeyboardKey.keyA) {
      controller.select(ids: doc.byId.keys.toSet());
      return KeyEventResult.handled;
    }
    if (mod && key == LogicalKeyboardKey.keyC) {
      _copy();
      return KeyEventResult.handled;
    }
    if (!writable) return KeyEventResult.ignored;
    if (mod) {
      switch (key) {
        case LogicalKeyboardKey.keyZ:
          shift ? controller.redo() : controller.undo();
        case LogicalKeyboardKey.keyY:
          controller.redo();
        case LogicalKeyboardKey.keyD:
          controller.duplicate();
        case LogicalKeyboardKey.keyX:
          _action('Cut');
        case LogicalKeyboardKey.keyV:
          _paste();
        case LogicalKeyboardKey.keyG:
          controller.group(!shift);
        case LogicalKeyboardKey.keyB:
          _toggleBold();
        // Some systems report the character that Shift makes of the key.
        case LogicalKeyboardKey.bracketLeft || LogicalKeyboardKey.braceLeft:
          controller.order(false, all: shift);
        case LogicalKeyboardKey.bracketRight || LogicalKeyboardKey.braceRight:
          controller.order(true, all: shift);
        default:
          // Layouts with letters on the bracket keys, like the Turkish one,
          // use the same keys.
          final forward = event.physicalKey == PhysicalKeyboardKey.bracketRight;
          if (!forward &&
                  event.physicalKey != PhysicalKeyboardKey.bracketLeft ||
              key.keyLabel.isEmpty ||
              key.keyLabel.codeUnitAt(0) < 128) {
            return KeyEventResult.ignored;
          }
          controller.order(forward, all: shift);
      }
      return KeyEventResult.handled;
    }
    final direction = switch (key) {
      LogicalKeyboardKey.arrowLeft => const Offset(-1, 0),
      LogicalKeyboardKey.arrowRight => const Offset(1, 0),
      LogicalKeyboardKey.arrowUp => const Offset(0, -1),
      LogicalKeyboardKey.arrowDown => const Offset(0, 1),
      _ => null,
    };
    if (direction != null) {
      if (controller.selection.isNotEmpty) {
        controller.nudge(direction * (shift ? 10 : 1));
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      controller.delete();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _toggleBold() {
    final nodes = [
      for (final n in controller.selectedNodes)
        if (n.kind.isLabelled && !n.locked) n,
    ];
    if (nodes.isEmpty) return;
    final bold = !nodes.every((n) => n.bold);
    controller.restyle({
      for (final n in nodes) n.id,
    }, (s) => s.copyWith(bold: bold));
  }

  void _openFind() {
    if (finding) {
      findBar.currentState?.focus();
      return;
    }
    refresh(() {
      presenting = null;
      finding = true;
      outlineOpen = libraryOpen = false;
      flyout = null;
    });
  }

  void _closeFind() {
    refresh(() => finding = false);
    focus.requestFocus();
  }

  void _zoom(double zoom, Offset around) {
    _stopAnimation();
    final next = zoom.clamp(.1, 4.0);
    controller.view(
      CanvasViewport(offset: around - view.toWorld(around) * next, zoom: next),
    );
  }

  void _stopAnimation() {
    if (!_animation.isAnimating) return;
    _animation.stop();
    controller.endGesture();
  }

  void _scroll(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _stopAnimation();
      if (mod || space) {
        _zoom(
          view.zoom * math.exp(-event.scrollDelta.dy / 380),
          _screen(event),
        );
      } else {
        final delta = event.scrollDelta;
        controller.view(
          CanvasViewport(
            offset:
                view.offset - (shift ? Offset(delta.dy + delta.dx, 0) : delta),
            zoom: view.zoom,
          ),
        );
      }
    });
  }

  void _pinchStart(PointerPanZoomStartEvent event) {
    _stopAnimation();
    pinchView = view;
    pinchOrigin = _screen(event);
  }

  void _pinchUpdate(PointerPanZoomUpdateEvent event) {
    final initial = pinchView, origin = pinchOrigin;
    if (initial == null || origin == null) return;
    final z = (initial.zoom * event.scale).clamp(.1, 4.0);
    controller.view(
      CanvasViewport(
        offset: origin + event.pan - initial.toWorld(origin) * z,
        zoom: z,
      ),
    );
  }

  /// [beside] leaves room for the open properties panel.
  void _fit({
    bool selection = false,
    bool animate = true,
    Rect? around,
    bool beside = true,
  }) {
    _stopAnimation();
    final bounds =
        around ?? (selection ? controller.selectedDocument.bounds : doc.bounds);
    if (bounds.isEmpty && selection) return;
    if (around == null && presenting != null) refresh(() => presenting = null);
    final begin = view;
    final fitted = !selection && around == null;
    _fitAround = fitted ? null : bounds;
    _fitBeside = beside && _showInspector;
    _pushed = null;
    void show(double t) {
      // The space can still change on the way: focus mode closes the sidebar.
      final available = beside ? _usableArea : _fitArea;
      final target = fitCanvas(
        bounds,
        available.size,
        maximum: zen && presenting != null ? 2.0 : 1.0,
        padding: math.min(48, available.shortestSide / 5),
      );
      controller.view(
        CanvasViewport(
          offset: Offset.lerp(
            begin.offset,
            target.offset + available.topLeft,
            t,
          )!,
          zoom: begin.zoom + (target.zoom - begin.zoom) * t,
        ),
        fitted: fitted,
      );
      _fitView = view;
    }

    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      show(1);
    } else {
      _animate(show);
    }
  }

  Future<bool> _animate(ValueChanged<double> frame) async {
    _animation.stop();
    final animation = _animation;
    void update() => frame(Motion.out.transform(animation.value));
    animation.addListener(update);
    try {
      await animation.forward(from: 0).orCancel;
      return true;
    } on TickerCanceled {
      return false;
    } finally {
      animation.removeListener(update);
    }
  }

  Future<void> _layout() async {
    _stopAnimation();
    final before = doc;
    final arranged = layoutCanvas(before, controller.selection);
    if (identical(before, arranged)) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.commit(arranged);
      return;
    }
    controller.beginGesture();
    final finished = await _animate(
      (t) => controller.move({
        for (final n in arranged.nodes)
          if (before.byId[n.id]!.rect != n.rect)
            n.id: Rect.lerp(before.byId[n.id]!.rect, n.rect, t)!,
      }),
    );
    if (finished && mounted) controller.endGesture();
  }

  void _copy() {
    final subset = controller.selectedDocument;
    if (subset.nodes.isEmpty) return;
    final outline = _withNoteContent(subset).outline(context.tr);
    _canvasClipboard = (document: subset, text: outline);
    Clipboard.setData(ClipboardData(text: outline));
  }

  Future<void> _paste() async {
    final at = view.toWorld(
      cursor == Offset.zero ? area.center(Offset.zero) : cursor,
    );
    final value = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || !writable) return;
    final text = value?.text;
    final internal = _canvasClipboard;
    if (internal != null && text == internal.text) {
      controller.paste(internal.document, at);
    } else if (text != null && text.trim().isNotEmpty) {
      controller.insert(canvasNewNode(CanvasKind.text, at, title: text));
    } else {
      // A screenshot or copied picture: the clipboard holds only an image.
      Uint8List? bytes;
      try {
        bytes = await Pasteboard.image;
      } on Exception {
        bytes = null;
      }
      if (bytes case final image? when mounted && writable) {
        await _insertImages([() async => image]);
      }
    }
  }

  static const _imageTypes = ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'];

  /// Pictures the app cannot show; taken anyway to say so instead of opening
  /// them as text.
  static const _otherImages = [
    'svg',
    'tif',
    'tiff',
    'heic',
    'heif',
    'avif',
    'ico',
    'psd',
  ];

  /// Pictures dropped on the board stay on it.
  Widget _dropZone(Widget child) {
    String type(String path) => path.split('.').last.toLowerCase();
    return FileDropZone(
      enabled: writable,
      title: 'Drop to add to the canvas',
      hint: 'Images land where you drop them. Markdown files open as notes.',
      outlined: true,
      takes: (path) =>
          _imageTypes.contains(type(path)) || _otherImages.contains(type(path)),
      onFiles: (paths, position) => _insertImages([
        for (final path in paths)
          () async {
            if (!_imageTypes.contains(type(path))) {
              throw const FormatException(
                'Use a PNG, JPEG, WebP, GIF or BMP image.',
              );
            }
            final file = File(path);
            if (await file.length() > 128 * 1024 * 1024) {
              throw const FormatException(
                'Choose an image smaller than 10 MB.',
              );
            }
            return file.readAsBytes();
          },
      ], local: box?.globalToLocal(position)),
      child: child,
    );
  }

  /// Adds pictures at [local] or the pointer, each in its own proportions
  /// and all as one step to undo.
  Future<void> _insertImages(
    List<Future<Uint8List> Function()> sources, {
    Offset? local,
  }) async {
    final original = controller;
    final at = view.toWorld(
      local ?? (cursor == Offset.zero ? _usableArea.center : cursor),
    );
    final images = <(String, Size)>[];
    String? problem;
    for (final read in sources) {
      try {
        // Rejects damaged files and makes large photos smaller.
        final uri = await NoteImageService.embed(await read());
        final data = uri.substring(uri.indexOf(',') + 1);
        images.add((data, await _imageSize(base64Decode(data))));
      } on FormatException catch (error) {
        problem = error.message;
      } on Exception {
        problem = 'Could not open the image.';
      }
    }
    if (!mounted || !writable || controller != original) return;
    if (problem != null) showToast(context, context.tr(problem));
    if (images.isEmpty) return;
    const gap = 24.0;
    final origin = at - images.first.$2.center(Offset.zero);
    var x = 0.0, y = 0.0, row = 0.0;
    final added = <CanvasNode>[];
    for (final (i, (data, size)) in images.indexed) {
      if (i > 0 && i % 3 == 0) {
        x = 0;
        y += row + gap;
        row = 0;
      }
      final rect = (origin + Offset(x, y)) & size;
      added.add(
        canvasNewNode(
          CanvasKind.image,
          rect.topLeft,
          rect: rect,
        ).copyWith(image: data, parent: controller.parentAt(rect.center)),
      );
      x += size.width + gap;
      row = math.max(row, size.height);
    }
    _choose(_Tool.select);
    controller.commit(doc.copyWith(nodes: [...doc.nodes, ...added]));
    controller.select(ids: {for (final n in added) n.id});
    if (added.length > 1) _fit(selection: true);
  }

  /// How large a picture starts out on the board.
  Future<Size> _imageSize(Uint8List bytes) async {
    const longest = 360.0;
    final codec = await instantiateImageCodec(
      bytes,
      targetWidth: longest.toInt(),
      allowUpscaling: false,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      final size = Size(image.width.toDouble(), image.height.toDouble());
      image.dispose();
      final scale = size.longestSide > longest
          ? longest / size.longestSide
          : math.max(1.0, 48 / size.longestSide);
      return size * scale;
    } finally {
      codec.dispose();
    }
  }

  Future<void> _pickImage() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: _imageTypes,
      );
      if (!mounted || file == null) return;
      await _insertImages([file.readAsBytes], local: _usableArea.center);
    } on Exception {
      if (mounted) showToast(context, context.tr('Could not open the image.'));
    }
  }

  Future<void> _importSql() async {
    final source = TextEditingController();
    final sql = await showAppDialog<String>(
      context: context,
      builder: (context) {
        final p = context.palette;
        return AppDialog(
          icon: LucideIcons.fileInput,
          title: context.tr('Import SQL'),
          subtitle: context.tr(
            'Paste CREATE TABLE statements. Keys and references become relationships.',
          ),
          width: 620,
          content: TextField(
            contextMenuBuilder: fieldMenu,
            key: const ValueKey('canvas-sql-input'),
            controller: source,
            autofocus: true,
            minLines: 10,
            maxLines: 16,
            style: TextStyle(
              fontFamily: AppTheme.monoFallback.first,
              fontFamilyFallback: AppTheme.monoFallback,
              fontSize: Fs.small,
              height: 1.5,
              color: p.text,
            ),
            decoration: InputDecoration(
              hintText:
                  'CREATE TABLE users (\n  id INTEGER PRIMARY KEY,\n  email TEXT NOT NULL UNIQUE\n);',
              filled: true,
              fillColor: p.codeBg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide(color: p.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide(color: p.border),
              ),
            ),
          ),
          actions: [
            const DialogCancelButton(),
            FilledButton(
              key: const ValueKey('canvas-sql-import'),
              onPressed: () => Navigator.pop(context, source.text),
              child: Text(context.tr('Import')),
            ),
          ],
        );
      },
    );
    source.dispose();
    if (sql == null || !mounted) return;
    final result = importCanvasSql(sql);
    if (result.document.nodes.isNotEmpty) {
      final at = doc.nodes.isEmpty
          ? const Offset(50, 80)
          : Offset(doc.bounds.right + 100, doc.bounds.top);
      controller.paste(result.document, at);
      _fit();
    }
    showToast(
      context,
      context.tr('Imported {tables} tables · {skipped} skipped', {
        'tables': result.document.nodes.length,
        'skipped': result.skipped,
      }),
    );
  }

  Future<void> _exportSql() async {
    var dialect = CanvasSqlDialect.postgres;
    final source = controller.selection.isEmpty
        ? doc
        : controller.selectedDocument;
    final choice = await showAppDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final p = context.palette;
          final preview = exportCanvasSql(source, dialect);
          return AppDialog(
            icon: LucideIcons.fileOutput,
            title: context.tr('Export SQL'),
            width: 620,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Sp.md,
              children: [
                SegmentedButton<CanvasSqlDialect>(
                  showSelectedIcon: false,
                  segments: [
                    for (final d in CanvasSqlDialect.values)
                      ButtonSegment(value: d, label: Text(d.label)),
                  ],
                  selected: {dialect},
                  onSelectionChanged: (v) => setState(() => dialect = v.first),
                ),
                Container(
                  constraints: const BoxConstraints(maxHeight: 320),
                  decoration: BoxDecoration(
                    color: p.codeBg,
                    borderRadius: BorderRadius.circular(Rad.md),
                    border: Border.all(color: p.border),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(Sp.md),
                    child: SelectableText(
                      contextMenuBuilder: fieldMenu,
                      preview.isEmpty
                          ? context.tr('No tables to export.')
                          : preview,
                      style: TextStyle(
                        fontFamily: AppTheme.monoFallback.first,
                        fontFamilyFallback: AppTheme.monoFallback,
                        fontSize: Fs.small,
                        height: 1.5,
                        color: preview.isEmpty ? p.textMuted : p.text,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton.icon(
                onPressed: preview.isEmpty
                    ? null
                    : () => Navigator.pop(context, 'copy'),
                icon: const Icon(LucideIcons.copy, size: 15),
                label: Text(context.tr('Copy')),
              ),
              FilledButton.icon(
                onPressed: preview.isEmpty
                    ? null
                    : () => Navigator.pop(context, 'save'),
                icon: const Icon(LucideIcons.download, size: 15),
                label: Text(context.tr('Save .sql')),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || choice == null) return;
    final sql = exportCanvasSql(source, dialect);
    if (sql.isEmpty) {
      showToast(context, context.tr('No tables to export.'));
      return;
    }
    try {
      if (choice == 'copy') {
        await Clipboard.setData(ClipboardData(text: sql));
        if (mounted) showToast(context, context.tr('Copied to clipboard'));
      } else {
        await saveCanvasFile(
          widget.title,
          'sql',
          Uint8List.fromList(utf8.encode(sql)),
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        showToast(
          context,
          context.tr('Export failed: {error}', {
            'error': friendlyError(context, error),
          }),
        );
      }
    }
  }

  Future<void> _export(
    String extension, {
    bool copy = false,
    bool background = true,
  }) async {
    final palette = context.palette;
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final entire = doc;
    var source = controller.selection.isEmpty && controller.edgeId == null
        ? entire
        : controller.selectedDocument;
    if (!copy && !identical(source, entire)) {
      final selection = await showAppDialog<bool>(
        context: context,
        builder: (context) => AppDialog(
          icon: LucideIcons.imageDown,
          title: context.tr('Export canvas'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: Sp.xs,
            children: [
              DialogListItem(
                leading: const Icon(LucideIcons.maximize),
                title: Text(context.tr('Whole canvas')),
                subtitle: Text(context.tr('Everything on the board')),
                onTap: () => Navigator.pop(context, false),
              ),
              DialogListItem(
                leading: const Icon(LucideIcons.squareDashedMousePointer),
                title: Text(context.tr('Selection')),
                subtitle: Text(context.tr('Only the selected items')),
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      );
      if (selection == null || !mounted) return;
      if (!selection) source = entire;
    }
    // Too large for a sharp 2× PNG: offer 1× or SVG instead of failing.
    var scale = 2.0;
    if (extension == 'png' && !canvasPngFits(source)) {
      final small = canvasPngFits(source, scale: 1);
      final choice = await showAppDialog<String>(
        context: context,
        builder: (context) => AppDialog(
          icon: LucideIcons.imageDown,
          title: context.tr('The canvas is too large to export at 2×.'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: Sp.xs,
            children: [
              if (small)
                DialogListItem(
                  leading: const Icon(LucideIcons.image),
                  title: Text(context.tr('Export at 1×')),
                  subtitle: Text(context.tr('A PNG at normal size')),
                  onTap: () => Navigator.pop(context, 'png'),
                ),
              DialogListItem(
                leading: const Icon(LucideIcons.fileCode),
                title: Text(context.tr('Export as SVG')),
                subtitle: Text(context.tr('Sharp at any size')),
                onTap: () => Navigator.pop(context, 'svg'),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      if (choice == 'svg') {
        await _export('svg', background: background);
        return;
      }
      scale = 1;
    }
    try {
      source = _withNoteContent(source);
      final bytes = extension == 'svg'
          ? Uint8List.fromList(
              utf8.encode(
                await canvasSvg(
                  source,
                  palette,
                  assets,
                  background: background,
                  fontFamily: font,
                ),
              ),
            )
          : await canvasPng(
              source,
              palette,
              assets,
              background: background,
              fontFamily: font,
              scale: scale,
            );
      if (!mounted) return;
      if (copy) {
        await _copyPngOrSave(bytes);
      } else {
        final path = await saveCanvasFile(widget.title, extension, bytes);
        if (path != null && mounted) {
          showToast(context, context.tr('Exported to {path}', {'path': path}));
        }
      }
    } on Exception catch (error) {
      if (mounted) {
        showToast(
          context,
          context.tr('Export failed: {error}', {
            'error': friendlyError(context, error),
          }),
        );
      }
    }
  }

  Future<void> _copyPngOrSave(Uint8List bytes) async {
    if (Platform.isWindows ||
        Platform.isMacOS ||
        Platform.isAndroid ||
        Platform.isIOS) {
      try {
        await Pasteboard.writeImage(bytes);
        if (mounted) showToast(context, context.tr('Copied to clipboard'));
        return;
      } on Exception {
        if (!mounted) return;
      }
    }
    await saveCanvasFile(widget.title, 'png', bytes);
  }

  Future<void> _shortcuts() => showAppDialog<void>(
    context: context,
    builder: (context) {
      Widget group(String title, List<(String, String)> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.xs),
            child: Text(
              context.tr(title),
              style: TextStyle(
                color: context.palette.textMuted,
                fontSize: Fs.caption,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final (label, key) in rows) _shortcut(label, key),
        ],
      );
      return AppDialog(
        icon: LucideIcons.keyboard,
        title: context.tr('Keyboard shortcuts'),
        width: 640,
        content: LayoutBuilder(
          builder: (context, box) {
            final tools = Column(
              children: [
                group('Tools', [
                  for (final t in _Tool.values) (t.label, t.key),
                ]),
                group('Edit', const [
                  ('Edit label', 'Double-click'),
                  ('Bold', 'Ctrl + B'),
                  ('Copy', 'Ctrl + C'),
                  ('Cut', 'Ctrl + X'),
                  ('Paste', 'Ctrl + V'),
                  ('Duplicate', 'Ctrl + D'),
                  ('Delete', 'Del'),
                  ('Undo', 'Ctrl + Z'),
                  ('Redo', 'Ctrl + Shift + Z'),
                ]),
              ],
            );
            final actions = Column(
              children: [
                group('View', const [
                  ('Focus mode', 'Shift + F'),
                  ('Preview', 'Alt + Enter'),
                  ('Previous', '←'),
                  ('Next', '→'),
                  ('Pan', 'Space + Drag'),
                  ('Zoom', 'Ctrl + Scroll'),
                  ('Zoom to fit', 'Shift + 1'),
                  ('Zoom to selection', 'Shift + 2'),
                  ('100%', 'Ctrl + 0'),
                  ('Find on canvas', 'Ctrl + F'),
                  ('Keyboard shortcuts', '?'),
                ]),
                group('Selection', const [
                  ('Select all', 'Ctrl + A'),
                  ('Add to selection', 'Shift + Click'),
                  ('Move selection', '← ↑ ↓ →'),
                  ('Move selection further', 'Shift + ← ↑ ↓ →'),
                  ('Duplicate while dragging', 'Alt + Drag'),
                  ('Group', 'Ctrl + G'),
                  ('Ungroup', 'Ctrl + Shift + G'),
                  ('Bring to front', 'Ctrl + Shift + ]'),
                  ('Bring forward', 'Ctrl + ]'),
                  ('Send backward', 'Ctrl + ['),
                  ('Send to back', 'Ctrl + Shift + ['),
                ]),
              ],
            );
            if (box.maxWidth < 440) return Column(children: [tools, actions]);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Sp.xl,
              children: [
                Expanded(child: tools),
                Expanded(child: actions),
              ],
            );
          },
        ),
      );
    },
  );

  Widget _shortcut(String label, String key) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.tr(label),
              style: TextStyle(fontSize: Fs.small, color: p.text),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: p.hover,
              borderRadius: BorderRadius.circular(Rad.xs),
              border: Border.all(color: p.border),
            ),
            child: Text(
              canvasKeys(context.tr(key)),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ),
        ],
      ),
    );
  }
}
