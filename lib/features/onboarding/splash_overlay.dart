import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// The launch animation, shown over the app on every start (two seconds):
/// the Markbit "M" fades in silver, a wave of electric-blue light runs
/// through it, lighting its edges from inside and throwing a halo around
/// it, then the screen fades to the app. A click skips it; reduced-motion
/// settings skip it entirely.
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({super.key, required this.child});
  final Widget child;

  /// The whole animation, fade to the app included.
  static const duration = Duration(milliseconds: 2000);

  static const logo = 'assets/brand/markbit_logo.png';
  static const rim = 'assets/brand/markbit_rim.png';
  static const halo = 'assets/brand/markbit_halo.png';

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

/// Where the fade to the app begins, as a share of the animation.
const double _fadeStart = .8;

class _SplashOverlayState extends State<SplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: SplashOverlay.duration,
  );
  bool _done = false;
  bool _started = false;
  Timer? _startCap;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
        _release();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_done || _started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _done = true;
      return;
    }
    // Start once the three layers are decoded, so the second is not spent
    // on blank frames; never wait more than a moment for them.
    _startCap = Timer(const Duration(milliseconds: 150), _start);
    Future.wait([
      for (final asset in const [
        SplashOverlay.logo,
        SplashOverlay.rim,
        SplashOverlay.halo,
      ])
        precacheImage(AssetImage(asset), context),
    ]).then((_) => _start(), onError: (_) => _start());
  }

  /// The three logo layers (about 7 MB decoded) are only needed once.
  static void _release() {
    for (final asset in const [
      SplashOverlay.logo,
      SplashOverlay.rim,
      SplashOverlay.halo,
    ]) {
      AssetImage(asset).evict();
    }
  }

  void _start() {
    _startCap?.cancel();
    if (!mounted || _done || _controller.isAnimating) return;
    if (_controller.value == 0) _controller.forward();
  }

  /// Jumps to the fade-out.
  void _skip() {
    if (_controller.value < _fadeStart) {
      _startCap?.cancel();
      _controller.forward(from: _fadeStart);
    }
  }

  @override
  void dispose() {
    _startCap?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            final fade = Curves.easeIn.transform(
              ((t - _fadeStart) / (1 - _fadeStart)).clamp(0.0, 1.0),
            );
            return Opacity(
              opacity: 1 - fade,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _skip,
                child: ColoredBox(
                  key: const ValueKey('splash'),
                  color: const Color(0xFF050507),
                  child: _NeonLogo(t: t, fade: fade),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The logo at animation progress [t] (0..1).
class _NeonLogo extends StatelessWidget {
  const _NeonLogo({required this.t, required this.fade});
  final double t, fade;

  static const _silver = Color(0xFFC4C7CF);
  static const _rimBlue = Color(0xFF5B9BFF);
  static const _haloBlue = Color(0xFF2D63FF);
  static const _wash = Color(0xFF7FB2FF);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final side = [size.width * .62, size.height * .66, 440.0].reduce(math.min);
    final appear = Curves.easeOutCubic.transform((t / .28).clamp(0.0, 1.0));
    // The wave crosses the logo from left to right between 5% and 80%.
    final wave = Curves.easeInOutSine.transform(
      ((t - .05) / .75).clamp(0.0, 1.0),
    );
    final centre = -.35 + 1.7 * wave;
    // A soft afterglow stays on the edges once the wave has passed.
    final afterglow = .3 + .3 * math.sin(math.pi * wave);

    /// One light layer, carried by the wave. [floor] is how much of it
    /// stays outside the wave.
    Widget layer(
      String asset,
      Color tint,
      double strength,
      double width, {
      double? floor,
      BlendMode blend = BlendMode.srcIn,
    }) => Opacity(
      opacity: (strength * appear).clamp(0.0, 1.0),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) =>
            _band(bounds, centre, width, floor ?? afterglow),
        child: Image.asset(
          asset,
          width: side,
          height: side,
          color: tint,
          colorBlendMode: blend,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );

    return Center(
      child: Transform.scale(
        scale: (.94 + .06 * appear) * (1 + .05 * fade),
        child: SizedBox.square(
          dimension: side,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Halo twice: a wide soft glow and a brighter one hugging the
              // outline.
              layer(SplashOverlay.halo, _haloBlue, .9, .7),
              layer(SplashOverlay.halo, _haloBlue, .8, .45, floor: .15),
              Opacity(
                opacity: appear,
                child: Image.asset(
                  SplashOverlay.logo,
                  width: side,
                  height: side,
                  color: _silver,
                  colorBlendMode: BlendMode.modulate,
                  filterQuality: FilterQuality.medium,
                ),
              ),
              // The wave tints the silver blue as it passes (the eyes stay
              // dark), then lights the edges from inside.
              layer(
                SplashOverlay.logo,
                _wash,
                .55,
                .5,
                floor: 0,
                blend: BlendMode.modulate,
              ),
              layer(SplashOverlay.rim, _rimBlue, 1, .55),
              layer(SplashOverlay.rim, _rimBlue, .7, .35, floor: 0),
            ],
          ),
        ),
      ),
    );
  }

  /// A horizontal band of light centred at [centre] (share of the width),
  /// over a faint [floor] everywhere else.
  static Shader _band(Rect bounds, double centre, double width, double floor) {
    final c = bounds.left + bounds.width * centre;
    final half = bounds.width * width / 2;
    final low = Colors.white.withValues(alpha: floor);
    return LinearGradient(
      colors: [low, Colors.white, Colors.white, low],
      stops: const [0, .38, .62, 1],
    ).createShader(
      Rect.fromLTRB(c - half, bounds.top, c + half, bounds.bottom),
    );
  }
}
