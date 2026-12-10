import 'package:flutter/widgets.dart';

/// Icons drawn for Markbit and bundled in assets/fonts/MarkbitIcons.ttf.
/// Regenerate the font with `python tool/build_icon_font.py` after adding an
/// SVG to tool/icons/.
abstract final class MarkbitIcons {
  static const _family = 'MarkbitIcons';

  /// The AI assistant mark (Hugeicons "ai-brain-03", MIT).
  static const IconData ai = IconData(0xE000, fontFamily: _family);
}
