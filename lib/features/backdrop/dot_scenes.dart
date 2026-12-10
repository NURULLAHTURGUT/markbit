import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

import 'ascii_scenes.dart' show BackdropScene;

/// How a [DotScene] turns its brightness grid into dots.
class DotStyle {
  const DotStyle({
    required this.pitchX,
    required this.pitchY,
    this.size = .7,
    this.round = true,
    this.levels = 2,
    this.halftone = false,
  });

  /// Distance between dot centres, in logical pixels at full size.
  final double pitchX, pitchY;

  /// Dot diameter as a share of the smaller pitch.
  final double size;

  /// Round dots (a dot matrix) or square ones (a 1-bit dither).
  final bool round;

  /// Brightness tiers besides "off"; values in between are dithered.
  final int levels;

  /// The dot's size, not dithering, carries the brightness.
  final bool halftone;
}

/// A dot-matrix animation: each step writes a brightness 0..1 per cell and
/// the renderer dithers it into dots.
abstract class DotScene extends BackdropScene {
  DotStyle get style;

  /// A grayscale picture the scene is drawn from, if any.
  String? get asset => null;

  /// The decoded [asset]; scenes draw nothing until it is set.
  Luma? source;

  Float32List value = Float32List(0);

  void resize(int cols, int rows) {
    if (cols == this.cols && rows == this.rows) return;
    this.cols = cols;
    this.rows = rows;
    value = Float32List(cols * rows);
    reset();
  }

  /// Called after a resize or once [source] arrives.
  void reset() {}

  /// Maps the cell grid onto [source]: per column the picture's u, per row
  /// its v (0..1 inside the picture). [cover] fills the box; otherwise the
  /// picture fits inside it.
  (Float32List, Float32List) fitPicture({
    required bool cover,
    double zoom = 1,
  }) {
    final w = cols * style.pitchX, h = rows * style.pitchY;
    final iw = (source?.width ?? 16).toDouble();
    final ih = (source?.height ?? 9).toDouble();
    final s =
        (cover ? math.max(w / iw, h / ih) : math.min(w / iw, h / ih)) * zoom;
    final ox = (w - iw * s) / 2, oy = (h - ih * s) / 2;
    return (
      Float32List.fromList([
        for (var c = 0; c < cols; c++)
          ((c + .5) * style.pitchX - ox) / (iw * s),
      ]),
      Float32List.fromList([
        for (var r = 0; r < rows; r++)
          ((r + .5) * style.pitchY - oy) / (ih * s),
      ]),
    );
  }
}

/// A grayscale picture as 0..255 brightness values.
class Luma {
  const Luma(this.width, this.height, this.data);
  final int width, height;
  final Uint8List data;

  /// Bilinear brightness 0..1 at the normalised point (u, v); 0 outside.
  double sample(double u, double v) {
    if (u < 0 || v < 0 || u >= 1 || v >= 1) return 0;
    final x = u * (width - 1), y = v * (height - 1);
    final x0 = x.toInt(), y0 = y.toInt();
    final x1 = math.min(x0 + 1, width - 1), y1 = math.min(y0 + 1, height - 1);
    final fx = x - x0, fy = y - y0;
    final a = data[y0 * width + x0], b = data[y0 * width + x1];
    final c = data[y1 * width + x0], d = data[y1 * width + x1];
    return ((a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy) / 255;
  }

  static final _cache = <String, Future<Luma?>>{};

  /// Decodes a bundled grayscale picture once per run.
  static Future<Luma?> load(String asset) =>
      _cache[asset] ??= _decode(asset).then((luma) {
        if (luma == null) _cache.remove(asset);
        return luma;
      });

  static Future<Luma?> _decode(String asset) async {
    try {
      final bytes = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = image.width, h = image.height;
      image.dispose();
      codec.dispose();
      if (rgba == null) return null;
      final out = Uint8List(w * h);
      for (var i = 0; i < w * h; i++) {
        out[i] = rgba.getUint8(i * 4);
      }
      return Luma(w, h, out);
    } catch (_) {
      return null;
    }
  }
}

/// A cheap integer hash mapped to 0..1.
double hash01(int n) {
  var x = n & 0xffffffff;
  x = ((x >> 16) ^ x) * 0x45d9f3b & 0xffffffff;
  x = ((x >> 16) ^ x) * 0x45d9f3b & 0xffffffff;
  x = (x >> 16) ^ x;
  return x / 0xffffffff;
}

/// Two hands drawn in dotted lines drift towards each other until they
/// almost touch; a spark jumps the gap and a band of light sweeps across.
class TouchScene extends DotScene {
  @override
  String get asset => 'assets/backdrops/hands.png';

  @override
  final style = const DotStyle(pitchX: 3.2, pitchY: 6.4, size: .8);

