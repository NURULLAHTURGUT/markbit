import '../../core/theme/app_theme.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import 'canvas_geometry.dart';
import 'canvas_library.dart';
import 'canvas_model.dart';
import 'canvas_text.dart';

Color canvasTone(AppPalette p, CanvasTone tone) => switch (tone) {
  CanvasTone.none => const Color(0x00000000),
  CanvasTone.neutral => p.textMuted,
  CanvasTone.blue => p.info,
  CanvasTone.violet => p.synType,
  CanvasTone.green => p.successFg,
  CanvasTone.amber => p.warning,
  CanvasTone.red => p.errorFg,
  CanvasTone.pink => p.synKeyword,
};

Color canvasFill(AppPalette p, CanvasNode n) {
  if (n.style.fill == CanvasTone.none) return const Color(0x00000000);
  if (n.style.fill == CanvasTone.neutral) {
    // The dark grounds are too close to each other to tell a box apart.
    return p.isDark
        ? Color.lerp(p.bgSecondary, p.textFaint, .12)!
        : p.bgSecondary;
  }
  final color = canvasTone(p, n.style.fill);
  return Color.alphaBlend(
    color.withValues(
      alpha: n.style.solid
          ? .48
          : n.kind == CanvasKind.sticky
          ? .26
          : .14,
    ),
    p.bgSecondary,
  );
}

Color canvasBorder(AppPalette p, CanvasNode n) {
  if (n.style.stroke != CanvasTone.neutral) {
    return canvasTone(p, n.style.stroke);
  }
  if (n.style.fill != CanvasTone.neutral &&
      n.style.fill != CanvasTone.none &&
      n.kind != CanvasKind.section) {
    return Color.alphaBlend(
      canvasTone(p, n.style.fill).withValues(alpha: .36),
      p.border,
    );
  }
  // The interface's hairline colour is too faint for the outline of a shape.
  final strength = n.style.pattern != CanvasStroke.solid
      ? .62
      : n.kind == CanvasKind.section
      ? .38
      : p.isDark
      ? .5
      : .42;
  return Color.lerp(p.border, p.textFaint, strength)!;
}

/// Lines and pen strokes are drawn heavier than outlines of the same width.
double canvasStrokeWidth(CanvasNode n) =>
    n.kind.isLine ? 1 + n.style.width * 1.2 : n.style.width;

/// The colour of a node's title.
Color canvasInk(AppPalette p, CanvasNode n) =>
    n.style.ink.index <= CanvasTone.neutral.index
    ? p.text
    : canvasTone(p, n.style.ink);

