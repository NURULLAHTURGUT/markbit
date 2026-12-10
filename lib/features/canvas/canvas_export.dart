import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../data/export_service.dart';
import 'canvas_geometry.dart';
import 'canvas_library.dart';
import 'canvas_model.dart';
import 'canvas_painters.dart';
import '../../core/util/file_dialogs.dart';

Rect _bounds(CanvasDocument doc) {
  var bounds = doc.bounds;
  for (final edge in doc.edges) {
    if (edgeGeometry(doc, edge) case final g?) {
      final r = g.path.getBounds();
      bounds = bounds.expandToInclude(r.inflate(10));
      if (edge.label.isNotEmpty) {
        bounds = bounds.expandToInclude(
          Rect.fromCenter(
            center: g.midpoint,
            width: math.min(186, edge.label.length * 7 + 16),
            height: 22,
          ),
        );
      }
    }
  }
  return (bounds.isEmpty ? const Rect.fromLTWH(0, 0, 200, 120) : bounds)
      .inflate(24);
}

Future<String?> saveCanvasFile(
  String title,
  String extension,
  Uint8List bytes,
) async {
  return saveBytesAs(
    dialogTitle: trs('Export canvas'),
    fileName: '${ExportService.safeName(title)}.$extension',
    bytes: bytes,
    extension: extension,
  );
}

/// Whether [source] fits in one PNG at [scale] (pixels per canvas unit).
bool canvasPngFits(CanvasDocument source, {double scale = 2}) {
  final size = _bounds(source).size;
  return size.width * size.height * scale * scale <= 48000000 &&
      size.width * scale <= 16384 &&
      size.height * scale <= 16384;
}

