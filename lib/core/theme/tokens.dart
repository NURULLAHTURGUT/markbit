import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// Spacing scale (4pt rhythm).
abstract final class Sp {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xlg = 20;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Corner radii.
abstract final class Rad {
  /// Tiny marks: checkboxes, swatches, xs buttons.
  static const double xs = 4;

  /// Tags, chips and segmented thumbs.
  static const double sm = 6;

  /// Small buttons, tooltips and list rows.
  static const double md = 8;

  /// Buttons, inputs, menu rows and segmented tracks (radius/2lg).
  static const double btn = 8;

  /// Grouped lists, panels and compact menus.
  static const double lg = 12;

  /// Cards and comfortable menus (radius/2xl).
  static const double xl = 16;

  /// Dialogs and sheets (radius/3xl).
  static const double dialog = 16;

  static const double pill = 999;
}

/// Compact desktop chrome measurements.
abstract final class Density {
  static const double row = 30;
  static const double rowLg = 36;
  static const double control = 32;
  static const double controlSm = 28;
  static const double toolbar = 44;
  static const double icon = 16;
  static const double iconSm = 14;
}

/// Rounded shapes. Corners are plain circular arcs; the helper
/// keeps one place to change that.
abstract final class Squircle {
  static RoundedRectangleBorder border(
    double radius, {
    BorderSide side = BorderSide.none,
  }) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
    side: side,
  );

  static ShapeDecoration decoration(
    double radius, {
    Color? color,
    Gradient? gradient,
    BorderSide side = BorderSide.none,
    List<BoxShadow>? shadows,
  }) => ShapeDecoration(
    color: gradient == null ? color : null,
    gradient: gradient,
    shadows: shadows,
    shape: border(radius, side: side),
  );
}

/// Motion tokens.
abstract final class Motion {
  /// Hover, press and colour changes.
  static const Duration fast = Duration(milliseconds: 150);

  /// Toggles, thumbs, menus and most transitions.
  static const Duration normal = Duration(milliseconds: 200);

  /// Dialogs, sheets and page changes.
  static const Duration slow = Duration(milliseconds: 300);

  /// The return of a pressed button to rest.
  static const Duration release = Duration(milliseconds: 420);

  /// CSS `ease`.
  static const Curve curve = Cubic(0.25, 0.1, 0.25, 1);

  /// CSS `ease-out`, used by menus and tooltips.
  static const Curve out = Cubic(0, 0, 0.58, 1);

  /// The iOS sheet curve used by dialogs and drawers.
  static const Curve sheet = Cubic(0.32, 0.72, 0, 1);

  /// Material standard curve, used for the press scale.
  static const Curve press = Cubic(0.4, 0, 0.2, 1);
}

/// Type scale (Inter): caption 2 11/15, caption 1 12/16,
/// body 2 13/18, body 14/20, headline 16/22, title 3 18/26, title 2 20/26,
/// title 1 24/34.
///
/// Weights: Medium (500) for labels, buttons and titles, Regular (400) for
/// body copy, Semibold (600) for captions that must stand out.
abstract final class Fs {
  /// Caption 2: status line, shortcut hints.
  static const double micro = 11;

  /// Caption 1: meta text, section names, badges.
  static const double caption = 12;

  /// Body 2: rows and secondary text.
  static const double small = 13;

  /// Same size as [small]; kept for labels that read as rows.
  static const double label = 13;

  /// Body: note text, buttons, inputs.
  static const double body = 14;

  /// Headline: card titles.
  static const double title = 16;

  /// Title 3: dialog titles.
  static const double dialogTitle = 18;

  /// Title 3: panel headings.
  static const double heading = 18;

  /// Title 2: section and preview headings.
  static const double title2 = 20;

  /// Title 1: page titles.
  static const double headline = 24;

  /// Line heights (as multipliers) that match the type ramp.
  static double lineHeight(double size) => switch (size) {
    11 => 15 / 11,
    12 => 16 / 12,
    13 => 18 / 13,
    14 => 20 / 14,
    16 => 22 / 16,
    18 => 26 / 18,
    20 => 26 / 20,
    24 => 34 / 24,
    _ => 1.4,
  };

  /// Letter spacing for the caption sizes.
  static double tracking(double size) => switch (size) {
    11 => .2,
    12 => .15,
    _ => 0,
  };
}

/// Responsive breakpoints (logical pixels).
abstract final class Breakpoints {
  static const double compact = 720; // below: single pane (phone)
  static const double medium = 1040; // below: list + editor, sidebar in drawer
}