/// Where the painter draws the label of [edge].
Rect canvasLabelRect(CanvasEdge edge, Offset center, String? fontFamily) {
  final text = TextPainter(
    text: TextSpan(
      text: edge.label,
      style: TextStyle(
        fontSize: Fs.caption,
        fontWeight: FontWeight.w500,
        height: 1.25,
        fontFamily: fontFamily,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: _labelWidth);
  final size = text.size + _labelPadding;
  text.dispose();
  return Rect.fromCenter(
    center: center,
    width: size.width,
    height: size.height,
  );
}

const _labelWidth = 170.0;
const _labelPadding = Offset(13, 6);

class CanvasAssets extends ChangeNotifier {
  CanvasAssets({this.maxImageWidth = 1600});

  /// Widest decode for pictures; thumbnails need far fewer pixels.
  final int maxImageWidth;

  final images = <String, ui.Image>{};
  final brands = <String, PictureInfo>{};
  final _pending = <String, Future<void>>{};
  final _paragraphs = <Object, TextPainter>{};

  TextPainter paragraph(Object key, TextPainter Function() create) {
    final existing = _paragraphs.remove(key);
    final result = _paragraphs[key] = existing ?? create();
    if (_paragraphs.length > 2048) {
      _paragraphs.remove(_paragraphs.keys.first)?.dispose();
    }
    return result;
  }

  bool _disposed = false;
  List<CanvasNode>? _loadingNodes;
  Future<void>? _loading;

  Future<void> load(CanvasDocument doc) {
    if (identical(_loadingNodes, doc.nodes)) return _loading!;
    _loadingNodes = doc.nodes;
    return _loading = _load(doc.nodes);
  }

  Future<void> _load(List<CanvasNode> nodes) async {
    final futures = <Future<void>>[];
    for (final n in nodes) {
      if (n.image.isNotEmpty) {
        futures.add(
          _pending.putIfAbsent(n.image, () async {
            try {
              final codec = await ui.instantiateImageCodec(
                base64Decode(n.image),
                targetWidth: maxImageWidth,
                allowUpscaling: false,
              );
              try {
                final frame = await codec.getNextFrame();
                if (_disposed) {
                  frame.image.dispose();
                } else {
                  images[n.image] = frame.image;
                  notifyListeners();
                }
              } finally {
                codec.dispose();
              }
            } on Exception {
              // A damaged image still leaves a selectable placeholder.
            }
          }),
        );
      }
      final brand = canvasBrand(n.icon);
      if (brand != null) {
        futures.add(
          _pending.putIfAbsent(brand.asset, () async {
            try {
              final info = await vg.loadPicture(
                SvgAssetLoader(brand.assetPath),
                null,
              );
              if (_disposed) {
                info.picture.dispose();
              } else {
                brands[brand.asset] = info;
                notifyListeners();
              }
            } on Exception {
              // The card shows its fallback icon.
            }
          }),
        );
      }
    }
    await Future.wait(futures);
  }

  /// Frees decoded pictures that no node of [nodes] shows any more (deleted
  /// or replaced). Undo decodes them again when needed.
  void prune(List<CanvasNode> nodes) {
    if (_disposed || images.isEmpty) return;
    final used = {
      for (final n in nodes)
        if (n.image.isNotEmpty) n.image,
    };
    final unused = [
      for (final key in images.keys)
        if (!used.contains(key)) key,
    ];
    for (final key in unused) {
      images.remove(key)?.dispose();
      _pending.remove(key);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final paragraph in _paragraphs.values) {
      paragraph.dispose();
    }
    for (final image in images.values) {
      image.dispose();
    }
    for (final brand in brands.values) {
      brand.picture.dispose();
    }
    super.dispose();
  }
}

final _nodePathCache = Expando<Path>();

Path canvasNodePath(CanvasNode n) => _nodePathCache[n] ??= _buildNodePath(n);

Path _buildNodePath(CanvasNode n) {
  final r = n.rect;
  final path = Path();
  switch (n.kind) {
    case CanvasKind.ellipse:
      return path..addOval(r);
    case CanvasKind.diamond:
      return path..addPolygon([
        r.topCenter,
        r.centerRight,
        r.bottomCenter,
        r.centerLeft,
      ], true);
    case CanvasKind.hexagon:
      final inset = r.width * .20;
      return path..addPolygon([
        r.topLeft + Offset(inset, 0),
        r.topRight - Offset(inset, 0),
        r.centerRight,
        r.bottomRight - Offset(inset, 0),
        r.bottomLeft + Offset(inset, 0),
        r.centerLeft,
      ], true);
    case CanvasKind.parallelogram:
      final d = Offset(r.width * .16, 0);
      return path..addPolygon([
        r.topLeft + d,
        r.topRight,
        r.bottomRight - d,
        r.bottomLeft,
      ], true);
    case CanvasKind.document:
      final y = r.bottom - math.min(12, r.height / 5);
      return path
        ..moveTo(r.left, r.top)
        ..lineTo(r.right, r.top)
        ..lineTo(r.right, y)
        ..cubicTo(
          r.center.dx,
          r.bottom - 18,
          r.center.dx,
          r.bottom + 14,
          r.left,
          y,
        )
        ..close();
    case CanvasKind.cylinder:
      final h = math.min(r.height / 4, 24.0);
      return path
        ..moveTo(r.left, r.top + h / 2)
        ..quadraticBezierTo(r.left, r.top - h / 2, r.center.dx, r.top)
        ..quadraticBezierTo(r.right, r.top - h / 2, r.right, r.top + h / 2)
        ..lineTo(r.right, r.bottom - h / 2)
        ..quadraticBezierTo(r.right, r.bottom + h / 2, r.center.dx, r.bottom)
        ..quadraticBezierTo(r.left, r.bottom + h / 2, r.left, r.bottom - h / 2)
        ..close();
    case CanvasKind.cloud:
      return path
        ..moveTo(r.left + r.width * .2, r.bottom)
        ..cubicTo(
          r.left - r.width * .07,
          r.bottom,
          r.left - r.width * .07,
          r.top + r.height * .4,
          r.left + r.width * .2,
          r.top + r.height * .42,
        )
        ..cubicTo(
          r.left + r.width * .23,
          r.top,
          r.left + r.width * .60,
          r.top - r.height * .15,
          r.left + r.width * .68,
          r.top + r.height * .26,
        )
        ..cubicTo(
          r.right + r.width * .10,
          r.top + r.height * .18,
          r.right + r.width * .1,
          r.bottom,
          r.right - r.width * .2,
          r.bottom,
        )
        ..close();
    case CanvasKind.line:
    case CanvasKind.pen:
      final points = n.points.map(n.absolutePoint).toList();
      if (points.isEmpty) return path;
      path.moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length - 1; i++) {
        final p = points[i], next = Offset.lerp(p, points[i + 1], .5)!;
        path.quadraticBezierTo(p.dx, p.dy, next.dx, next.dy);
      }
      return path..lineTo(points.last.dx, points.last.dy);
    default:
      final radius = n.kind == CanvasKind.pill
          ? r.height / 2
          : n.kind == CanvasKind.sticky
          ? Rad.xs
          : n.style.rounded
          ? Rad.lg - 2
          : 0.0;
      return path
        ..addRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)));
  }
}

