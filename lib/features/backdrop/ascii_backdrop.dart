import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import 'ascii_scenes.dart';
import 'dot_scenes.dart';

/// What the background animation looks like, from the user's settings.
@immutable
class BackdropStyle {
  const BackdropStyle({
    required this.kind,
    required this.behindNotes,
    required this.intensity,
    required this.speed,
    required this.accent,
  });

  final AsciiSceneKind kind;
  final bool behindNotes;
  final double intensity;
  final double speed;
  final bool accent;

  @override
  bool operator ==(Object other) =>
      other is BackdropStyle &&
      other.kind == kind &&
      other.behindNotes == behindNotes &&
      other.intensity == intensity &&
      other.speed == speed &&
      other.accent == accent;

  @override
  int get hashCode => Object.hash(kind, behindNotes, intensity, speed, accent);
}

/// The chosen animation, or null when it is off.
final backdropStyleProvider = Provider<BackdropStyle?>((ref) {
  final s = ref.watch(settingsProvider);
  final kind = AsciiSceneKind.byName(s.backdrop);
  if (kind == null) return null;
  return BackdropStyle(
    kind: kind,
    behindNotes: s.backdropBehindNotes,
    intensity: s.backdropIntensity,
    speed: s.backdropSpeed,
    accent: s.backdropAccent,
  );
});

/// The animation layer behind the note area: full strength on the empty
/// screen, toned down behind a note so text stays easy to read.
class WorkspaceBackdrop extends ConsumerWidget {
  const WorkspaceBackdrop({super.key, required this.noteOpen});

  final bool noteOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(backdropStyleProvider);
    if (style == null || (noteOpen && !style.behindNotes)) {
      return const SizedBox.shrink();
    }
    final p = context.palette;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AsciiBackdrop(
          key: ValueKey(style.kind),
          kind: style.kind,
          color: style.accent ? p.accent : p.textMuted,
          opacity: style.intensity * (noteOpen ? .4 : 1),
          speed: style.speed,
        ),
      ),
    );
  }
}

/// True when the note area should let the animation show through.
bool backdropShowsBehind(WidgetRef ref, {required bool noteOpen}) {
  final style = ref.watch(backdropStyleProvider);
  return style != null && (!noteOpen || style.behindNotes);
}

/// Plays one [AsciiSceneKind] over its whole box.
class AsciiBackdrop extends StatefulWidget {
  const AsciiBackdrop({
    super.key,
    required this.kind,
    required this.color,
    this.opacity = 1,
    this.speed = 1,
    this.fontSize = 13,
    this.animate = true,
    this.fps = 24,
  });

  final AsciiSceneKind kind;
  final Color color;
  final double opacity;
  final double speed;
  final double fontSize;

  /// False shows a still frame (previews that are not hovered).
  final bool animate;
  final int fps;

  @override
  State<AsciiBackdrop> createState() => _AsciiBackdropState();
}

class _AsciiBackdropState extends State<AsciiBackdrop> {
  late BackdropScene _scene = widget.kind.create();
  final _frame = ValueNotifier<int>(0);
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  // Starts from the window's current state: a window opened in the
  // background does not animate until it comes forward.
  bool _foreground =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool _tickerEnabled = true;
  double _time = 0;
  final _clock = Stopwatch();
  _GlyphAtlas? _atlas;

  @override
  void initState() {
    super.initState();
    _loadSource();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        // Paused while the window is in the background or minimised.
        _foreground = state == AppLifecycleState.resumed;
        _sync();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    if (_atlas == null ||
        _atlas!.dpr != dpr ||
        _atlas!.fontSize != widget.fontSize) {
      _atlas?.dispose();
      _atlas = _GlyphAtlas(fontSize: widget.fontSize, dpr: dpr);
    }
    _sync();
  }

  @override
  void didUpdateWidget(AsciiBackdrop old) {
    super.didUpdateWidget(old);
    if (old.kind != widget.kind) {
      _scene = widget.kind.create();
      _time = 0;
      _loadSource();
    }
    if (old.fontSize != widget.fontSize) {
      _atlas?.dispose();
      _atlas = _GlyphAtlas(
        fontSize: widget.fontSize,
        dpr: MediaQuery.devicePixelRatioOf(context),
      );
    }
    _sync();
  }

  /// Picture-based dot scenes decode their picture first; until then they
  /// draw nothing.
  void _loadSource() {
    final scene = _scene;
    if (scene is! DotScene || scene.asset == null || scene.source != null) {
      return;
    }
    Luma.load(scene.asset!).then((luma) {
      if (!mounted || scene != _scene || luma == null) return;
      scene.source = luma;
      if (scene.cols > 0) {
        scene
          ..reset()
          ..warmUp(_time);
      }
      _frame.value++;
    });
  }

  bool get _running =>
      widget.animate &&
      // Nothing to see: no frames at all.
      widget.opacity > 0 &&
      _foreground &&
      _tickerEnabled &&
      !MediaQuery.disableAnimationsOf(context);

