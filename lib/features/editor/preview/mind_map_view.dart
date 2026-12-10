import 'dart:math' as math;

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../domain/visual_block.dart';

/// The topics under the map's title. A single top-level topic that only
/// repeats the title (a common shape for pasted or AI-written maps) is
/// folded into the root so the map does not open with the same node twice.
List<VisualItem> mindMapTopics(VisualBlock block) {
  final items = block.items;
  final roots = items.where((i) => i.depth == 0).length;
  if (roots == 1 &&
      items.first.label.trim().toLowerCase() ==
          block.title.trim().toLowerCase()) {
    return [
      for (final item in items.skip(1))
        VisualItem(item.label, depth: math.max(0, item.depth - 1)),
    ];
  }
  return items;
}

/// Left-to-right tree: the title is the root, each column one level, every
/// node sized to its own text and centred on its children.
class MindMapLayout {
  MindMapLayout(VisualBlock block, {required TextStyle style}) {
    final topics = mindMapTopics(block);
    final labels = [block.title, for (final t in topics) t.label];
    levels = [0, for (final t in topics) t.depth + 1];
    parents = [-1];
    final latest = <int, int>{0: 0};
    for (var i = 1; i < levels.length; i++) {
      parents.add(latest[levels[i] - 1] ?? 0);
      latest[levels[i]] = i;
    }
    final children = List.generate(labels.length, (_) => <int>[]);
    for (var i = 1; i < parents.length; i++) {
      children[parents[i]].add(i);
    }
    // Every node inherits the colour of the top-level branch it sits on.
    branch = List.filled(labels.length, -1);
    var branches = 0;
    for (var i = 1; i < labels.length; i++) {
      branch[i] = levels[i] == 1 ? branches++ : branch[parents[i]];
    }

    painters = [
      for (var i = 0; i < labels.length; i++)
        TextPainter(
          text: TextSpan(
            text: labels[i],
            style: style.copyWith(
              fontSize: switch (levels[i]) {
                0 => 14.5,
                1 => 13,
                _ => 12.5,
              },
              fontWeight: switch (levels[i]) {
                0 => FontWeight.w600,
                1 => FontWeight.w500,
                _ => FontWeight.w400,
              },
              height: 1.3,
            ),
          ),
          maxLines: 3,
          ellipsis: '…',
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: (levels[i] == 0 ? 220 : 200) - 2 * padX),
    ];
    sizes = [
      for (var i = 0; i < labels.length; i++)
        Size(
          (painters[i].width + 2 * padX).clamp(56, 240).ceilToDouble(),
          painters[i].height + 2 * (levels[i] == 0 ? padY + 3 : padY),
        ),
    ];

    final depth = levels.reduce(math.max);
    final columns = List.filled(depth + 1, 0.0);
    for (var i = 0; i < labels.length; i++) {
      columns[levels[i]] = math.max(columns[levels[i]], sizes[i].width);
    }
    final x = <double>[0];
    for (var l = 1; l <= depth; l++) {
      x.add(x[l - 1] + columns[l - 1] + gapX);
    }

    final centers = List.filled(labels.length, 0.0);
    var cursor = 0.0;
    var lastBranch = -2;
    double place(int i) {
      if (children[i].isEmpty) {
        // A little more air between branches than between siblings.
        if (lastBranch != -2 && branch[i] != lastBranch) cursor += gapY;
        lastBranch = branch[i];
        centers[i] = cursor + sizes[i].height / 2;
        cursor += sizes[i].height + gapY;
        return centers[i];
      }
      final ys = children[i].map(place).toList();
      return centers[i] = (ys.first + ys.last) / 2;
    }

    place(0);
    final placed = [
      for (var i = 0; i < labels.length; i++)
        Rect.fromLTWH(
          x[levels[i]],
          centers[i] - sizes[i].height / 2,
          sizes[i].width,
          sizes[i].height,
        ),
    ];
    // Parents taller than their children's span can poke out at the top.
    final top = placed.map((r) => r.top).reduce(math.min);
    final bottom = placed.map((r) => r.bottom).reduce(math.max);
    rects = [for (final r in placed) r.shift(Offset(0, -top))];
    size = Size(x[depth] + columns[depth], bottom - top);
  }

