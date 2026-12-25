import 'dart:math' as math;

import '../../core/theme/tokens.dart';
import '../../data/models/app_settings.dart';

/// The one column a note is written in. The title, the details row, the
/// toolbar and the text all start at [left], so switching between Live,
/// Source and Preview never moves them sideways.
class NoteColumn {
  const NoteColumn(this.left, this.right);

  /// The column for a pane of [width].
  ///
  /// Without [rail] nothing is drawn at the pane's edge, so narrow panes keep
  /// more room for the text (code notes have no headings to jump to).
  factory NoteColumn.of(
    double width, {
    ViewMode mode = ViewMode.live,
    bool rail = true,
  }) {
    // Side by side the panes are narrow and resizable: the title lines up
    // with the source text on the left.
    if (mode == ViewMode.split) return const NoteColumn(gutter + Sp.md, Sp.xl);
    if (width < _narrow) {
      return mode == ViewMode.preview
          ? const NoteColumn(Sp.xl, Sp.xl)
          : const NoteColumn(gutter, Sp.lg);
    }
    final margin = (width - textWidth) / 2;
    return rail
        ? NoteColumn(math.max(gutter + railWidth, margin), math.max(40, margin))
        : NoteColumn(math.max(gutter + Sp.md, margin), math.max(Sp.xl, margin));
  }

  /// Widest line of text; longer lines are hard to follow.
  static const textWidth = 720.0;

  /// Room left of the text for the block buttons or the line numbers.
  static const gutter = 44.0;

  /// Room the heading marks need at the edge of the pane.
  static const railWidth = 36.0;

  static const _narrow = 600.0;

  final double left;
  final double right;

  /// Whether heading marks fit without covering the gutter.
  bool get fitsRail => left - gutter >= railWidth;
}