void canvasStroke(Canvas canvas, Path path, Paint paint, CanvasStroke pattern) {
  if (pattern == CanvasStroke.solid) {
    canvas.drawPath(path, paint);
    return;
  }
  final dash = pattern == CanvasStroke.dotted ? 1.0 : 6.0;
  for (final metric in path.computeMetrics()) {
    for (var d = 0.0; d < metric.length; d += dash + 4) {
      canvas.drawPath(
        metric.extractPath(d, math.min(d + dash, metric.length)),
        paint,
      );
    }
  }
}

class CanvasScenePainter extends CustomPainter {
  CanvasScenePainter({
    required this.document,
    required this.palette,
    this.assets,
    this.preview = false,
    this.grid = true,
    this.background = true,
    this.selection = const {},
    this.selectedEdge,
    this.hovered,
    this.target,
    this.marquee,
    this.inProgress,
    this.connecting,
    this.guides = const [],
    this.hideLabel,
    this.hideCell,
    this.focusRect,
    this.presentedSection,
    this.fontFamily,
    Listenable? repaint,
  }) : super(repaint: Listenable.merge([assets, repaint]));

  final CanvasDocument Function() document;
  final AppPalette palette;
  final CanvasAssets? assets;
  final bool preview, grid, background;
  final Set<String> selection;
  final String? selectedEdge, hovered, target, hideLabel;