  static const padX = 12.0, padY = 8.0, gapX = 52.0, gapY = 10.0;

  late final List<int> levels, parents, branch;
  late final List<TextPainter> painters;
  late final List<Size> sizes;
  late final List<Rect> rects;
  late final Size size;

  void dispose() {
    for (final p in painters) {
      p.dispose();
    }
  }
}

List<Color> _branchColors(AppPalette p) => [
  p.accent,
  p.success,
  p.warning,
  p.synKeyword,
  p.synString,
  p.synFunction,
];

TextStyle _nodeStyle(BuildContext context) => TextStyle(
  color: context.palette.text,
  fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
);

class _MindMapPainter extends CustomPainter {
  _MindMapPainter(this.layout, this.palette, {this.scale = 1});
  final MindMapLayout layout;
  final AppPalette palette;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final colors = _branchColors(p);
    Color tint(int i) => layout.branch[i] < 0
        ? p.accent
        : colors[layout.branch[i] % colors.length];
    canvas.save();
    canvas.scale(scale);
    final rects = layout.rects;
    for (var i = 1; i < rects.length; i++) {
      final a = rects[layout.parents[i]].centerRight;
      final b = rects[i].centerLeft;
      final bend = (b.dx - a.dx) * .5;
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(a.dx + bend, a.dy, b.dx - bend, b.dy, b.dx, b.dy),
        Paint()
          ..color = tint(i).withValues(alpha: layout.levels[i] == 1 ? .7 : .5)
          ..strokeWidth = layout.levels[i] == 1 ? 1.8 : 1.3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }
    for (var i = 0; i < rects.length; i++) {
      final level = layout.levels[i];
      final color = tint(i);
      final rrect = RRect.fromRectAndRadius(
        rects[i],
        Radius.circular(level == 0 ? Rad.lg : Rad.md),
      );
      final fill = switch (level) {
        0 => Color.alphaBlend(color.withValues(alpha: .22), p.editorBg),
        1 => Color.alphaBlend(color.withValues(alpha: .12), p.editorBg),
        _ => p.editorBg,
      };
      canvas.drawRRect(rrect, Paint()..color = fill);
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = level == 0
              ? color.withValues(alpha: .75)
              : level == 1
              ? color.withValues(alpha: .45)
              : p.border
          ..style = PaintingStyle.stroke
          ..strokeWidth = level == 0 ? 1.4 : 1,
      );
      if (level >= 2) {
        // A small branch-coloured dot keeps deep topics tied to their branch.
        canvas.drawCircle(
          rects[i].centerLeft,
          2.6,
          Paint()..color = color.withValues(alpha: .8),
        );
      }
      final text = layout.painters[i];
      text.paint(
        canvas,
        Offset(
          rects[i].left + (rects[i].width - text.width) / 2,
          rects[i].center.dy - text.height / 2,
        ),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MindMapPainter old) =>
      old.layout != layout || old.scale != scale || old.palette != palette;
}

/// Inline mind map: shrinks to fit the note's width (down to a readable
/// minimum) and scrolls sideways with a visible bar beyond that.
class MindMapView extends StatefulWidget {
  const MindMapView({super.key, required this.block});
  final VisualBlock block;

  @override
  State<MindMapView> createState() => _MindMapViewState();
}

class _MindMapViewState extends State<MindMapView> {
  final _scroll = ScrollController();
  MindMapLayout? _layout;
  Object? _key;

  MindMapLayout _layoutFor(BuildContext context) {
    final style = _nodeStyle(context);
    final key = (widget.block.json, style);
    if (_layout == null || _key != key) {
      _layout?.dispose();
      _layout = MindMapLayout(widget.block, style: style);
      _key = key;
    }
    return _layout!;
  }

