import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

/// Windows only: the app draws its own window controls inside its toolbars
/// instead of a separate system title bar. Everything here is a no-op on
/// other platforms, in tests, and when the native runner does not support it.
abstract final class WindowFrame {
  static const _channel = MethodChannel('markbit/window_frame');

  /// True once the system caption is gone and Flutter draws the controls.
  static final custom = ValueNotifier<bool>(false);
  static final maximized = ValueNotifier<bool>(false);

  /// Width the caption buttons take at the top-right corner.
  static const buttonsWidth = 46.0 * 3;

  /// Header space the caption buttons take from the page now.
  static double get captionWidth => custom.value ? buttonsWidth : 0;

  /// As tall as the pane headers (less their hairline), so the glyphs sit
  /// on the same line as the toolbar buttons next to them.
  static const buttonsHeight = Density.toolbar - 1;

  static bool _started = false;

  static Future<void> enable() async {
    if (_started || kIsWeb || !Platform.isWindows) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'maximizedChanged') {
        maximized.value = call.arguments == true;
      }
    });
    try {
      final on = await _channel.invokeMethod<bool>('setCustomFrame', true);
      maximized.value =
          await _channel.invokeMethod<bool>('isMaximized') ?? false;
      custom.value = on ?? false;
    } on MissingPluginException {
      // Widget tests and runners without custom frame support.
    } on PlatformException {
      // Keep the system title bar.
    }
  }

  static Future<void> _call(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Not available.
    } on PlatformException {
      // Not available.
    }
  }

  static void startDrag() => _call('startDrag');
  static void startResize(String edge) => _call('startResize', edge);
  static void minimize() => _call('minimize');
  static void toggleMaximize() => _call('toggleMaximize');
  static void close() => _call('close');
}

/// Lets the empty parts of a toolbar move the window (drag) and maximize
/// it (double-click), like a title bar. Buttons, fields and tabs inside
/// [child] keep their own clicks: the drag layer sits behind them, and only
/// plain content (a background colour, a divider line, a title) lets the
/// press through to it.
class WindowDragArea extends StatelessWidget {
  const WindowDragArea({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: WindowFrame.custom,
    builder: (context, custom, child) => !custom
        ? child!
        : Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => WindowFrame.startDrag(),
                  onDoubleTap: WindowFrame.toggleMaximize,
                ),
              ),
              _PassiveThrough(child: child!),
            ],
          ),
    child: child,
  );
}

/// Passes presses on non-interactive content to whatever lies behind.
/// Without it a toolbar's own background or border (which take every
/// press in their box) would hide the drag layer completely.
class _PassiveThrough extends SingleChildRenderObjectWidget {
  const _PassiveThrough({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPassiveThrough();
}

class _RenderPassiveThrough extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final before = result.path.length;
    if (!super.hitTest(result, position: position)) return false;
    // Gesture detectors, listeners and hover regions (buttons, tabs, text
    // fields, tooltips) keep the press; anything else is decoration.
    for (final entry in result.path.skip(before)) {
      final target = entry.target;
      if (target is RenderPointerListener || target is RenderMouseRegion) {
        return true;
      }
    }
    return false;
  }
}

/// Keeps a toolbar's own buttons clear of the window controls when the
/// toolbar runs to the window's right edge.
class CaptionSpace extends StatelessWidget {
  const CaptionSpace({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: WindowFrame.custom,
    builder: (context, custom, _) =>
        SizedBox(width: custom ? WindowFrame.buttonsWidth : 0),
  );
}

/// Minimize, maximize and close buttons plus the top resize edge, laid over
/// the whole app (above dialogs too) while the custom frame is on.
class WindowCaptionOverlay extends StatelessWidget {
  const WindowCaptionOverlay({super.key, this.scale = 1, required this.child});

  /// The interface zoom: the buttons keep filling the space and the height
  /// the toolbars below them have.
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: WindowFrame.custom,
    builder: (context, custom, child) => !custom
        ? child!
        : Stack(
            children: [
              child!,
              Positioned(
                top: 0,
                right: 0,
                width: WindowFrame.buttonsWidth * scale,
                height: WindowFrame.buttonsHeight * scale,
                child: const FittedBox(
                  fit: BoxFit.fill,
                  child: _CaptionButtons(),
                ),
              ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 4,
                child: _TopResizeEdge(),
              ),
            ],
          ),
    child: child,
  );
}

class _TopResizeEdge extends StatelessWidget {
  const _TopResizeEdge();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: WindowFrame.maximized,
    builder: (context, maximized, _) {
      if (maximized) return const SizedBox.shrink();
      Widget edge(String name, MouseCursor cursor) => MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => WindowFrame.startResize(name),
        ),
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 8,
            child: edge('topLeft', SystemMouseCursors.resizeUpLeft),
          ),
          Expanded(child: edge('top', SystemMouseCursors.resizeUp)),
          SizedBox(
            width: 8,
            child: edge('topRight', SystemMouseCursors.resizeUpRight),
          ),
        ],
      );
    },
  );
}

class _CaptionButtons extends StatelessWidget {
  const _CaptionButtons();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: WindowFrame.maximized,
    builder: (context, maximized, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CaptionButton(
          glyph: '',
          label: 'Minimize',
          onTap: WindowFrame.minimize,
        ),
        _CaptionButton(
          glyph: maximized ? '' : '',
          label: maximized ? 'Restore' : 'Maximize',
          onTap: WindowFrame.toggleMaximize,
        ),
        _CaptionButton(
          glyph: '',
          label: 'Close',
          close: true,
          onTap: WindowFrame.close,
        ),
      ],
    ),
  );
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.close = false,
  });
  final String glyph;
  final String label;
  final VoidCallback onTap;
  final bool close;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final Color bg;
    if (widget.close && (_hover || _down)) {
      bg = _down ? const Color(0xFFC83C31) : const Color(0xFFC42B1C);
    } else if (_down) {
      bg = p.fill;
    } else if (_hover) {
      bg = p.fill2;
    } else {
      bg = Colors.transparent;
    }
    final fg = widget.close && (_hover || _down) ? Colors.white : p.text;
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: Container(
            width: 46,
            height: WindowFrame.buttonsHeight,
            color: bg,
            alignment: Alignment.center,
            // Segoe Fluent Icons (Windows 11) or MDL2 Assets (Windows 10):
            // the same glyphs as the system caption buttons.
            child: Text(
              widget.glyph,
              style: TextStyle(
                fontFamily: 'Segoe Fluent Icons',
                fontFamilyFallback: const ['Segoe MDL2 Assets'],
                fontSize: 10,
                color: fg,
                height: 1,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