  // Fingertips in the picture: the gap between the hands is split here.
  static const _split = .47, _sparkV = .5;
  Float32List _u = Float32List(0), _v = Float32List(0);

  @override
  void reset() {
    final (u, v) = fitPicture(cover: false, zoom: .96);
    _u = u;
    _v = v;
  }

  @override
  void step(double t, double dt) {
    final src = source;
    if (src == null || _u.length != cols || _v.length != rows) return;
    final closeness = (1 - math.cos(t * .45)) / 2;
    final drift = .036 * closeness;
    final sweep = (t * .07) % 1.8 - .4;
    final spark = math.max(0.0, (closeness - .8) / .2);
    final blink = (t * 9).floor();
    final aspect = src.width / src.height;
    for (var row = 0; row < rows; row++) {
      final v = _v[row];
      for (var col = 0; col < cols; col++) {
        final u = _u[col];
        var s = u < _split
            ? src.sample(u - drift, v)
            : src.sample(u + drift, v);
        final band = u - sweep;
        s *= 1 + .55 * math.exp(-band * band * 80);
        if (spark > 0) {
          final du = (u - _split) * aspect, dv = v - _sparkV;
          final d = math.sqrt(du * du + dv * dv);
          if (d < .07 && hash01(row * 7919 + col * 131 + blink) > .45) {
            s = math.max(s, spark * (1 - d / .07));
          }
        }
        value[row * cols + col] = s.clamp(0.0, 1.0);
      }
    }
  }
}

/// Two layers of dithered clouds sliding past at different speeds.
class CloudsScene extends DotScene {
  @override
  final style = const DotStyle(
    pitchX: 3.4,
    pitchY: 3.4,
    size: .96,
    round: false,
    levels: 3,
  );

  static const _tw = 256, _th = 128;
  static final Float32List _tile = _buildTile();

  /// Tileable fractal noise, built once.
  static Float32List _buildTile() {
    final out = Float32List(_tw * _th);
    double lattice(int x, int y, int px, int py, int salt) =>
        hash01((x % px) * 73856093 ^ (y % py) * 19349663 ^ salt * 83492791);
    double smooth(double f) => f * f * (3 - 2 * f);
    var amp = .5, total = 0.0;
    for (var o = 0; o < 5; o++) {
      final px = 4 << o, py = 2 << o;
      for (var y = 0; y < _th; y++) {
        final fy = y / _th * py, iy = fy.floor(), sy = smooth(fy - iy);
        for (var x = 0; x < _tw; x++) {
          final fx = x / _tw * px, ix = fx.floor(), sx = smooth(fx - ix);
          final a = lattice(ix, iy, px, py, o),
              b = lattice(ix + 1, iy, px, py, o);
          final c = lattice(ix, iy + 1, px, py, o);
          final d = lattice(ix + 1, iy + 1, px, py, o);
          out[y * _tw + x] +=
              amp * ((a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy);
        }
      }
      total += amp;
      amp *= .5;
    }
    for (var i = 0; i < out.length; i++) {
      out[i] /= total;
    }
    return out;
  }

  // Per-frame lookups: where each column and row falls in the noise tile,
  // for both layers. Computed once per frame instead of once per cell.
  Int32List _ax0 = Int32List(0), _ax1 = Int32List(0);
  Int32List _bx0 = Int32List(0), _bx1 = Int32List(0);
  Float64List _axf = Float64List(0), _bxf = Float64List(0);

  /// The same sampling as [_at] for one axis: the two tile indices and
  /// the fraction between them.
  static void _axis(
    double x,
    int size,
    Int32List i0,
    Int32List i1,
    Float64List f,
    int at,
  ) {
    final fx = x.floorToDouble();
    final ix = fx.toInt() % size;
    i0[at] = ix;
    i1[at] = (ix + 1) % size;
    f[at] = x - fx;
  }

  @override
  void step(double t, double dt) {
    if (cols == 0) return;
    final scale = _th * .9 / rows;
    final ax = t * 1.4, bx = t * 3 + 90.0;
    if (_axf.length != cols) {
      _ax0 = Int32List(cols);
      _ax1 = Int32List(cols);
      _bx0 = Int32List(cols);
      _bx1 = Int32List(cols);
      _axf = Float64List(cols);
      _bxf = Float64List(cols);
    }
    for (var col = 0; col < cols; col++) {
      final x = col * scale;
      _axis(x + ax + 1024, _tw, _ax0, _ax1, _axf, col);
      _axis(x * 1.7 + bx + 1024, _tw, _bx0, _bx1, _bxf, col);
    }
    final ay0 = Int32List(1), ay1 = Int32List(1), ayf = Float64List(1);
    final by0 = Int32List(1), by1 = Int32List(1), byf = Float64List(1);
    final tile = _tile;
    for (var row = 0; row < rows; row++) {
      final y = row * scale;
      _axis(y + 512, _th, ay0, ay1, ayf, 0);
      _axis(y * 1.7 + 40 + 512, _th, by0, by1, byf, 0);
      final ar0 = ay0[0] * _tw, ar1 = ay1[0] * _tw, asy = ayf[0];
      final br0 = by0[0] * _tw, br1 = by1[0] * _tw, bsy = byf[0];
      // Denser towards the bottom, like a sky seen from below the clouds.
      final lift = .74 + .42 * row / rows;
      final base = row * cols;
      for (var col = 0; col < cols; col++) {
        final ai = _ax0[col], aj = _ax1[col], asx = _axf[col];
        final a = tile[ar0 + ai], b = tile[ar0 + aj];
        final c = tile[ar1 + ai], d = tile[ar1 + aj];
        final na = (a + (b - a) * asx) * (1 - asy) + (c + (d - c) * asx) * asy;
        final bi = _bx0[col], bj = _bx1[col], bsx = _bxf[col];
        final e = tile[br0 + bi], f = tile[br0 + bj];
        final g = tile[br1 + bi], h = tile[br1 + bj];
        final nb = (e + (f - e) * bsx) * (1 - bsy) + (g + (h - g) * bsx) * bsy;
        final n = .62 * na + .38 * nb;
        // A faint checker fills the sky; the clouds rise out of it.
        final r = (n * lift - .34) / .3;
        final v = r < 0 ? 0.0 : (r > 1 ? 1.0 : r);
        value[base + col] = .12 + .8 * v * v * (3 - 2 * v);
      }
    }
  }
}

/// A halftone screen: dot sizes follow overlapping ripples.
class HalftoneScene extends DotScene {
  @override
  final style = const DotStyle(
    pitchX: 13,
    pitchY: 13,
    size: .9,
    halftone: true,
    levels: 8,
  );

