import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import 'pressable.dart';

/// File Upload: a dashed drop zone (radius 14) with an icon disc, a
/// title and a hint. Dragging files over it turns the dashes to the accent,
/// tints the surface and lifts the icon; clicking it browses instead.
class AppFileDrop extends StatefulWidget {
  const AppFileDrop({
    super.key,
    required this.title,
    required this.hint,
    required this.onFiles,
    this.onBrowse,
    this.icon = LucideIcons.upload,
    this.height = 132,
  });

  final String title;
  final String hint;
  final ValueChanged<List<String>> onFiles;
  final VoidCallback? onBrowse;
  final IconData icon;
  final double height;

  @override
  State<AppFileDrop> createState() => _AppFileDropState();
}

class _AppFileDropState extends State<AppFileDrop> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DropTarget(
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (d) {
        setState(() => _over = false);
        final paths = [for (final f in d.files) f.path];
        if (paths.isNotEmpty) widget.onFiles(paths);
      },
      child: AppPressable(
        onTap: widget.onBrowse,
        pressScale: 1,
        semanticLabel: widget.title,
        builder: (context, st) {
          final active = _over || st.hover;
          return TweenAnimationBuilder<double>(
            tween: Tween(end: _over ? 1 : (st.hover ? .4 : 0)),
            duration: Motion.normal,
            curve: Motion.curve,
            builder: (context, t, _) => CustomPaint(
              foregroundPainter: _DashedRRect(
                color: Color.lerp(p.borderBtnHover, p.accentShade(500), t)!,
                radius: Rad.lg,
              ),
              child: Container(
                height: widget.height,
                decoration: BoxDecoration(
                  color: Color.lerp(p.bgSecondary, p.tint, t),
                  borderRadius: BorderRadius.circular(Rad.lg),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Transform.translate(
                      offset: Offset(0, -4 * t),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: p.bgPrimary,
                          shape: BoxShape.circle,
                          border: Border.all(color: p.borderBtn),
                          boxShadow: active ? p.shadowMd : p.shadowXs,
                        ),
                        child: Icon(
                          _over ? LucideIcons.arrowDownToLine : widget.icon,
                          size: 18,
                          color: Color.lerp(
                            p.iconSecondary,
                            p.accentShade(600),
                            t,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      widget.title,
                      style: AppTheme.ts(
                        Fs.body,
                        weight: FontWeight.w500,
                        color: p.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.hint,
                      textAlign: TextAlign.center,
                      style: AppTheme.ts(Fs.caption, color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DashedRRect extends CustomPainter {
  _DashedRRect({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(.75),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    const dash = 6.0, gap = 5.0;
    for (final ui.PathMetric m in (Path()..addRRect(rrect)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += dash + gap) {
        canvas.drawPath(m.extractPath(d, d + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRect old) => old.color != color;
}