  @override
  void dispose() {
    _layout?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  static const _minScale = .62;
  static const _pad = 20.0;

  @override
  Widget build(BuildContext context) {
    final layout = _layoutFor(context);
    final palette = context.palette;
    return Semantics(
      label: '${widget.block.title}: ${widget.block.input}',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = math.max(1.0, constraints.maxWidth - 2 * _pad);
          final scale = (room / layout.size.width).clamp(_minScale, 1.0);
          final shown = layout.size * scale;
          final map = RepaintBoundary(
            child: CustomPaint(
              size: shown,
              painter: _MindMapPainter(layout, palette, scale: scale),
            ),
          );
          if (shown.width <= room + .5) {
            return Padding(
              padding: const EdgeInsets.all(_pad),
              child: Center(child: map),
            );
          }
          return ScrollConfiguration(
            // Mouse drag pans too, like a canvas.
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(_pad, _pad, _pad, _pad + 6),
                child: map,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The whole map on a pannable, zoomable canvas.
Future<void> showMindMapViewer(BuildContext context, VisualBlock block) =>
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => _MindMapViewer(block: block),
    );

class _MindMapViewer extends StatefulWidget {
  const _MindMapViewer({required this.block});
  final VisualBlock block;

  @override
  State<_MindMapViewer> createState() => _MindMapViewerState();
}

class _MindMapViewerState extends State<_MindMapViewer> {
  final _view = TransformationController();
  MindMapLayout? _layout;
  Size? _viewport;

  @override
  void dispose() {
    _layout?.dispose();
    _view.dispose();
    super.dispose();
  }

  static const _margin = 48.0;

  void _fit() {
    final viewport = _viewport, layout = _layout;
    if (viewport == null || layout == null) return;
    final content = layout.size + const Offset(2 * _margin, 2 * _margin);
    final s = math.min(
      1.25,
      math.min(
        viewport.width / content.width,
        viewport.height / content.height,
      ),
    );
    final dx = (viewport.width - content.width * s) / 2;
    final dy = (viewport.height - content.height * s) / 2;
    _view.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  void _zoom(double factor) {
    final viewport = _viewport;
    if (viewport == null) return;
    final current = _view.value.getMaxScaleOnAxis();
    final target = (current * factor).clamp(.2, 3.0);
    final f = target / current;
    final c = viewport.center(Offset.zero);
    _view.value = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(f, f, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1)
      ..multiply(_view.value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final screen = MediaQuery.sizeOf(context);
    _layout ??= MindMapLayout(widget.block, style: _nodeStyle(context));
    final layout = _layout!;
    return Dialog(
      backgroundColor: p.editorBg,
      insetPadding: const EdgeInsets.all(Sp.xl),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Rad.dialog),
        side: BorderSide(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(1280, screen.width * .92),
        height: math.min(860, screen.height * .88),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: Density.toolbar,
              padding: const EdgeInsets.only(left: Sp.lg, right: Sp.sm),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: p.border)),
              ),
              child: Row(
                spacing: Sp.sm,
                children: [
                  Icon(LucideIcons.listTree, size: 16, color: p.accent),
                  Expanded(
                    child: Text(
                      widget.block.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AppIconButton(
                    key: const ValueKey('mindmap-zoom-out'),
                    icon: LucideIcons.zoomOut,
                    tooltip: context.tr('Zoom out'),
                    onPressed: () => _zoom(1 / 1.25),
                  ),
                  AppIconButton(
                    key: const ValueKey('mindmap-fit'),
                    icon: LucideIcons.scan,
                    tooltip: context.tr('Fit to screen'),
                    onPressed: _fit,
                  ),
                  AppIconButton(
                    key: const ValueKey('mindmap-zoom-in'),
                    icon: LucideIcons.zoomIn,
                    tooltip: context.tr('Zoom in'),
                    onPressed: () => _zoom(1.25),
                  ),
                  const SizedBox(width: Sp.xs),
                  AppIconButton(
                    icon: LucideIcons.x,
                    tooltip: context.tr('Close'),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final first = _viewport == null;
                  _viewport = constraints.biggest;
                  if (first) _fit();
                  return ColoredBox(
                    color: p.codeBg,
                    child: InteractiveViewer(
                      transformationController: _view,
                      constrained: false,
                      minScale: .2,
                      maxScale: 3,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: Padding(
                        padding: const EdgeInsets.all(_margin),
                        child: CustomPaint(
                          size: layout.size,
                          painter: _MindMapPainter(layout, p),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Sp.lg,
                vertical: Sp.sm,
              ),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: Text(
                context.tr('Drag to move · scroll or pinch to zoom'),
                style: TextStyle(color: p.textFaint, fontSize: Fs.caption),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
