import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../core/theme/tokens.dart';
import 'canvas_model.dart';

/// How a node writes its title inside its outline. The painter, the inline
/// editor, the SVG export and the height of a text box all measure with
/// this, so they break lines at the same words.
extension CanvasNodeText on CanvasNode {
  double get textSize =>
      kind == CanvasKind.sticky ? style.textSize + 2 : style.textSize;

  FontWeight get textWeight => bold ? FontWeight.w600 : FontWeight.w400;

  /// Space between the outline and the text on the left and the right.
  double get textInset => kind == CanvasKind.diamond ? rect.width * .22 : Sp.sm;

  /// How many lines fit; a text box has no limit, it grows instead.
  int? get textLines => kind == CanvasKind.text
      ? null
      : math.max(1, (rect.height / (style.textSize * 1.4)).floor());

  TextPainter _layout(String? fontFamily) => TextPainter(
    text: TextSpan(
      // An empty box still keeps room for one line.
      text: title.isEmpty ? ' ' : title,
      style: TextStyle(
        fontSize: textSize,
        fontWeight: textWeight,
        height: 1.25,
        fontFamily: fontFamily,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: textLines,
    textAlign: style.align,
  )..layout(maxWidth: math.max(0, rect.width - textInset * 2));

  /// The height at which a text box shows all of its text.
  double textBoxHeight(String? fontFamily) {
    final painter = _layout(fontFamily);
    final height = painter.height;
    painter.dispose();
    return (height + Sp.md).ceilToDouble();
  }

  /// The title as it is broken into lines on the canvas.
  List<String> wrappedText(String? fontFamily) {
    if (title.isEmpty) return const [];
    final painter = _layout(fontFamily);
    final lines = <String>[];
    var start = 0;
    while (start < title.length && lines.length < (textLines ?? 1 << 30)) {
      final end = math.min(
        title.length,
        painter.getLineBoundary(TextPosition(offset: start)).end,
      );
      lines.add(title.substring(start, math.max(start, end)).trimRight());
      start = end < title.length && title[end] == '\n'
          ? end + 1
          : math.max(end, start + 1);
    }
    painter.dispose();
    return lines;
  }
}
