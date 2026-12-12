// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Opens a dialog with the app's modal motion: the page dims while the
/// panel fades in and settles from a slight scale and lift (200 ms), and
/// leaves faster (130 ms). Reduced motion keeps only the fade.
///
/// A drop-in replacement for [showDialog].
///
/// [palette] switches to the lighter command palette motion.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  bool useRootNavigator = true,
  bool palette = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push<T>(
    _AppDialogRoute<T>(
      builder: (ctx) => themes.wrap(builder(ctx)),
      barrierDismissible: barrierDismissible,
      barrierColor:
          barrierColor ??
          Colors.black.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark ? .54 : .34,
          ),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      palette: palette,
    ),
  );
}

class _AppDialogRoute<T> extends RawDialogRoute<T> {
  _AppDialogRoute({
    required WidgetBuilder builder,
    super.barrierDismissible,
    super.barrierColor,
    super.barrierLabel,
    bool palette = false,
  }) : super(
         transitionDuration: palette
             ? const Duration(milliseconds: 160)
             : const Duration(milliseconds: 200),
         // The repaint boundary lets the engine reuse the dialog's raster
         // while it only fades and scales, so heavy dialogs (settings,
         // calendar) animate without re-painting every frame.
         pageBuilder: (context, _, _) => SafeArea(
           child: RepaintBoundary(child: Builder(builder: builder)),
         ),
         transitionBuilder: palette ? _paletteTransition : _transition,
       );

  // Closing is quicker than opening, so dismissing never feels sluggish.
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 130);

  /// Fade plus a small lift and scale. No blur: an animated blur filter
  /// re-rasterises the whole dialog on every frame and made opening and
  /// closing stutter on desktop GPUs.
  static Widget _motion(
    BuildContext context,
    Animation<double> animation,
    Widget child, {
    required double scaleFrom,
    required double lift,
  }) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final fade = FadeTransition(opacity: curved, child: child);
    if (reduce) return fade;
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final t = curved.value;
        return Transform.translate(
          offset: Offset(0, (1 - t) * lift),
          child: Transform.scale(
            scale: scaleFrom + (1 - scaleFrom) * t,
            child: child,
          ),
        );
      },
      child: fade,
    );
  }

  static Widget _paletteTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) => _motion(context, animation, child, scaleFrom: .98, lift: 6);

  static Widget _transition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    Widget child,
  ) => _motion(context, animation, child, scaleFrom: .97, lift: 8);
}
