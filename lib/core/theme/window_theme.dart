import 'dart:io' show Platform;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_palette.dart';
import '../widgets/window_frame.dart';

class WindowTheme extends StatefulWidget {
  const WindowTheme({super.key, required this.child});
  final Widget child;
  @override
  State<WindowTheme> createState() => _WindowThemeState();
}

class _WindowThemeState extends State<WindowTheme> {
  static const channel = MethodChannel('markbit/window_theme');
  (int, int, bool)? _lastTheme;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) WindowFrame.enable();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = context.palette;
    final color = p.editorBg.toARGB32();
    final theme = (color, p.text.toARGB32(), p.isDark);
    if (Platform.isWindows && theme != _lastTheme) {
      _lastTheme = theme;
      _applyNativeTheme(p);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;

  Future<void> _applyNativeTheme(AppPalette palette) async {
    try {
      await channel.invokeMethod<void>('setTheme', {
        'background': palette.editorBg.toARGB32(),
        'foreground': palette.text.toARGB32(),
        'dark': palette.isDark,
      });
    } on PlatformException {
      // The window keeps its previous caption colours.
    } on MissingPluginException {
      // Widget tests and platforms without the Windows runner.
    }
  }
}
