import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';

/// Agent Thinking: a 3×3 dot grid with a diagonal wavefront gliding
/// top-left → bottom-right (a comet head with a fading tail, one step every
/// 80 ms), a shimmering label and an elapsed timer.
class AppAgentThinking extends StatefulWidget {
  const AppAgentThinking({
    super.key,
    this.label = 'Thinking',
    this.showTimer = true,
    this.color,
  });

  final String label;
  final bool showTimer;

  /// Defaults to the secondary text colour.
  final Color? color;

  @override
  State<AppAgentThinking> createState() => _AppAgentThinkingState();
}

class _AppAgentThinkingState extends State<AppAgentThinking>
    with SingleTickerProviderStateMixin {
  static const _seed = [0.55, 0.3, 0.15, 0.85, 0.55, 0.3, 1.0, 0.85, 0.55];
  List<double> _dots = _seed;
  double _phase = 0;
  Timer? _tick;
  final _started = DateTime.now();
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _tick?.cancel();
      _tick = null;
      _shimmer.stop();
    } else {
      _tick ??= Timer.periodic(const Duration(milliseconds: 80), (_) {
        if (!mounted) return;
        setState(() {
          _phase = (_phase + 1 / 8) % 1;
          _dots = _opacities(_phase);
        });
      });
    }
  }

  static List<double> _opacities(double phase) => [
    for (var i = 0; i < 9; i++)
      () {
        final col = i % 3, row = i ~/ 3;
        final s = ((col + row) / 4) * (3 / 4);
        final behind = (phase - s + 1) % 1;
        final lit = math.pow(math.max(0, 1 - behind / .3), 1.5).toDouble();
        return .12 + .88 * lit;
      }(),
  ];

  @override
  void dispose() {
    _tick?.cancel();
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tone = widget.color ?? p.textMuted;
    final elapsed = DateTime.now().difference(_started).inMilliseconds / 1000;
    return Semantics(
      liveRegion: true,
      label: widget.label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: Wrap(
              spacing: 2,
              runSpacing: 2,
              children: [
                for (final o in _dots)
                  AnimatedOpacity(
                    opacity: o,
                    duration: const Duration(milliseconds: 220),
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: tone,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AnimatedBuilder(
            animation: _shimmer,
            builder: (context, child) => ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (rect) {
                // A highlight travelling across the label, 3× its width.
                final t = _shimmer.value;
                final w = rect.width * 3;
                final left = rect.width * 2 - t * w;
                return LinearGradient(
                  colors: [
                    tone.withValues(alpha: tone.a * .55),
                    tone,
                    tone.withValues(alpha: tone.a * .55),
                  ],
                  stops: const [.3, .5, .7],
                ).createShader(Rect.fromLTWH(left, 0, w, rect.height));
              },
              child: child,
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontFamily: AppTheme.uiFont,
                fontSize: Fs.body,
                height: Fs.lineHeight(Fs.body),
                fontWeight: FontWeight.w500,
                color: tone,
              ),
            ),
          ),
          if (widget.showTimer) ...[
            const SizedBox(width: 10),
            Text(
              '${elapsed.toStringAsFixed(1)}s',
              style: AppTheme.mono(size: Fs.caption, color: p.textFaint)
                  .copyWith(
                    height: 1.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
