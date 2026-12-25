import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_palette.dart';
import '../../theme/app_theme.dart';
import '../../theme/tokens.dart';
import 'pressable.dart';

/// Takes files dragged in from other apps while its page is the one on top.
///
/// The app draws itself in a smaller or larger logical size at another
/// interface zoom, while the plugin reports positions in the pixels of the
/// window; this hands it the window's own scale so both agree.
class AppDropTarget extends StatelessWidget {
  const AppDropTarget({
    super.key,
    required this.onHover,
    required this.onFiles,
    required this.child,
  });

  /// Where in the window files are held over [child]; null once they left.
  final ValueChanged<Offset?> onHover;

  /// The paths of the dropped files, and where in the window they landed.
  final void Function(List<String> paths, Offset position) onFiles;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Pages below a dialog still get the events of the plugin.
    bool covered() => !(ModalRoute.of(context)?.isCurrent ?? true);
    void hover(DropEventDetails details) =>
        onHover(covered() ? null : details.globalPosition);
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(devicePixelRatio: View.of(context).devicePixelRatio),
      child: DropTarget(
        onDragEntered: hover,
        onDragUpdated: hover,
        onDragExited: (_) => onHover(null),
        onDragDone: (details) {
          onHover(null);
          final paths = [for (final file in details.files) file.path];
          if (paths.isEmpty || covered()) return;
          onFiles(paths, details.globalPosition);
        },
        child: MediaQuery(data: media, child: child),
      ),
    );
  }
}

/// File Upload: a dashed drop zone (radius 14) with an icon, a title and a
/// hint. Dragging files over it turns the dashes to the accent, tints the
/// surface and lifts the icon; clicking it browses instead.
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
    return AppDropTarget(
      onHover: (position) {
        final over = position != null;
        if (over != _over) setState(() => _over = over);
      },
      onFiles: (paths, _) => widget.onFiles(paths),
      child: AppPressable(
        onTap: widget.onBrowse,
        pressScale: 1,
        semanticLabel: widget.title,
        builder: (context, st) {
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
                      child: Icon(
                        _over ? LucideIcons.arrowDownToLine : widget.icon,
                        size: 24,
                        color: Color.lerp(p.iconSecondary, p.accentText, t),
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