  /// The table cell being edited inline: (node id, row, type column).
  final (String, int, bool)? hideCell;
  final Rect? marquee, focusRect, presentedSection;
  final CanvasNode? inProgress;
  final (Offset, Offset)? connecting;
  final List<CanvasGuide> guides;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final doc = document();
    final viewport = preview
        ? fitCanvas(
            doc.bounds,
            size,
            padding: size.width <= 90 ? 5 : 12,
            maximum: 1,
            minimum: .0001,
          )
        : doc.viewport;
    canvas.save();
    final surface = Offset.zero & size;
    canvas.clipRect(surface);
    if (background) canvas.drawRect(surface, Paint()..color = palette.editorBg);
    if (grid) _drawGrid(canvas, size, viewport);
    canvas.translate(viewport.offset.dx, viewport.offset.dy);
    canvas.scale(viewport.zoom);
    final visible = Rect.fromPoints(
      viewport.toWorld(Offset.zero),
      viewport.toWorld(Offset(size.width, size.height)),
    ).inflate(40);
    for (final n in doc.nodes) {
      if (n.kind == CanvasKind.section && n.rect.overlaps(visible)) {
        _drawNode(canvas, n);
      }
    }
    final ports = <(Offset, Color)>[];
    for (final e in doc.edges) {
      final a = doc.byId[e.from.node], b = doc.byId[e.to.node];
      if (a == null ||
          b == null ||
          !a.rect
              .expandToInclude(b.rect)
              .inflate(180 + e.bend.abs())
              .overlaps(visible)) {
        continue;
      }
      final geometry = edgeGeometry(doc, e);
      if (geometry != null) _drawEdge(canvas, e, geometry, ports);
    }
    for (final n in doc.nodes) {
      if (n.kind != CanvasKind.section && n.rect.overlaps(visible)) {
        _drawNode(canvas, n);
      }
    }
    // Port rings sit on top of the node outline they attach to.
    for (final (at, color) in ports) {
      canvas.drawCircle(at, 3.4, Paint()..color = palette.editorBg);
      canvas.drawCircle(
        at,
        3.4,
        Paint()
          ..color = color
          ..strokeWidth = 1.4
          ..style = PaintingStyle.stroke,
      );
    }
    if (inProgress case final node?) _drawNode(canvas, node);
    if (connecting case (final a, final b)) {
      final paint = Paint()
        ..color = palette.accent
        ..strokeWidth = 1.5 / viewport.zoom;
      canvas.drawLine(a, b, paint);
    }
    final guidePaint = Paint()
      ..color = canvasTone(palette, CanvasTone.pink)
      ..strokeWidth = 1 / viewport.zoom;
    for (final guide in guides) {
      canvas.drawLine(guide.from, guide.to, guidePaint);
    }
    if (marquee case final rect?) {
      canvas.drawRect(
        rect,
        Paint()..color = palette.accent.withValues(alpha: .12),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / viewport.zoom,
      );
    }
    if (presentedSection case final rect?) {
      // Leave the section label visible. Fade the mask away on a manual pan
      // so the user can still explore adjacent content without leaving focus.
      final center = viewport.toWorld(surface.center);
      final distance = (center - rect.center).distance * viewport.zoom;
      final fade = (distance / math.max(1.0, size.shortestSide * .45)).clamp(
        0.0,
        1.0,
      );
      if (fade < 1) {
        final window = Rect.fromLTRB(
          rect.left - 6,
          rect.top - 30,
          rect.right + 6,
          rect.bottom + 6,
        );
        canvas.save();
        canvas.clipRect(window, clipOp: ui.ClipOp.difference);
        canvas.drawRect(
          visible,
          Paint()..color = palette.editorBg.withValues(alpha: .84 * (1 - fade)),
        );
        canvas.restore();
      }
    }
    if (focusRect case final rect?) {
      canvas.drawRect(
        rect,
        Paint()..color = palette.accent.withValues(alpha: .14),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3 / viewport.zoom,
      );
    }
    canvas.restore();
  }

  void _drawGrid(Canvas canvas, Size size, CanvasViewport viewport) {
    var spacing = 20 * viewport.zoom;
    while (spacing < 13) {
      spacing *= 2;
    }
    final paint = Paint()
      ..color = palette.textMuted.withValues(alpha: palette.isDark ? .22 : .24);
    final points = <Offset>[];
    for (var y = viewport.offset.dy % spacing; y < size.height; y += spacing) {
      for (var x = viewport.offset.dx % spacing; x < size.width; x += spacing) {
        points.add(Offset(x, y));
      }
    }
    canvas.drawPoints(
      ui.PointMode.points,
      points,
      paint
        ..strokeWidth = 1.65
        ..strokeCap = StrokeCap.round,
    );
  }

  TextPainter _text(
    String value,
    double width,
    Color color, {
    double size = Fs.small,
    FontWeight weight = FontWeight.w400,
    int? lines = 1,
    TextAlign align = TextAlign.left,
    bool mono = false,
  }) => _paragraph(
    (value, width, color, size, weight, lines, align, mono, fontFamily),
    () => TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: weight,
          height: 1.25,
          fontFamily: mono ? AppTheme.monoFallback.first : fontFamily,
          fontFamilyFallback: mono ? AppTheme.monoFallback.sublist(1) : null,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: lines,
      ellipsis: lines == null ? null : '…',
      textAlign: align,
    )..layout(maxWidth: math.max(0, width)),
  );

  TextPainter _paragraph(Object key, TextPainter Function() create) =>
      assets?.paragraph(key, create) ?? create();

  void _icon(Canvas c, IconData icon, Offset at, double size, Color color) {
    final painter = _paragraph(
      (icon, size, color),
      () => TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontSize: size,
            color: color,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    painter.paint(c, at);
  }

  void _drawNode(Canvas c, CanvasNode n) {
    final r = n.rect;
    final path = canvasNodePath(n);
    final active = selection.contains(n.id) || target == n.id;
    final line = n.kind.isLine;
    final stroke = Paint()
      ..color = active
          ? palette.accent
          : line && n.style.stroke == CanvasTone.neutral
          ? palette.text
          : hovered == n.id && n.style.stroke == CanvasTone.neutral
          ? palette.textFaint
          : canvasBorder(palette, n)
      ..style = PaintingStyle.stroke
      ..strokeWidth = active && !line ? 1.6 : canvasStrokeWidth(n)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (n.style.opacity < 1) {
      c.saveLayer(
        r.inflate(30),
        Paint()..color = Colors.white.withValues(alpha: n.style.opacity),
      );
    }
    if (!line && n.hasBox) {
      if ((n.kind.isCard ||
              n.kind == CanvasKind.sticky ||
              n.kind == CanvasKind.table) &&
          !preview &&
          n.style.fill != CanvasTone.none) {
        final shadow = palette.shadowSm.last;
        c.drawPath(path.shift(shadow.offset), shadow.toPaint());
      }
      if (active && !preview) {
        c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..color = palette.accent.withValues(alpha: .13),
        );
      }
      c.drawPath(path, Paint()..color = canvasFill(palette, n));
      canvasStroke(c, path, stroke, n.style.pattern);
      if (n.kind == CanvasKind.cylinder) {
        c.drawOval(
          Rect.fromLTWH(r.left, r.top, r.width, math.min(r.height / 4, 24)),
          stroke,
        );
      }
      if (n.kind == CanvasKind.subprocess) {
        c.drawLine(
          r.topLeft + const Offset(10, 0),
          r.bottomLeft + const Offset(10, 0),
          stroke,
        );
        c.drawLine(
          r.topRight - const Offset(10, 0),
          r.bottomRight - const Offset(10, 0),
          stroke,
        );
      }
    } else if (line) {
      canvasStroke(c, path, stroke, n.style.pattern);
    } else if (active) {
      c.drawRect(r, stroke);
    }
    if (active && line) c.drawRect(r, stroke..strokeWidth = .8);

    if (n.kind == CanvasKind.section) {
      final prefix = _text(
        n.prefix,
        r.width,
        palette.accent,
        size: Fs.caption,
        weight: FontWeight.w700,
      );
      prefix.paint(c, r.topLeft - const Offset(0, 22));
      if (hideLabel != n.id) {
        _text(
          n.title,
          r.width - prefix.width,
          canvasInk(palette, n),
          size: Fs.body,
          weight: FontWeight.w600,
        ).paint(
          c,
          r.topLeft + Offset(n.prefix.isEmpty ? 0 : prefix.width + Sp.sm, -23),
        );
      }
    } else if (n.kind.isCard) {
      _drawCard(c, n);
    } else if (n.kind == CanvasKind.table) {
      _drawTable(c, n);
    } else if (n.kind == CanvasKind.image) {
      final image = assets?.images[n.image];
      if (image == null) {
        _icon(
          c,
          LucideIcons.image,
          r.center - const Offset(12, 12),
          24,
          palette.textFaint,
        );
      } else {
        c.save();
        c.clipPath(path);
        paintImage(
          canvas: c,
          rect: r,
          image: image,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        );
        c.restore();
      }
    } else if (!line && hideLabel != n.id) {
      final inset = n.textInset;
      final text = _text(
        n.title,
        r.width - inset * 2,
        canvasInk(palette, n),
        size: n.textSize,
        lines: n.textLines,
        weight: n.textWeight,
        align: n.style.align,
      );
      final x = switch (n.style.align) {
        TextAlign.left || TextAlign.start => r.left + inset,
        TextAlign.right || TextAlign.end => r.right - inset - text.width,
        _ => r.center.dx - text.width / 2,
      };
      // A box saved before it grew with its text still starts at the top.
      final y = math.max(
        n.kind == CanvasKind.text ? r.top + Sp.md / 2 : double.negativeInfinity,
        r.center.dy - text.height / 2,
      );
      text.paint(c, Offset(x, y));
    }
    if (n.locked) {
      _icon(
        c,
        LucideIcons.lock,
        r.topRight + const Offset(-17, 5),
        11,
        palette.textFaint,
      );
    }
    if (n.style.opacity < 1) c.restore();
  }

  void _drawCard(Canvas c, CanvasNode n) {
    final r = n.rect;
    c.save();
    c.clipRect(r.deflate(2));
    final origin = r.topLeft + const Offset(12, 12);
    final titleX = r.left + n.cardTitleX;
    if (n.icon.isNotEmpty) {
      final fg = n.style.fill == CanvasTone.neutral
          ? palette.accent
          : canvasTone(palette, n.style.fill);
      final box =
          (r.topLeft + CanvasNode.cardIcon.topLeft) & CanvasNode.cardIcon.size;
      final brand = canvasBrand(n.icon);
      final picture = assets?.brands[brand?.asset];
      if (picture == null) {
        _icon(
          c,
          canvasIcons[n.icon] ?? LucideIcons.box,
          box.topLeft,
          box.width,
          fg,
        );
      } else {
        c.save();
        final target = applyBoxFit(
          BoxFit.contain,
          picture.size,
          box.size,
        ).destination;
        final rect = Alignment.center.inscribe(target, box);
        c.translate(rect.left, rect.top);
        c.scale(
          target.width / picture.size.width,
          target.height / picture.size.height,
        );
        if (brand!.monochrome || brand.tint != null) {
          c.saveLayer(
            Offset.zero & picture.size,
            Paint()
              ..colorFilter = ColorFilter.mode(
                brand.monochrome ? palette.text : brand.tint!,
                BlendMode.srcIn,
              ),
          );
          c.drawPicture(picture.picture);
          c.restore();
        } else {
          c.drawPicture(picture.picture);
        }
        c.restore();
      }
    }
    if (hideLabel != n.id) {
      _text(
        n.title,
        r.right - titleX - 10,
        canvasInk(palette, n),
        size: n.style.textSize,
        weight: FontWeight.w600,
      ).paint(c, Offset(titleX, origin.dy + 5));
    }
    var y = origin.dy + 36;
    final maxDescriptionY = r.bottom - (n.footer.isEmpty ? 6 : 29);
    final lines = n.description.split('\n');
    final checklist = RegExp(r'^-\s*\[([xX ])\]\s*(.*)$');
    var remainingLines = math.max(1, ((maxDescriptionY - y) / 15).floor());
    for (final line in lines) {
      if (remainingLines == 0 || y + 13 > maxDescriptionY) break;
      final match = checklist.firstMatch(line);
      final indent = match == null ? 0.0 : 17.0;
      if (match != null) {
        final checked = match[1]!.toLowerCase() == 'x';
        _icon(
          c,
          checked ? LucideIcons.squareCheck : LucideIcons.square,
          Offset(origin.dx, y + 1),
          12,
          checked ? palette.successFg : palette.textFaint,
        );
      }
      final lineCount = math.min(
        remainingLines,
        math.max(1, ((maxDescriptionY - y) / 15).floor()),
      );
      final text = _text(
        match?[2] ?? line,
        r.width - 24 - indent,
        palette.textMuted,
        size: Fs.caption,
        lines: lineCount,
      );
      text.paint(c, Offset(origin.dx + indent, y));
      remainingLines -= math.max(1, (text.height / 15).round());
      y += text.height;
    }
    if (n.footer.isNotEmpty) {
      final y = r.bottom - 23;
      c.drawLine(
        Offset(origin.dx, y - 5),
        Offset(r.right - 12, y - 5),
        Paint()..color = palette.border,
      );
      _icon(
        c,
        canvasIcons[n.footerIcon] ?? LucideIcons.tag,
        Offset(origin.dx, y + 1),
        11,
        palette.textFaint,
      );
      _text(
        n.footer,
        r.width - 39,
        palette.textFaint,
        size: Fs.micro,
      ).paint(c, Offset(origin.dx + 16, y));
    }
    c.restore();
  }

  void _drawTable(Canvas c, CanvasNode n) {
    final r = n.rect;
    c.save();
    c.clipPath(canvasNodePath(n));
    final accent = n.style.fill == CanvasTone.neutral
        ? palette.accent
        : canvasTone(palette, n.style.fill);
    c.drawRect(
      Rect.fromLTWH(r.left, r.top, r.width, CanvasNode.tableHeader),
      Paint()..color = accent.withValues(alpha: .14),
    );
    c.drawRect(
      Rect.fromLTWH(r.left, r.top, 4, CanvasNode.tableHeader),
      Paint()..color = accent,
    );
    _icon(c, LucideIcons.table2, r.topLeft + const Offset(12, 11), 15, accent);
    if (hideLabel != n.id) {
      _text(
        n.title,
        r.width - 44,
        palette.text,
        weight: FontWeight.w600,
      ).paint(c, r.topLeft + const Offset(34, 11));
    }
    var y = r.top + CanvasNode.tableHeader;
    for (final (row, column) in n.columns.indexed) {
      final hidden = hideCell?.$1 == n.id && hideCell?.$2 == row;
      c.drawLine(
        Offset(r.left, y),
        Offset(r.right, y),
        Paint()..color = palette.border,
      );
      if (!hidden || hideCell!.$3) {
        _text(
          column.name,
          n.tableTypeX - 22,
          palette.text,
          size: Fs.caption,
        ).paint(c, Offset(r.left + 12, y + 6));
      }
      if (!hidden || !hideCell!.$3) {
        _text(
          column.type,
          r.width - n.tableTypeX - n.tableFlagsWidth,
          palette.textMuted,
          size: Fs.micro,
          mono: true,
        ).paint(c, Offset(r.left + n.tableTypeX, y + 7.5));
      }
      var x = r.right - 14;
      for (final (enabled, icon, color) in [
        (
          column.nullable && !column.primary,
          LucideIcons.circleHelp,
          palette.textFaint,
        ),
        (column.unique, LucideIcons.fingerprint, palette.textMuted),
        (column.foreign, LucideIcons.link2, palette.accent),
        (column.primary, LucideIcons.keyRound, palette.warning),
      ]) {
        if (!enabled) continue;
        _icon(c, icon, Offset(x - 5, y + 8), 11, color);
        x -= 14;
      }
      y += CanvasNode.rowHeight;
    }
    c.drawLine(
      Offset(r.left, y),
      Offset(r.right, y),
      Paint()..color = palette.border,
    );
    c.restore();
  }

  void _drawEdge(
    Canvas c,
    CanvasEdge edge,
    CanvasEdgeGeometry g, [
    List<(Offset, Color)>? ports,
  ]) {
    final fg = selectedEdge == edge.id
        ? palette.accent
        : edge.tone == CanvasTone.neutral
        ? palette.textMuted
        : canvasTone(palette, edge.tone);
    final paint = Paint()
      ..color = fg
      ..strokeWidth = selectedEdge == edge.id ? 2 : 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvasStroke(
      c,
      g.path,
      paint,
      edge.dashed ? CanvasStroke.dashed : CanvasStroke.solid,
    );
    final metric = g.path.computeMetrics().firstOrNull;
    final initial = metric?.getTangentForOffset(0)?.vector ?? g.start.direction;
    final terminal =
        metric?.getTangentForOffset(metric.length)?.vector ?? -g.end.direction;
    _drawMarker(c, edge.start, g.from, initial, fg);
    _drawMarker(c, edge.end, g.to, -terminal, fg);
    // A plain start gets a small port ring, so it reads as attached to the
    // node rather than ending in mid-air.
    if (edge.start == CanvasMarker.none) ports?.add((g.from, fg));
    if (edge.label.isEmpty || hideLabel == edge.id) return;
    final text = _text(
      edge.label,
      _labelWidth,
      fg,
      size: Fs.caption,
      weight: FontWeight.w500,
    );
    final rect = Rect.fromCenter(
      center: g.midpoint,
      width: text.width + _labelPadding.dx,
      height: text.height + _labelPadding.dy,
    );
    final pill = RRect.fromRectAndRadius(rect, const Radius.circular(Rad.sm));
    c.drawRRect(pill, Paint()..color = palette.surface);
    c.drawRRect(
      pill,
      Paint()
        ..color = palette.border
        ..style = PaintingStyle.stroke,
    );
    text.paint(c, rect.topLeft + _labelPadding / 2);
  }

  void _drawMarker(
    Canvas c,
    CanvasMarker marker,
    Offset tip,
    Offset direction,
    Color color,
  ) {
    if (marker == CanvasMarker.none) return;
    final side = Offset(-direction.dy, direction.dx);
    Offset point(double length, double width) =>
        tip + direction * length + side * width;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.45
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    if (marker == CanvasMarker.dot) {
      c.drawCircle(tip, 3, paint..style = PaintingStyle.fill);
      return;
    }
    if (marker == CanvasMarker.arrow || marker == CanvasMarker.openArrow) {
      final path = Path()
        ..addPolygon([
          point(8, -4),
          tip,
          point(8, 4),
        ], marker == CanvasMarker.arrow);
      c.drawPath(
        path,
        paint
          ..style = marker == CanvasMarker.arrow
              ? PaintingStyle.fill
              : PaintingStyle.stroke,
      );
      return;
    }
    final many = const {
      CanvasMarker.many,
      CanvasMarker.zeroOrMany,
      CanvasMarker.oneOrMany,
    }.contains(marker);
    if (many) {
      c.drawLine(point(2, -5), point(11, 0), paint);
      c.drawLine(point(2, 5), point(11, 0), paint);
    } else {
      c.drawLine(point(5, -5), point(5, 5), paint);
    }
    if (marker == CanvasMarker.oneOrMany) {
      c.drawLine(point(13, -5), point(13, 5), paint);
    }
    if (marker == CanvasMarker.zeroOrOne || marker == CanvasMarker.zeroOrMany) {
      c.drawCircle(point(16, 0), 3.5, Paint()..color = palette.editorBg);
      c.drawCircle(point(16, 0), 3.5, paint);
    }
  }

  @override
  SemanticsBuilderCallback? get semanticsBuilder => preview
      ? null
      : (size) {
          final doc = document();
          final bounds = Offset.zero & size;
          return [
            for (final node in doc.nodes)
              if (Rect.fromPoints(
                    doc.viewport.toScreen(node.rect.topLeft),
                    doc.viewport.toScreen(node.rect.bottomRight),
                  )
                  case final rect when rect.overlaps(bounds))
                if (node.title.isNotEmpty || node.description.isNotEmpty)
                  CustomPainterSemantics(
                    key: ValueKey(node.id),
                    rect: rect.intersect(bounds),
                    properties: SemanticsProperties(
                      label: node.title,
                      value: node.description,
                      textDirection: TextDirection.ltr,
                      selected: selection.contains(node.id),
                    ),
                  ),
          ];
        };

  @override
  bool shouldRepaint(CanvasScenePainter oldDelegate) => true;
}

