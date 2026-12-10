import 'dart:math' as math;
import 'dart:typed_data';

import 'dot_scenes.dart';

/// Every character a scene may draw. The renderer rasterises these once
/// into a glyph atlas; scenes store indexes into this string.
const String kAsciiGlyphs = r" .,'`:;-~=+*!?xo0O#%@$&|/\<>[]{}()1ilZ";

/// Light to dark, for scenes that only produce a brightness.
const String kAsciiRamp = ' .:-=+*#%@';

final Map<String, int> _glyphIndex = {
  for (var i = 0; i < kAsciiGlyphs.length; i++) kAsciiGlyphs[i]: i,
};

/// Index of [char] in [kAsciiGlyphs].
int glyphOf(String char) => _glyphIndex[char] ?? 0;

final List<int> _ramp = [for (final c in kAsciiRamp.split('')) glyphOf(c)];

/// The animations offered in Settings → Appearance. Text scenes draw
/// characters; dot scenes draw a dot matrix or 1-bit dither. They scale to
/// any window size and take the theme's colours.
enum AsciiSceneKind {
  waves('Waves'),
  rain('Rain'),
  stars('Starfield'),
  fire('Embers'),
  life('Life'),
  torus('Ring'),
  touch('Touch'),
  clouds('Clouds'),
  halftone('Halftone'),
  galaxy('Galaxy');

  const AsciiSceneKind(this.label);
  final String label;

  static AsciiSceneKind? byName(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }

  /// Drawn as dots rather than characters.
  bool get dots => index >= touch.index;

  BackdropScene create({int seed = 7}) => switch (this) {
    waves => WavesScene(),
    rain => RainScene(seed),
    stars => StarsScene(seed),
    fire => FireScene(seed),
    life => LifeScene(seed),
    torus => TorusScene(),
    touch => TouchScene(),
    clouds => CloudsScene(),
    halftone => HalftoneScene(),
    galaxy => GalaxyScene(),
  };
}

/// Any background animation on a grid of cells.
abstract class BackdropScene {
  int cols = 0;
  int rows = 0;

  /// Brings a fresh scene to a lived-in state, so the first frame (and a
  /// still preview) already shows something.
  void warmUp(double t) => step(t, 1 / 24);

  /// Advances to time [t] (seconds); [dt] is the time since the last step.
  void step(double t, double dt);
}

/// A grid animation. Each step writes a glyph index and an opacity per cell.
abstract class AsciiScene extends BackdropScene {
  /// Cell height divided by cell width (about 2 for monospace text), so
  /// shapes are not stretched.
  double aspect = 2;

  Uint8List glyph = Uint8List(0);
  Float32List alpha = Float32List(0);

  void resize(int cols, int rows, double aspect) {
    if (cols == this.cols && rows == this.rows && aspect == this.aspect) {
      return;
    }
    this.cols = cols;
    this.rows = rows;
    this.aspect = aspect;
    glyph = Uint8List(cols * rows);
    alpha = Float32List(cols * rows);
    reset();
  }

  /// Called after a resize; scenes rebuild their state for the new grid.
  void reset() {}

  /// Writes a brightness 0..1 through the shared ramp.
  void shade(int i, double v) {
    if (v <= .02) {
      glyph[i] = 0;
      alpha[i] = 0;
      return;
    }
    final c = v.clamp(0.0, 1.0);
    glyph[i] = _ramp[(c * (_ramp.length - 1)).round()];
    alpha[i] = .25 + .75 * c;
  }
}

/// Interfering sine waves: a slow, calm surface.
class WavesScene extends AsciiScene {
  @override
  void step(double t, double dt) {
    final w = cols.toDouble();
    for (var y = 0; y < rows; y++) {
      final ny = y * aspect / w;
      for (var x = 0; x < cols; x++) {
        final nx = x / w;
        final dx = nx - .5, dy = ny - .35;
        var v =
            math.sin(nx * 9 + t * .9) +
            math.sin((nx * .6 + ny) * 11 - t * 1.1) +
            math.sin(math.sqrt(dx * dx + dy * dy) * 16 - t * 1.4);
        v = (v + 3) / 6;
        shade(y * cols + x, math.pow(v, 2.2).toDouble());
      }
    }
  }
}

/// Columns of falling characters with fading tails.
class RainScene extends AsciiScene {
  RainScene(int seed) : _rnd = math.Random(seed);
  final math.Random _rnd;
  static final _chars = [
    for (final c in r'01<>/\|[]{}()=+*!?xoZil$&%#'.split('')) glyphOf(c),
  ];
  late Float32List _head, _speed, _length;

  @override
  void reset() {
    _head = Float32List(cols);
    _speed = Float32List(cols);
    _length = Float32List(cols);
    for (var x = 0; x < cols; x++) {
      _spawn(x);
      _head[x] = _rnd.nextDouble() * rows * 1.5 - rows * .5;
    }
    for (var i = 0; i < glyph.length; i++) {
      glyph[i] = _chars[_rnd.nextInt(_chars.length)];
    }
  }