Future<Uint8List> canvasPng(
  CanvasDocument source,
  AppPalette palette,
  CanvasAssets assets, {
  bool background = true,
  String? fontFamily,
  double scale = 2,
}) async {
  await assets.load(source);
  final bounds = _bounds(source);
  final size = bounds.size;
  if (!canvasPngFits(source, scale: scale)) {
    throw FormatException(trs('The canvas is too large to export at 2×.'));
  }
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  final document = source.copyWith(
    viewport: CanvasViewport(offset: -bounds.topLeft),
  );
  CanvasScenePainter(
    document: () => document,
    palette: palette,
    assets: assets,
    grid: background,
    background: background,
    fontFamily: fontFamily,
  ).paint(canvas, size);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(
      (size.width * scale).ceil(),
      (size.height * scale).ceil(),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<String> canvasSvg(
  CanvasDocument doc,
  AppPalette p,
  CanvasAssets assets, {
  bool background = false,
}) async {
  await assets.load(doc);
  final bounds = _bounds(doc);
  final out = StringBuffer(
    '<svg xmlns="http://www.w3.org/2000/svg" '
    'viewBox="${bounds.left} ${bounds.top} ${bounds.width} ${bounds.height}">',
  );
  String esc(String value) =>
      const HtmlEscape(HtmlEscapeMode.attribute).convert(value);
  String color(Color c) =>
      '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
  void text(
    String value,
    Offset at,
    Color fg,
    double size, {
    bool bold = false,
    bool mono = false,
    String anchor = 'start',
  }) {
    if (value.isEmpty) return;
    out.write(
      '<text x="${at.dx}" y="${at.dy}" fill="${color(fg)}" font-size="$size" '
      'font-family="${mono ? 'monospace' : 'Inter, sans-serif'}" font-weight="${bold ? 600 : 400}" '
      'text-anchor="$anchor" xml:space="preserve">${esc(value)}</text>',
    );
  }

  String pathData(Path path, {bool close = false}) {
    final data = StringBuffer();
    String coord(Offset p) =>
        '${p.dx.toStringAsFixed(2)} ${p.dy.toStringAsFixed(2)}';
    for (final m in path.computeMetrics()) {
      final start = m.getTangentForOffset(0)?.position;
      if (start == null) continue;
      data.write('M${coord(start)}');
      final segments = (m.length / 3).ceil().clamp(1, 1500);
      for (var i = 1; i <= segments; i++) {
        final point = m.getTangentForOffset(m.length * i / segments)?.position;
        if (point != null) data.write(' L${coord(point)}');
      }
      if (m.isClosed || close) data.write(' Z');
    }
    return data.toString();
  }

  void rect(
    Rect r,
    Color fill, {
    double radius = 0,
    Color? stroke,
  }) => out.write(
    '<rect x="${r.left}" y="${r.top}" width="${r.width}" height="${r.height}" rx="$radius" '
    'fill="${color(fill)}" fill-opacity="${fill.a}" '
    '${stroke == null ? '' : 'stroke="${color(stroke)}" '}/>',
  );
  void line(Offset a, Offset b, Color stroke, {double width = 1}) => out.write(
    '<path d="M${a.dx} ${a.dy} L${b.dx} ${b.dy}" stroke="${color(stroke)}" '
    'stroke-width="$width" stroke-linecap="round" fill="none"/>',
  );
  final glyphs = <(IconData, Color), String>{};
  final monochromeFilters = <Color, String>{};
  Future<void> glyph(String name, Offset at, Color accent, double size) async {
    final brand = canvasBrand(name);
    var filter = '';
    String contents;
    if (brand != null) {
      try {
        final data = await rootBundle.load(brand.assetPath);
        contents =
            'data:image/svg+xml;base64,${base64Encode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))}';
        final tint = brand.monochrome ? p.text : brand.tint;
        if (tint != null) {
          final id = monochromeFilters.putIfAbsent(tint, () {
            final id = 'tint-${monochromeFilters.length}';
            out.write(
              '<defs><filter id="$id"><feFlood flood-color="${color(tint)}" '
              'result="paint"/><feComposite in="paint" in2="SourceAlpha" operator="in"/>'
              '</filter></defs>',
            );
            return id;
          });
          filter = ' filter="url(#$id)"';
        }
      } on FlutterError {
        return;
      }
    } else {
      final icon = canvasIcons[name] ?? LucideIcons.box;
      final cached = glyphs[(icon, accent)];
      if (cached == null) {
        final encoded = await _svgGlyph(icon, accent);
        contents = glyphs[(icon, accent)] = 'data:image/png;base64,$encoded';
      } else {
        contents = cached;
      }
    }
    out.write(
      '<image x="${at.dx}" y="${at.dy}" width="$size" height="$size" '
      'href="$contents"$filter/>',
    );
  }

  Future<void> drawNode(CanvasNode n) async {
    final r = n.rect;
    final shape = n.kind != CanvasKind.text;
    final strokeOnly = n.kind == CanvasKind.pen || n.kind == CanvasKind.line;
    final fill = strokeOnly ? Colors.transparent : canvasFill(p, n);
    final stroke = strokeOnly && n.style.stroke == CanvasTone.neutral
        ? p.text
        : canvasBorder(p, n);
    final path = pathData(canvasNodePath(n));
    final clipId = 'node-${doc.nodes.indexOf(n)}';
    out.write('<g opacity="${n.style.opacity}">');
    if (shape) {
      final dash = switch (n.style.pattern) {
        CanvasStroke.dashed => '6 4',
        CanvasStroke.dotted => '1 4',
        _ => '',
      };
      out.write(
        '<path d="$path" fill="${color(fill)}" fill-opacity="${fill.a}" '
        'stroke="${color(stroke)}" stroke-opacity="${stroke.a}" '
        'stroke-width="${strokeOnly ? math.max(2.2, n.style.width) : n.style.width}" '
        'stroke-linejoin="round" stroke-linecap="round" '
        '${dash.isEmpty ? '' : 'stroke-dasharray="$dash" '}/>',
      );
    }
    if (n.kind == CanvasKind.section) {
      text(n.prefix, r.topLeft - const Offset(0, 8), p.accent, 12, bold: true);
      text(
        n.title,
        r.topLeft + Offset(n.prefix.isEmpty ? 0 : n.prefix.length * 8 + 8, -8),
        p.text,
        14,
        bold: true,
      );
    } else if (!strokeOnly) {
      out.write(
        '<clipPath id="$clipId"><path d="$path"/></clipPath><g clip-path="url(#$clipId)">',
      );
      if (n.kind.isCard) {
        final accent = n.style.fill == CanvasTone.neutral
            ? p.accent
            : canvasTone(p, n.style.fill);
        if (n.icon.isNotEmpty) {
          rect(
            Rect.fromLTWH(r.left + 12, r.top + 12, 27, 27),
            accent.withValues(alpha: .15),
            radius: 6,
          );
          await glyph(n.icon, r.topLeft + const Offset(18, 18), accent, 15);
        }
        text(
          n.title,
          r.topLeft + Offset(n.icon.isEmpty ? 12 : 47, 27),
          p.text,
          n.style.textSize,
          bold: true,
        );
        final available = r.height - (n.footer.isEmpty ? 55 : 74);
        for (final (index, value)
            in n.description.split('\n').take(3).indexed) {
          if (index * 15 > available) break;
          final line = value
              .replaceFirst(RegExp(r'^- \[[xX]\] '), '✓ ')
              .replaceFirst(RegExp(r'^- \[ \] '), '□ ');
          text(line, r.topLeft + Offset(12, 59 + index * 15), p.textMuted, 12);
        }
        if (n.footer.isNotEmpty) {
          line(
            r.bottomLeft + const Offset(12, -27),
            r.bottomRight + const Offset(-12, -27),
            p.border,
          );
          text(n.footer, r.bottomLeft + const Offset(12, -11), p.textMuted, 11);
        }
      } else if (n.kind == CanvasKind.table) {
        final accent = n.style.fill == CanvasTone.neutral
            ? p.accent
            : canvasTone(p, n.style.fill);
        rect(
          Rect.fromLTWH(r.left, r.top, r.width, CanvasNode.tableHeader),
          accent.withValues(alpha: .14),
        );
        rect(Rect.fromLTWH(r.left, r.top, 4, CanvasNode.tableHeader), accent);
        text(n.title, r.topLeft + const Offset(14, 24), p.text, 13, bold: true);
        for (final (i, col) in n.columns.indexed) {
          final y = r.top + CanvasNode.tableHeader + i * CanvasNode.rowHeight;
          line(Offset(r.left, y), Offset(r.right, y), p.border);
          text(col.name, Offset(r.left + 12, y + 18), p.text, 12);
          text(
            col.type,
            Offset(r.left + n.tableTypeX, y + 18),
            p.textMuted,
            11,
            mono: true,
          );
          final flags = [
            if (col.primary) 'PK',
            if (col.foreign) 'FK',
            if (col.unique) 'UQ',
            if (col.nullable && !col.primary) '?',
          ].join(' ');
          text(flags, Offset(r.right - 8, y + 18), accent, 10, anchor: 'end');
        }
      } else if (n.kind == CanvasKind.image) {
        final image = assets.images[n.image];
        final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null) {
          out.write(
            '<image x="${r.left}" y="${r.top}" width="${r.width}" height="${r.height}" '
            'href="data:image/png;base64,${base64Encode(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes))}"/>',
          );
        }
      } else {
        final x = n.style.align == TextAlign.left
            ? r.left + 10
            : n.style.align == TextAlign.right
            ? r.right - 10
            : r.center.dx;
        final anchor = n.style.align == TextAlign.left
            ? 'start'
            : n.style.align == TextAlign.right
            ? 'end'
            : 'middle';
        final lines = n.title.split('\n');
        for (final (i, value) in lines.indexed) {
          text(
            value,
            Offset(
              x,
              r.center.dy +
                  n.style.textSize * (.35 + 1.2 * (i - (lines.length - 1) / 2)),
            ),
            p.text,
            n.style.textSize,
            anchor: anchor,
          );
        }
      }
      out.write('</g>');
    }
    out.write('</g>');
  }

  void marker(CanvasMarker m, Offset tip, Offset direction, Color fg) {
    final side = Offset(-direction.dy, direction.dx);
    Offset at(double x, double y) => tip + direction * x + side * y;
    switch (m) {
      case CanvasMarker.none:
        return;
      case CanvasMarker.arrow:
        out.write(
          '<path d="M${at(8, -4).dx} ${at(8, -4).dy} L${tip.dx} ${tip.dy} '
          'L${at(8, 4).dx} ${at(8, 4).dy} Z" fill="${color(fg)}"/>',
        );
      case CanvasMarker.openArrow:
        line(at(8, -4), tip, fg, width: 1.45);
        line(at(8, 4), tip, fg, width: 1.45);
      case CanvasMarker.dot:
        out.write(
          '<circle cx="${tip.dx}" cy="${tip.dy}" r="3" fill="${color(fg)}"/>',
        );
      default:
        final many = const {
          CanvasMarker.many,
          CanvasMarker.zeroOrMany,
          CanvasMarker.oneOrMany,
        }.contains(m);
        if (many) {
          line(at(2, -5), at(11, 0), fg, width: 1.45);
          line(at(2, 5), at(11, 0), fg, width: 1.45);
        } else {
          line(at(5, -5), at(5, 5), fg, width: 1.45);
        }
        if (m == CanvasMarker.oneOrMany) {
          line(at(13, -5), at(13, 5), fg, width: 1.45);
        }
        if (m == CanvasMarker.zeroOrOne || m == CanvasMarker.zeroOrMany) {
          final center = at(16, 0);
          out.write(
            '<circle cx="${center.dx}" cy="${center.dy}" r="3.5" '
            'fill="${color(p.editorBg)}" stroke="${color(fg)}"/>',
          );
        }
    }
  }

  if (background) rect(bounds, p.editorBg);
  for (final n in doc.nodes.where((n) => n.kind == CanvasKind.section)) {
    await drawNode(n);
  }
  for (final edge in doc.edges) {
    final g = edgeGeometry(doc, edge);
    if (g == null) continue;
    final fg = edge.tone == CanvasTone.neutral
        ? p.textMuted
        : canvasTone(p, edge.tone);
    out.write(
      '<path d="${pathData(g.path)}" fill="none" stroke="${color(fg)}" '
      'stroke-width="1.45" ${edge.dashed ? 'stroke-dasharray="6 4" ' : ''}/>',
    );
    final metric = g.path.computeMetrics().firstOrNull;
    marker(
      edge.start,
      g.from,
      metric?.getTangentForOffset(0)?.vector ?? g.start.direction,
      fg,
    );
    marker(
      edge.end,
      g.to,
      -(metric?.getTangentForOffset(metric.length)?.vector ?? -g.end.direction),
      fg,
    );
    if (edge.label.isNotEmpty) {
      final mid = g.midpoint;
      rect(
        Rect.fromCenter(
          center: mid,
          width: math.min(186, edge.label.length * 7 + 12),
          height: 21,
        ),
        p.surface,
        radius: 6,
        stroke: p.border,
      );
      text(edge.label, mid + const Offset(0, 4), fg, 12, anchor: 'middle');
    }
  }
  for (final n in doc.nodes.where((n) => n.kind != CanvasKind.section)) {
    await drawNode(n);
  }
  out.write('</svg>');
  return out.toString();
}

Future<String> _svgGlyph(IconData icon, Color color) async {
  const size = 64;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final painter = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: color,
        fontSize: 58,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(
    canvas,
    Offset((size - painter.width) / 2, (size - painter.height) / 2),
  );
  painter.dispose();
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(size, size);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return base64Encode(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