  /// Starts or stops the timer. A timer (not a ticker) so frames are only
  /// produced at [AsciiBackdrop.fps], not at the display's refresh rate.
  void _sync() {
    if (_running) {
      if (_timer != null) return;
      _clock
        ..reset()
        ..start();
      var last = 0;
      _timer = Timer.periodic(Duration(milliseconds: 1000 ~/ widget.fps), (_) {
        final now = _clock.elapsedMilliseconds;
        // Long gaps (sleep, a breakpoint) do not fast-forward the scene.
        final dt = ((now - last) / 1000).clamp(0.0, .1) * widget.speed;
        last = now;
        _advance(dt);
      });
    } else {
      _timer?.cancel();
      _timer = null;
      _clock.stop();
    }
  }

  void _advance(double dt) {
    if (_scene.cols == 0) return;
    _time += dt;
    _scene.step(_time, dt);
    _frame.value++;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _frame.dispose();
    _atlas?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final atlas = _atlas!;
    return LayoutBuilder(
      builder: (context, cons) {
        if (!cons.hasBoundedWidth || !cons.hasBoundedHeight) {
          return const SizedBox.shrink();
        }
        final scene = _scene;
        if (scene is DotScene) {
          // Previews pass a smaller font size; the dots shrink with it.
          final scale = widget.fontSize / 13;
          final cols = (cons.maxWidth / (scene.style.pitchX * scale)).ceil();
          final rows = (cons.maxHeight / (scene.style.pitchY * scale)).ceil();
          if (cols != scene.cols || rows != scene.rows) {
            scene.resize(cols, rows);
            _time = 2;
            scene.warmUp(_time);
          }
          return RepaintBoundary(
            child: CustomPaint(
              size: Size(cons.maxWidth, cons.maxHeight),
              painter: _DotPainter(
                scene: scene,
                scale: scale,
                color: widget.color,
                opacity: widget.opacity.clamp(0.0, 1.0),
                repaint: _frame,
              ),
            ),
          );
        }
        final glyphs = scene as AsciiScene;
        final cols = (cons.maxWidth / atlas.cellW).ceil();
        final rows = (cons.maxHeight / atlas.cellH).ceil();
        if (cols != glyphs.cols || rows != glyphs.rows) {
          glyphs.resize(cols, rows, atlas.cellH / atlas.cellW);
          // Start a little into the animation so the first frame (and
          // still previews) already show something.
          _time = 2;
          _scene.warmUp(_time);
        }
        return RepaintBoundary(
          child: CustomPaint(
            size: Size(cons.maxWidth, cons.maxHeight),
            painter: _AsciiPainter(
              scene: glyphs,
              atlas: atlas,
              color: widget.color,
              opacity: widget.opacity.clamp(0.0, 1.0),
              repaint: _frame,
            ),
          ),
        );
      },
    );
  }
}

