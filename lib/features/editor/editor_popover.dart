// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';

class EditorPopoverSurface extends StatelessWidget {
  const EditorPopoverSurface({
    super.key,
    required this.child,
    this.radius = 10,
  });

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: p.shadowDropdown,
      ),
      child: Material(
        color: p.isDark ? p.bgPrimaryActive : p.bgPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: corners,
          side: BorderSide(color: p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: const EdgeInsets.all(Rad.sm), child: child),
      ),
    );
  }
}

class EditorPopover extends StatefulWidget {
  const EditorPopover({
    super.key,
    required this.width,
    required this.anchor,
    required this.content,
    this.maxHeight = 360,
    this.preferAbove = false,
  });

  final double width;
  final double maxHeight;
  final bool preferAbove;
  final Widget Function(VoidCallback toggle) anchor;
  final Widget Function(VoidCallback close) content;

  @override
  State<EditorPopover> createState() => _EditorPopoverState();
}

class _EditorPopoverState extends State<EditorPopover> {
  final _portal = OverlayPortalController();
  final _anchorFocus = FocusScopeNode();
  final _tapGroup = Object();

  void _close({bool restoreFocus = true}) {
    if (!_portal.isShowing) return;
    _portal.hide();
    if (restoreFocus && _anchorFocus.focusedChild != null) {
      _anchorFocus.requestFocus();
    }
  }

  void _toggle() {
    if (_portal.isShowing) {
      _close();
    } else {
      _portal.show();
    }
  }

  @override
  void dispose() {
    _anchorFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    child: TapRegion(
      groupId: _tapGroup,
      onTapOutside: (_) => _close(restoreFocus: false),
      child: FocusScope(node: _anchorFocus, child: widget.anchor(_toggle)),
    ),
    overlayChildBuilder: (context, info) {
      final anchor = MatrixUtils.transformRect(
        info.childPaintTransform,
        Offset.zero & info.childSize,
      );
      final viewport = info.overlaySize;
      const edge = Sp.sm;
      const gap = Sp.xs;
      final below = viewport.height - anchor.bottom - edge - gap;
      final above = anchor.top - edge - gap;
      final preferred = widget.preferAbove ? above : below;
      final other = widget.preferAbove ? below : above;
      final opensAbove = preferred >= widget.maxHeight || preferred >= other
          ? widget.preferAbove
          : !widget.preferAbove;
      final available = opensAbove ? above : below;
      final width = widget.width.clamp(
        0.0,
        (viewport.width - 2 * edge).clamp(0.0, double.infinity),
      );
      final left = (anchor.right - width).clamp(
        edge,
        (viewport.width - edge - width).clamp(edge, double.infinity),
      );
      if (available <= 0 || width <= 0) return const SizedBox.shrink();
      return Positioned(
        left: left,
        width: width,
        top: opensAbove ? null : anchor.bottom + gap,
        bottom: opensAbove ? viewport.height - anchor.top + gap : null,
        child: TapRegion(
          groupId: _tapGroup,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _close,
            },
            child: FocusScope(
              autofocus: true,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 140),
                curve: Motion.out,
                builder: (context, progress, child) => Opacity(
                  opacity: progress,
                  child: Transform.translate(
                    offset: Offset(
                      0,
                      (opensAbove ? Sp.xs : -Sp.xs) * (1 - progress),
                    ),
                    child: child,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: available.clamp(0.0, widget.maxHeight),
                  ),
                  child: EditorPopoverSurface(child: widget.content(_close)),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