/// The real outline of a shape, drawn small for menus and lists.
class CanvasShapeGlyph extends StatelessWidget {
  const CanvasShapeGlyph(
    this.kind, {
    super.key,
    required this.color,
    this.width = 40,
  });
  final CanvasKind kind;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(width, width * .75),
    painter: _ShapeGlyphPainter(kind, color),
  );
}

class _ShapeGlyphPainter extends CustomPainter {
  _ShapeGlyphPainter(this.kind, this.color);
  final CanvasKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 40;
    canvas.scale(scale);
    // Flatter and with smaller corners than a box of this size would have, so
    // that a rounded box and a pill look different.
    final r = const Rect.fromLTWH(0, 0, 40, 30).deflate(1.5);
    final node = CanvasNode(
      kind: kind,
      rect: kind == CanvasKind.pill
          ? Rect.fromLTRB(r.left, r.top + 5, r.right, r.bottom - 5)
          : r,
      style: const CanvasStyle(rounded: false),
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = scale < .7 ? 1.4 / scale : 1.4
      ..strokeJoin = StrokeJoin.round;
    if (kind == CanvasKind.rounded) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(Rad.sm)),
        paint,
      );
    } else {
      canvas.drawPath(canvasNodePath(node), paint);
    }
    if (kind == CanvasKind.cylinder) {
      canvas.drawOval(
        Rect.fromLTWH(r.left, r.top, r.width, math.min(r.height / 4, 8)),
        paint,
      );
    }
    if (kind == CanvasKind.subprocess) {
      for (final x in [r.left + 5, r.right - 5]) {
        canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ShapeGlyphPainter old) =>
      old.kind != kind || old.color != color;
}

class CanvasThumbnail extends StatefulWidget {
  const CanvasThumbnail(
    this.document, {
    super.key,
    this.viewportRect,
    this.loadAssets = true,
  });
  final CanvasDocument document;
  final Rect? viewportRect;
  final bool loadAssets;

  @override
  State<CanvasThumbnail> createState() => _CanvasThumbnailState();
}

class _CanvasThumbnailState extends State<CanvasThumbnail> {
  // Cards are small: pictures inside them never need a large decode.
  final assets = CanvasAssets(maxImageWidth: 480);

  @override
  void initState() {
    super.initState();
    if (widget.loadAssets) assets.load(widget.document);
  }

  @override
  void didUpdateWidget(CanvasThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loadAssets &&
        !identical(oldWidget.document.nodes, widget.document.nodes)) {
      assets.load(widget.document);
    }
  }

  @override
  void dispose() {
    assets.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: CanvasScenePainter(
        document: () => widget.document,
        palette: context.palette,
        assets: assets,
        preview: true,
        fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        focusRect: widget.viewportRect,
      ),
      child: const SizedBox.expand(),
    ),
  );
}