  @override
  void step(double t, double dt) {
    if (cols == 0) return;
    final span = math.max(cols, rows).toDouble();
    final cx = cols / span / 2, cy = rows / span / 2;
    // Two drops wander slowly; their rings spread and fade with distance.
    final ax = cx + .32 * math.sin(t * .13), ay = cy + .18 * math.cos(t * .17);
    final bx = cx + .3 * math.cos(t * .11 + 2),
        by = cy + .2 * math.sin(t * .09);
    for (var row = 0; row < rows; row++) {
      final y = row / span;
      for (var col = 0; col < cols; col++) {
        final x = col / span;
        final da = math.sqrt((x - ax) * (x - ax) + (y - ay) * (y - ay));
        final db = math.sqrt((x - bx) * (x - bx) + (y - by) * (y - by));
        final ring =
            (math.sin(da * 30 - t * 1.5) * math.exp(-da * 2.2) +
                math.sin(db * 30 - t * 1.5) * math.exp(-db * 2.2)) /
            2;
        final ex = x - cx, ey = y - cy;
        final fade = math.exp(-(ex * ex + ey * ey) * 3.2);
        final v = (.5 + ring).clamp(0.0, 1.0);
        value[row * cols + col] = v * v * fade * .85;
      }
    }
  }
}

/// A dithered spiral galaxy turning slowly among twinkling stars.
class GalaxyScene extends DotScene {
  @override
  final style = const DotStyle(
    pitchX: 3.4,
    pitchY: 3.4,
    size: .9,
    round: false,
  );

  Float32List _phase = Float32List(0), _disk = Float32List(0);

  @override
  void reset() {
    _phase = Float32List(cols * rows);
    _disk = Float32List(cols * rows);
    final half = math.min(cols, rows) / 2;
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final x = (col - cols / 2) / half;
        final y = (row - rows / 2) / half / .62;
        final r = math.sqrt(x * x + y * y) + 1e-4;
        final i = row * cols + col;
        _phase[i] = 2 * math.atan2(y, x) - 5.2 * math.log(r + .04);
        _disk[i] = math.exp(-r * 2.4) * 1.15 + math.exp(-r * r * 45) * 1.3;
      }
    }
  }

  @override
  void step(double t, double dt) {
    if (_phase.length != cols * rows) return;
    final turn = t * .24;
    for (var i = 0; i < value.length; i++) {
      final a = .5 + .5 * math.cos(_phase[i] - turn);
      var v = _disk[i] * (.18 + .82 * a * a * a);
      final h = hash01(i * 2654435761);
      if (h > .9965) v = math.max(v, .55 + .45 * math.sin(t * 2.5 + h * 40));
      value[i] = v.clamp(0.0, 1.0);
    }
  }
}