/// Every glyph of [kAsciiGlyphs] drawn once in white, side by side.
class _GlyphAtlas {
  _GlyphAtlas({required this.fontSize, required this.dpr}) {
    final style = AppTheme.mono(size: fontSize, height: 1, color: Colors.white);
    final probe = TextPainter(
      text: TextSpan(text: 'M', style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    cellW = probe.width.ceilToDouble();
    cellH = (fontSize * 1.25).ceilToDouble();
    probe.dispose();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(dpr);
    for (var i = 0; i < kAsciiGlyphs.length; i++) {
      final tp = TextPainter(
        text: TextSpan(text: kAsciiGlyphs[i], style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(i * cellW + (cellW - tp.width) / 2, (cellH - tp.height) / 2),
      );
      tp.dispose();
    }
    final picture = recorder.endRecording();
    image = picture.toImageSync(
      (kAsciiGlyphs.length * cellW * dpr).ceil(),
      (cellH * dpr).ceil(),
    );
    picture.dispose();
  }

  final double fontSize;
  final double dpr;
  late final double cellW;
  late final double cellH;
  late final ui.Image image;

  void dispose() => image.dispose();
}

class _AsciiPainter extends CustomPainter {
  _AsciiPainter({
    required this.scene,
    required this.atlas,
    required this.color,
    required this.opacity,
    required super.repaint,
  });

  final AsciiScene scene;
  final _GlyphAtlas atlas;
  final Color color;
  final double opacity;

  Float32List _transforms = Float32List(0);
  Float32List _rects = Float32List(0);
  Int32List _colors = Int32List(0);

  @override
  void paint(Canvas canvas, Size size) {
    final cells = scene.cols * scene.rows;
    if (cells == 0 || opacity <= 0) return;
    if (_colors.length < cells) {
      _transforms = Float32List(cells * 4);
      _rects = Float32List(cells * 4);
      _colors = Int32List(cells);
    }
    final scale = 1 / atlas.dpr;
    final gw = atlas.cellW * atlas.dpr, gh = atlas.cellH * atlas.dpr;
    final rgb = color.toARGB32() & 0x00FFFFFF;
    final baseAlpha = color.a * opacity;
    var n = 0;
    for (var row = 0; row < scene.rows; row++) {
      for (var col = 0; col < scene.cols; col++) {
        final i = row * scene.cols + col;
        final g = scene.glyph[i];
        final a = scene.alpha[i];
        if (g == 0 || a <= .01) continue;
        final alpha = (a * baseAlpha * 255).round();
        if (alpha <= 0) continue;
        final t = n * 4;
        _transforms[t] = scale;
        _transforms[t + 1] = 0;
        _transforms[t + 2] = col * atlas.cellW;
        _transforms[t + 3] = row * atlas.cellH;
        _rects[t] = g * gw;
        _rects[t + 1] = 0;
        _rects[t + 2] = (g + 1) * gw;
        _rects[t + 3] = gh;
        _colors[n] = (alpha.clamp(0, 255) << 24) | rgb;
        n++;
      }
    }
    if (n == 0) return;
    canvas.drawRawAtlas(
      atlas.image,
      Float32List.sublistView(_transforms, 0, n * 4),
      Float32List.sublistView(_rects, 0, n * 4),
      Int32List.sublistView(_colors, 0, n),
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_AsciiPainter old) =>
      old.scene != scene ||
      old.atlas != atlas ||
      old.color != color ||
      old.opacity != opacity;
}

/// Draws a [DotScene]: each cell's brightness is ordered-dithered into a
/// few tiers (or, for halftone, a dot size), and every tier is one
/// `drawRawPoints` call.
class _DotPainter extends CustomPainter {
  _DotPainter({
    required this.scene,
    required this.scale,
    required this.color,
    required this.opacity,
    required super.repaint,
  });

  final DotScene scene;
  final double scale;
  final Color color;
  final double opacity;

  static final _bayer = Float32List.fromList([
    for (final b in const [
      0,
      8,
      2,
      10,
      12,
      4,
      14,
      6,
      3,
      11,
      1,
      9,
      15,
      7,
      13,
      5,
    ])
      (b + .5) / 16,
  ]);
  Float32List _points = Float32List(0);
  Uint8List _level = Uint8List(0);
  Float32List _xs = Float32List(0);
  double _xsPitch = 0;

  @override
  void paint(Canvas canvas, Size size) {
    final cols = scene.cols, rows = scene.rows;
    final cells = cols * rows;
    if (cells == 0 || opacity <= 0 || scene.value.length != cells) return;
    if (_level.length < cells) {
      _level = Uint8List(cells);
      _points = Float32List(cells * 2);
    }
    final style = scene.style;
    final levels = style.levels;
    final counts = List<int>.filled(levels + 1, 0);
    final value = scene.value;
    final halftone = style.halftone;
    for (var row = 0; row < rows; row++) {
      final dither = (row & 3) * 4;
      final base = row * cols;
      for (var col = 0; col < cols; col++) {
        final i = base + col;
        final f = value[i] * levels;
        int k;
        if (halftone) {
          k = f.round();
        } else {
          final whole = f.floor();
          k = whole + (f - whole > _bayer[dither + (col & 3)] ? 1 : 0);
        }
        // Same as clamp(0, levels), without boxing a num per cell.
        if (k < 0) {
          k = 0;
        } else if (k > levels) {
          k = levels;
        }
        _level[i] = k;
        counts[k]++;
      }
    }
    final start = List<int>.filled(levels + 2, 0);
    for (var k = 1; k <= levels; k++) {
      start[k + 1] = start[k] + counts[k];
    }
    final fill = List<int>.of(start);
    final px = style.pitchX * scale, py = style.pitchY * scale;
    // Column positions do not change between frames.
    if (_xs.length != cols || _xsPitch != px) {
      _xs = Float32List(cols);
      for (var col = 0; col < cols; col++) {
        _xs[col] = (col + .5) * px;
      }
      _xsPitch = px;
    }
    final xs = _xs;
    for (var row = 0; row < rows; row++) {
      final y = (row + .5) * py;
      final base = row * cols;
      for (var col = 0; col < cols; col++) {
        final k = _level[base + col];
        if (k == 0) continue;
        final at = fill[k]++ * 2;
        _points[at] = xs[col];
        _points[at + 1] = y;
      }
    }
    final pitch = math.min(px, py);
    final rgb = color.withValues(alpha: 1);
    for (var k = 1; k <= levels; k++) {
      if (counts[k] == 0) continue;
      final share = k / levels;
      final paint = Paint()
        ..strokeCap = style.round ? StrokeCap.round : StrokeCap.square
        ..isAntiAlias = style.round || pitch * style.size < 2
        ..strokeWidth = math.max(
          .6,
          pitch * style.size * (style.halftone ? math.sqrt(share) : 1),
        )
        ..color = rgb.withValues(
          alpha:
              color.a *
              opacity *
              (style.halftone ? 1 : .08 + .92 * math.pow(share, 1.5)),
        );
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_points, start[k] * 2, start[k + 1] * 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.scene != scene ||
      old.scale != scale ||
      old.color != color ||
      old.opacity != opacity;
}