  void _spawn(int x) {
    _head[x] = -_rnd.nextDouble() * rows * .6;
    _speed[x] = 6 + _rnd.nextDouble() * 14;
    _length[x] = 4 + _rnd.nextDouble() * rows * .45;
  }

  @override
  void step(double t, double dt) {
    for (var x = 0; x < cols; x++) {
      _head[x] += _speed[x] * dt;
      if (_head[x] - _length[x] > rows) _spawn(x);
      final head = _head[x], len = _length[x];
      for (var y = 0; y < rows; y++) {
        final i = y * cols + x;
        final d = head - y;
        if (d < 0 || d > len) {
          alpha[i] = 0;
          continue;
        }
        // Characters flicker now and then, the head always.
        if (d < 1 || _rnd.nextDouble() < .02) {
          glyph[i] = _chars[_rnd.nextInt(_chars.length)];
        }
        alpha[i] = d < 1 ? 1 : .15 + .65 * (1 - d / len);
      }
    }
  }
}

/// Stars flying towards the viewer from the centre.
class StarsScene extends AsciiScene {
  StarsScene(int seed) : _rnd = math.Random(seed);
  final math.Random _rnd;
  late Float32List _x, _y, _z;
  static final _near = [
    glyphOf('.'),
    glyphOf('+'),
    glyphOf('*'),
    glyphOf('o'),
    glyphOf('@'),
  ];

  @override
  void reset() {
    final n = math.max(40, cols * rows ~/ 28);
    _x = Float32List(n);
    _y = Float32List(n);
    _z = Float32List(n);
    for (var i = 0; i < n; i++) {
      _place(i);
      _z[i] = .05 + _rnd.nextDouble() * .95;
    }
  }

  void _place(int i) {
    _x[i] = _rnd.nextDouble() * 2 - 1;
    _y[i] = _rnd.nextDouble() * 2 - 1;
    _z[i] = 1;
  }

  @override
  void step(double t, double dt) {
    alpha.fillRange(0, alpha.length, 0);
    final cx = cols / 2, cy = rows / 2;
    final scale = cols / 2;
    for (var i = 0; i < _z.length; i++) {
      _z[i] -= dt * .22;
      if (_z[i] <= .03) _place(i);
      final z = _z[i];
      final col = (cx + _x[i] / z * scale * .5).round();
      final row = (cy + _y[i] / z * scale * .5 / aspect).round();
      if (col < 0 || col >= cols || row < 0 || row >= rows) {
        _place(i);
        continue;
      }
      final b = (1 - z).clamp(0.0, 1.0);
      final cell = row * cols + col;
      if (b * .9 + .1 < alpha[cell]) continue;
      glyph[cell] = _near[(b * (_near.length - 1)).round()];
      alpha[cell] = .1 + .9 * b;
    }
  }
}

/// Glowing embers rising from the bottom edge.
class FireScene extends AsciiScene {
  FireScene(int seed) : _rnd = math.Random(seed);
  final math.Random _rnd;
  late Float32List _heat;
  double _carry = 0;

  @override
  void reset() => _heat = Float32List(cols * rows);

  @override
  void warmUp(double t) {
    for (var i = 0; i < 90; i++) {
      _tick();
    }
    step(t, 0);
  }

  @override
  void step(double t, double dt) {
    // Fixed simulation rate so speed does not depend on the frame rate.
    _carry += dt;
    while (_carry >= 1 / 30) {
      _carry -= 1 / 30;
      _tick();
    }
    for (var i = 0; i < _heat.length; i++) {
      shade(i, _heat[i] * 1.2);
    }
  }

  void _tick() {
    final last = (rows - 1) * cols;
    for (var x = 0; x < cols; x++) {
      _heat[last + x] = _rnd.nextDouble() < .6
          ? .75 + _rnd.nextDouble() * .25
          : _rnd.nextDouble() * .4;
    }
    // Flames reach about half the height.
    final cool = 1.0 / math.max(rows, 8);
    for (var y = 0; y < rows - 1; y++) {
      for (var x = 0; x < cols; x++) {
        final below = (y + 1) * cols;
        final below2 = math.min(y + 2, rows - 1) * cols;
        final l = x > 0 ? x - 1 : x, r = x < cols - 1 ? x + 1 : x;
        final v =
            (_heat[below + l] +
                _heat[below + x] +
                _heat[below + r] +
                _heat[below2 + x]) /
            4;
        _heat[y * cols + x] = math.max(0, v - _rnd.nextDouble() * cool * 2);
      }
    }
  }
}

/// Conway's Game of Life with fading trails; reseeds when it settles.
class LifeScene extends AsciiScene {
  LifeScene(int seed) : _rnd = math.Random(seed);
  final math.Random _rnd;
  late Uint8List _cells, _next;
  late Float32List _trail;
  double _carry = 0;
  int _lastCount = -1, _still = 0;

  @override
  void reset() {
    _cells = Uint8List(cols * rows);
    _next = Uint8List(cols * rows);
    _trail = Float32List(cols * rows);
    _seed(all: true);
  }

  void _seed({bool all = false}) {
    if (all) {
      for (var i = 0; i < _cells.length; i++) {
        _cells[i] = _rnd.nextDouble() < .22 ? 1 : 0;
      }
      return;
    }
    // A fresh patch somewhere keeps a settled board going.
    final w = math.min(cols, 16), h = math.min(rows, 10);
    final ox = _rnd.nextInt(math.max(1, cols - w));
    final oy = _rnd.nextInt(math.max(1, rows - h));
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (_rnd.nextDouble() < .4) _cells[(oy + y) * cols + ox + x] = 1;
      }
    }
  }

  @override
  void step(double t, double dt) {
    _carry += dt;
    while (_carry >= .12) {
      _carry -= .12;
      _generation();
    }
    for (var i = 0; i < _cells.length; i++) {
      if (_cells[i] == 1) {
        glyph[i] = glyphOf('o');
        alpha[i] = 1;
      } else if (_trail[i] > .04) {
        glyph[i] = glyphOf('.');
        alpha[i] = _trail[i];
      } else {
        alpha[i] = 0;
      }
    }
  }

  void _generation() {
    var count = 0;
    for (var y = 0; y < rows; y++) {
      final up = ((y - 1 + rows) % rows) * cols;
      final mid = y * cols;
      final down = ((y + 1) % rows) * cols;
      for (var x = 0; x < cols; x++) {
        final l = (x - 1 + cols) % cols, r = (x + 1) % cols;
        final n =
            _cells[up + l] +
            _cells[up + x] +
            _cells[up + r] +
            _cells[mid + l] +
            _cells[mid + r] +
            _cells[down + l] +
            _cells[down + x] +
            _cells[down + r];
        final i = mid + x;
        final alive = _cells[i] == 1 ? (n == 2 || n == 3) : n == 3;
        _next[i] = alive ? 1 : 0;
        if (alive) count++;
        _trail[i] = _cells[i] == 1 && !alive ? .45 : _trail[i] * .8;
      }
    }
    final swap = _cells;
    _cells = _next;
    _next = swap;
    _still = (count - _lastCount).abs() <= 2 ? _still + 1 : 0;
    _lastCount = count;
    if (count < _cells.length * .03 || _still > 25) {
      _seed();
      _still = 0;
    }
  }
}

/// A shaded ring turning in 3D.
class TorusScene extends AsciiScene {
  late Float32List _depth;
  static final _ramp = [for (final c in '.,-~:;=!*#\$@'.split('')) glyphOf(c)];

  @override
  void reset() => _depth = Float32List(cols * rows);

  @override
  void step(double t, double dt) {
    alpha.fillRange(0, alpha.length, 0);
    _depth.fillRange(0, _depth.length, 0);
    final a = t * .5, b = t * .3;
    final cosA = math.cos(a), sinA = math.sin(a);
    final cosB = math.cos(b), sinB = math.sin(b);
    const r1 = 1.0, r2 = 2.0, k2 = 5.0;
    // Ring spans about 60% of the shorter side.
    final size = math.min(cols.toDouble(), rows * aspect);
    final k1 = size * k2 * .6 / (2 * (r1 + r2));
    final cx = cols / 2, cy = rows / 2;
    final thetaStep = math.max(.02, 6 / size);
    final phiStep = math.max(.006, 2 / size);
    for (var theta = 0.0; theta < 2 * math.pi; theta += thetaStep) {
      final ct = math.cos(theta), st = math.sin(theta);
      for (var phi = 0.0; phi < 2 * math.pi; phi += phiStep) {
        final cp = math.cos(phi), sp = math.sin(phi);
        final circleX = r2 + r1 * ct, circleY = r1 * st;
        final x =
            circleX * (cosB * cp + sinA * sinB * sp) - circleY * cosA * sinB;
        final y =
            circleX * (sinB * cp - sinA * cosB * sp) + circleY * cosA * cosB;
        final z = k2 + cosA * circleX * sp + circleY * sinA;
        final ooz = 1 / z;
        final col = (cx + k1 * ooz * x).toInt();
        final row = (cy - k1 * ooz * y / aspect).toInt();
        if (col < 0 || col >= cols || row < 0 || row >= rows) continue;
        final lum =
            cp * ct * sinB -
            cosA * ct * sp -
            sinA * st +
            cosB * (cosA * st - ct * sinA * sp);
        final i = row * cols + col;
        if (ooz <= _depth[i]) continue;
        _depth[i] = ooz;
        final l = ((lum + 1.4142) / 2.8284).clamp(0.0, 1.0);
        glyph[i] = _ramp[(l * (_ramp.length - 1)).round()];
        alpha[i] = .3 + .7 * l;
      }
    }
  }
}
