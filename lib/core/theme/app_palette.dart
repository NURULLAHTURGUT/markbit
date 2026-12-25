import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Semantic colour tokens for the whole app. Every widget reads colours from
/// here (via `context.palette`) instead of using raw hex values.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.id,
    required this.name,
    required this.brightness,
    required this.sidebarBg,
    required this.listBg,
    required this.editorBg,
    required this.surface,
    required this.codeBg,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.onAccent,
    required this.sectionLabel,
    required this.selection,
    required this.hover,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.synKeyword,
    required this.synString,
    required this.synNumber,
    required this.synComment,
    required this.synType,
    required this.synFunction,
    required this.synHeading,
    required this.synLink,
    required this.synMarker,
  });

  final String id;
  final String name;
  final Brightness brightness;

  // Surfaces
  final Color sidebarBg;
  final Color listBg;
  final Color editorBg;
  final Color surface; // popups, dialogs, floating toolbars
  final Color codeBg;
  final Color border;

  // Content
  final Color text;
  final Color textMuted;
  final Color textFaint;

  // Brand / interaction
  final Color accent;
  final Color onAccent;
  final Color sectionLabel;
  final Color selection;
  final Color hover;

  // Semantic
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;

  // Syntax
  final Color synKeyword;
  final Color synString;
  final Color synNumber;
  final Color synComment;
  final Color synType;
  final Color synFunction;
  final Color synHeading;
  final Color synLink;
  final Color synMarker;

  bool get isDark => brightness == Brightness.dark;

  /// Saturday and Sunday in the calendar: just enough to tell weeks apart.
  Color get weekend => text.withValues(alpha: isDark ? .035 : .025);

  /// Colours offered when creating tags.
  static const List<Color> tagColors = [
    Color(0xFF4C8DF6),
    Color(0xFF4CAF7A),
    Color(0xFFE5534B),
    Color(0xFF8E7CE6),
    Color(0xFFE3963E),
    Color(0xFF2BB3A3),
    Color(0xFFD96AA7),
    Color(0xFFC9A227),
  ];

  /// Stable fallback colour for notebook icons.
  static Color notebookColor(String id) {
    final index = id.codeUnits.fold<int>(
      0,
      (hash, unit) => (hash * 31 + unit) % tagColors.length,
    );
    return tagColors[index];
  }

  bool get _baseTheme => id == 'light' || id == 'dark';

  // ---------------------------------------------------------------------
  // Semantic tokens. Light and Dark use the base values;
  // the other themes derive the same roles from their own colours.
  // ---------------------------------------------------------------------

  /// Plain fill for controls, chips and inputs (background/tertiary).
  Color get fill => _baseTheme
      ? (isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF4F4F3))
      : (isDark ? const Color(0x1FFFFFFF) : const Color(0x14000000));

  /// Lighter fill for hover and quiet backgrounds.
  Color get fill2 => isDark ? const Color(0x0FFFFFFF) : const Color(0x0A000000);

  /// Raised control surface: secondary buttons, cards, menus
  /// (background/primary/default).
  Color get bgPrimary => _baseTheme
      ? (isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF))
      : surface.withValues(alpha: 1);

  /// background/primary/hover.
  Color get bgPrimaryHover => _baseTheme
      ? (isDark ? const Color(0xFF333333) : const Color(0xFFF7F7F7))
      : Color.alphaBlend(fill2, bgPrimary);

  /// background/primary/active.
  Color get bgPrimaryActive => _baseTheme
      ? (isDark ? const Color(0xFF262626) : const Color(0xFFEBEBEB))
      : Color.alphaBlend(fill, bgPrimary);

  /// background/secondary: the page ground behind cards.
  Color get bgSecondary => _baseTheme
      ? (isDark ? const Color(0xFF171717) : const Color(0xFFF7F7F7))
      : sidebarBg.withValues(alpha: 1);

  /// background/secondary/hover.
  Color get bgSecondaryHover => _baseTheme
      ? (isDark ? const Color(0xFF262626) : const Color(0xFFEBEBEB))
      : Color.alphaBlend(fill, bgSecondary);

  /// background/tertiary: inputs, switch tracks, segmented tracks.
  Color get bgTertiary => fill;

  /// background/tertiary/hover.
  Color get bgTertiaryHover => _baseTheme
      ? (isDark ? const Color(0xFF404040) : const Color(0xFFD4D4D4))
      : Color.alphaBlend(fill, fill);

  /// background/full: modals and the deepest ground.
  Color get bgFull => _baseTheme
      ? (isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF))
      : editorBg.withValues(alpha: 1);

  /// Hover row in menus and lists (dropdown-item-hover).
  Color get menuHover => _baseTheme
      ? (isDark ? const Color(0x99404040) : const Color(0xFFF7F7F7))
      : fill2;

  /// border/button/default and its hover / active steps.
  Color get borderBtn => _baseTheme
      ? (isDark ? const Color(0xFF404040) : const Color(0xFFEBEBEB))
      : border;
  Color get borderBtnHover => _baseTheme
      ? (isDark ? const Color(0xFF737373) : const Color(0xFFD4D4D4))
      : textFaint.withValues(alpha: .5);
  Color get borderBtnActive => _baseTheme
      ? (isDark ? const Color(0xFF525252) : const Color(0xFFA1A1A1))
      : textFaint;

  /// separator-border.
  Color get separator => id == 'dark' ? const Color(0xFF2A2A2A) : border;

  /// Neutral selection surface for navigation and controls.
  Color get elevated => _baseTheme
      ? (isDark ? const Color(0xFF232323) : const Color(0xFFEBEBEA))
      : Color.alphaBlend(hover, surface);

  /// Text and icons of a control that can not be used right now. Fainter
  /// than [textFaint], which stays readable.
  Color get textDisabled =>
      Color.lerp(textFaint, editorBg.withValues(alpha: 1), .4)!;

  /// Icons: foreground/icon/primary … quaternary.
  Color get iconPrimary => text;
  Color get iconSecondary => textMuted;
  Color get iconTertiary => textFaint;
  Color get iconQuaternary => _baseTheme
      ? (isDark ? const Color(0xFF404040) : const Color(0xFFD4D4D4))
      : textFaint.withValues(alpha: .6);

  /// Keyboard shortcut pill.
  Color get kbdBg => _baseTheme
      ? (isDark ? const Color(0xFF404040) : const Color(0xFFEBEBEB))
      : fill;
  Color get kbdFg => _baseTheme
      ? (isDark ? const Color(0xFFA1A1A1) : const Color(0xFF737373))
      : textMuted;

  /// Segmented control track and its sliding thumb.
  Color get segmentedBg => _baseTheme
      ? (isDark ? const Color(0xFF121212) : const Color(0xFFF7F7F7))
      : fill;
  Color get segmentedThumb => _baseTheme
      ? (isDark ? const Color(0xFF262626) : const Color(0xFFFFFFFF))
      : bgPrimary;

  /// A step of the accent ramp (50 … 950), 500 being [accent]. Blue uses the
  /// base ramp; other accents are mixed toward white or black.
  Color accentShade(int step) {
    if (accent.toARGB32() == 0xFF2B7FFF) {
      final c = _blueRamp[step];
      if (c != null) return c;
    }
    return switch (step) {
      50 => Color.lerp(accent, Colors.white, .93)!,
      100 => Color.lerp(accent, Colors.white, .85)!,
      200 => Color.lerp(accent, Colors.white, .72)!,
      300 => Color.lerp(accent, Colors.white, .5)!,
      400 => Color.lerp(accent, Colors.white, .2)!,
      600 => Color.lerp(accent, Colors.black, .16)!,
      700 => Color.lerp(accent, Colors.black, .3)!,
      800 => Color.lerp(accent, Colors.black, .45)!,
      900 => Color.lerp(accent, Colors.black, .58)!,
      950 => Color.lerp(accent, Colors.black, .72)!,
      _ => accent,
    };
  }

  static const _blueRamp = {
    50: Color(0xFFEFF6FF),
    100: Color(0xFFDBEAFE),
    200: Color(0xFFBEDBFF),
    300: Color(0xFF8EC5FF),
    400: Color(0xFF3392FF),
    500: Color(0xFF2B7FFF),
    600: Color(0xFF155DFC),
    700: Color(0xFF1447E6),
    800: Color(0xFF193CB8),
    900: Color(0xFF1C398E),
    950: Color(0xFF162456),
  };

  /// Accent for text and icons on the page background.
  Color get accentText => accentShade(isDark ? 400 : 600);

  /// Soft accent wash for selected rows and badges.
  Color get tint =>
      isDark ? accentShade(950).withValues(alpha: .6) : accentShade(50);

  /// Ghost button (soft accent) surface, its hover / press steps and text.
  Color get ghostBg => accentShade(isDark ? 900 : 100);
  Color get ghostHover => accentShade(isDark ? 800 : 200);
  Color get ghostActive => accentShade(isDark ? 700 : 300);
  Color get ghostFg => accentShade(isDark ? 300 : 700);

  /// Status colours for text. The plain ones suit icons and fills but are
  /// too weak for small letters, above all on a wash of themselves.
  Color get dangerText => _asText(danger);
  Color get successText => _asText(success);
  Color get warningText => _asText(warning);

  static final _textColors = <(String, Color), Color>{};

  /// [color] moved toward black or white until it reads well (4.5:1) on every
  /// background of this theme.
  Color _asText(Color color) => _textColors[(id, color)] ??= () {
    final page = editorBg.withValues(alpha: 1);
    final wash = color.withValues(alpha: .12);
    final grounds = [
      for (final ground in [page, sidebarBg, surface])
        Color.alphaBlend(
          wash,
          Color.alphaBlend(ground, page),
        ).computeLuminance(),
    ];
    final end = isDark ? Colors.white : Colors.black;
    for (var step = 0; step < 20; step++) {
      final shade = Color.lerp(color, end, step / 20)!;
      final light = shade.computeLuminance();
      if (grounds.every(
        (ground) =>
            (math.max(light, ground) + .05) / (math.min(light, ground) + .05) >=
            4.5,
      )) {
        return shade;
      }
    }
    return end;
  }();

  /// Focus ring.
  Color get focusRing => accent;

  /// Primary call-to-action gradient (top → bottom) for a state.
  List<Color> primaryGradient({
    bool hovered = false,
    bool pressed = false,
    bool disabled = false,
  }) {
    if (disabled) {
      return isDark
          ? const [Color(0xFF404040), Color(0xFF262626)]
          : const [Color(0xFFEBEBEB), Color(0xFFD4D4D4)];
    }
    if (pressed) return [accentShade(600), accentShade(700)];
    if (hovered) return [accentShade(400), accentShade(500)];
    return [accentShade(500), accentShade(600)];
  }

  /// Destructive call-to-action gradient (top → bottom) for a state.
  List<Color> dangerGradient({
    bool hovered = false,
    bool pressed = false,
    bool disabled = false,
  }) {
    if (disabled) {
      return isDark
          ? const [Color(0xFF82181A), Color(0xFF460809)]
          : const [Color(0xFFFFE2E2), Color(0xFFFFC9C9)];
    }
    if (pressed) return const [Color(0xFFE7000B), Color(0xFFC10007)];
    if (hovered) return const [Color(0xFFFF6467), Color(0xFFFB2C36)];
    return const [Color(0xFFFB2C36), Color(0xFFE7000B)];
  }

  /// Status discs (notifications, alerts): background and foreground.
  Color get infoBg =>
      isDark ? const Color(0x80193CB8) : const Color(0xFFDBEAFE);
  Color get infoFg =>
      isDark ? const Color(0xFF8EC5FF) : const Color(0xFF155DFC);
  Color get successBg =>
      isDark ? const Color(0x803D6300) : const Color(0xFFECFCCA);
  Color get successFg =>
      isDark ? const Color(0xFFBBF451) : const Color(0xFF5EA500);
  Color get errorBg =>
      isDark ? const Color(0x808B0836) : const Color(0xFFFFE4E6);
  Color get errorFg =>
      isDark ? const Color(0xFFFFA1AD) : const Color(0xFFEC003F);

  // ----------------------------------------------------------- shadows

  List<BoxShadow> _sh(List<(double, double, double, double, double)> l) => [
    for (final (y, blur, spread, light, dark) in l)
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? dark : light),
        offset: Offset(0, y),
        blurRadius: blur,
        spreadRadius: spread,
      ),
  ];

  /// shadow/2xs: a 1px contact line.
  List<BoxShadow> get shadow2xs => _sh([(1, 0, 0, .05, .16)]);

  /// shadow/xs: buttons and inputs.
  List<BoxShadow> get shadowXs => _sh([(1, 2, 0, .05, .18)]);

  /// shadow/sm.
  List<BoxShadow> get shadowSm =>
      _sh([(1, 2, 0, .06, .12), (1, 3, 0, .10, .16)]);

  /// shadow/md.
  List<BoxShadow> get shadowMd =>
      _sh([(2, 4, -1, .06, .12), (4, 6, -1, .10, .18)]);

  /// shadow/lg.
  List<BoxShadow> get shadowLg =>
      _sh([(4, 6, -2, .05, .10), (10, 15, -3, .10, .18)]);

  /// shadow/xl.
  List<BoxShadow> get shadowXl =>
      _sh([(10, 10, -5, .04, .08), (20, 25, -5, .10, .20)]);

  /// shadow/card: white cards on the secondary ground.
  List<BoxShadow> get shadowCard => _sh([(1, 1, 0, .05, .14)]);

  /// shadow/dropdown: menus, popovers and tooltips.
  List<BoxShadow> get shadowDropdown =>
      _sh([(1, 1, 0, .04, .14), (4, 4, 0, .02, .10)]);

  /// shadow/sidebar: floating panels.
  List<BoxShadow> get shadowSidebar => _sh([
    (1, 0, 0, .0196, .10),
    (1, 12, 0, .0588, .16),
    (0, 1, 0, .3216, .42),
  ]);

  /// shadow/waitlist: the most lifted surfaces (palettes, sheets).
  List<BoxShadow> get shadowFloat => _sh([
    (0, 6, 0, .06, .12),
    (0, 64, 0, .16, .22),
    (0, 1, 0, .32, .42),
    (1, 12, 0, .06, .14),
    (1, 0, 0, .02, .08),
  ]);

  /// Note cards and grouped rows that sit on the list background.
  Color get card => _baseTheme ? bgPrimary : Color.alphaBlend(fill2, listBg);

  /// Soft drop shadow for cards.
  List<BoxShadow> get cardShadow => shadowCard;

  /// Shadow for menus, popovers and dialogs.
  List<BoxShadow> get popShadow => shadowDropdown;

  /// The same palette with a different accent colour.
  AppPalette withAccent(Color color) => copyWith(
    accent: color,
    info: color,
    selection: color.withValues(alpha: .10),
  );

  @override
  AppPalette copyWith({Color? accent, Color? info, Color? selection}) =>
      AppPalette(
        id: id,
        name: name,
        brightness: brightness,
        sidebarBg: sidebarBg,
        listBg: listBg,
        editorBg: editorBg,
        surface: surface,
        codeBg: codeBg,
        border: border,
        text: text,
        textMuted: textMuted,
        textFaint: textFaint,
        accent: accent ?? this.accent,
        onAccent: onAccent,
        sectionLabel: sectionLabel,
        selection: selection ?? this.selection,
        hover: hover,
        success: success,
        warning: warning,
        danger: danger,
        info: info ?? this.info,
        synKeyword: synKeyword,
        synString: synString,
        synNumber: synNumber,
        synComment: synComment,
        synType: synType,
        synFunction: synFunction,
        synHeading: synHeading,
        synLink: synLink,
        synMarker: synMarker,
      );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    // Identity (id, name) switches at the midpoint; colours blend so
    // theme changes animate instead of jumping.
    final o = other;
    final base = t < 0.5 ? this : o;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      id: base.id,
      name: base.name,
      brightness: base.brightness,
      sidebarBg: c(sidebarBg, o.sidebarBg),
      listBg: c(listBg, o.listBg),
      editorBg: c(editorBg, o.editorBg),
      surface: c(surface, o.surface),
      codeBg: c(codeBg, o.codeBg),
      border: c(border, o.border),
      text: c(text, o.text),
      textMuted: c(textMuted, o.textMuted),
      textFaint: c(textFaint, o.textFaint),
      accent: c(accent, o.accent),
      onAccent: c(onAccent, o.onAccent),
      sectionLabel: c(sectionLabel, o.sectionLabel),
      selection: c(selection, o.selection),
      hover: c(hover, o.hover),
      success: c(success, o.success),
      warning: c(warning, o.warning),
      danger: c(danger, o.danger),
      info: c(info, o.info),
      synKeyword: c(synKeyword, o.synKeyword),
      synString: c(synString, o.synString),
      synNumber: c(synNumber, o.synNumber),
      synComment: c(synComment, o.synComment),
      synType: c(synType, o.synType),
      synFunction: c(synFunction, o.synFunction),
      synHeading: c(synHeading, o.synHeading),
      synLink: c(synLink, o.synLink),
      synMarker: c(synMarker, o.synMarker),
    );
  }
}

/// Built-in palettes.
abstract final class Palettes {
  // Light: neutral ramp, white surfaces on a #F7F7F7 ground.
  static const light = AppPalette(
    id: 'light',
    name: 'Light',
    brightness: Brightness.light,
    sidebarBg: Color(0xFFF5F5F4),
    listBg: Color(0xFFFFFFFF),
    editorBg: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    codeBg: Color(0xFFF7F7F7),
    border: Color(0xFFEBEBEB),
    text: Color(0xFF0A0A0A),
    textMuted: Color(0xFF5F5F5F),
    textFaint: Color(0xFF707070),
    accent: Color(0xFF2B7FFF),
    onAccent: Color(0xFFFFFFFF),
    sectionLabel: Color(0xFF6B6B6B),
    selection: Color(0x1A2B7FFF),
    hover: Color(0x0A000000),
    success: Color(0xFF5EA500),
    warning: Color(0xFFE17100),
    danger: Color(0xFFFB2C36),
    info: Color(0xFF2B7FFF),
    synKeyword: Color(0xFFB0246F),
    synString: Color(0xFF1A7F37),
    synNumber: Color(0xFF0A69C7),
    synComment: Color(0xFF6E7781),
    synType: Color(0xFF8250DF),
    synFunction: Color(0xFF0550AE),
    synHeading: Color(0xFF0A0A0A),
    synLink: Color(0xFF0A69C7),
    synMarker: Color(0xFF6E7781),
  );

  static const dark = AppPalette(
    id: 'dark',
    name: 'Dark',
    brightness: Brightness.dark,
    sidebarBg: Color(0xFF0F0F0F),
    listBg: Color(0xFF161616),
    editorBg: Color(0xFF161616),
    surface: Color(0xFF1E1E1E),
    codeBg: Color(0xFF1E1E1E),
    border: Color(0xFF262626),
    text: Color(0xFFFAFAFA),
    textMuted: Color(0xFFA3A3A3),
    textFaint: Color(0xFF8A8A8A),
    accent: Color(0xFF2B7FFF),
    onAccent: Color(0xFFFFFFFF),
    sectionLabel: Color(0xFFA3A3A3),
    selection: Color(0x1A2B7FFF),
    hover: Color(0x0FFFFFFF),
    success: Color(0xFF7CCF00),
    warning: Color(0xFFFE9A00),
    danger: Color(0xFFFF6467),
    info: Color(0xFF3392FF),
    synKeyword: Color(0xFFFF7AB2),
    synString: Color(0xFF8FD18A),
    synNumber: Color(0xFFD9C97C),
    synComment: Color(0xFF7F8796),
    synType: Color(0xFFB79CFF),
    synFunction: Color(0xFF6EC1FF),
    synHeading: Color(0xFFFAFAFA),
    synLink: Color(0xFF6EC1FF),
    synMarker: Color(0xFF8B93A1),
  );

  static const solarizedDark = AppPalette(
    id: 'solarized-dark',
    name: 'Solarized Dark',
    brightness: Brightness.dark,
    sidebarBg: Color(0xFF00212B),
    listBg: Color(0xFF00262F),
    editorBg: Color(0xFF002B36),
    surface: Color(0xFF073642),
    codeBg: Color(0xFF00222C),
    border: Color(0xFF0B3C49),
    text: Color(0xFFA4B2B3),
    textMuted: Color(0xFF96A9AD),
    textFaint: Color(0xFF899CA0),
    accent: Color(0xFF3AA0E8),
    onAccent: Color(0xFF00212B),
    sectionLabel: Color(0xFF7C82D6),
    selection: Color(0xFF0C4658),
    hover: Color(0x14FFFFFF),
    success: Color(0xFF3FBF9F),
    warning: Color(0xFFE0A21A),
    danger: Color(0xFFE6504F),
    info: Color(0xFF3AA0E8),
    synKeyword: Color(0xFF9DB02A),
    synString: Color(0xFF3FBFB5),
    synNumber: Color(0xFFDD6E3E),
    synComment: Color(0xFF5F7B82),
    synType: Color(0xFFE0A21A),
    synFunction: Color(0xFF3AA0E8),
    synHeading: Color(0xFF3AA0E8),
    synLink: Color(0xFF7C82D6),
    synMarker: Color(0xFF4E6A70),
  );

  static const solarizedLight = AppPalette(
    id: 'solarized-light',
    name: 'Solarized Light',
    brightness: Brightness.light,
    sidebarBg: Color(0xFFEEE8D5),
    listBg: Color(0xFFF6EFDB),
    editorBg: Color(0xFFFDF6E3),
    surface: Color(0xFFFFFBEF),
    codeBg: Color(0xFFF3ECD8),
    border: Color(0xFFDDD5BC),
    text: Color(0xFF4A5E66),
    textMuted: Color(0xFF526167),
    textFaint: Color(0xFF5F6969),
    accent: Color(0xFF1F7FC4),
    onAccent: Color(0xFFFFFFFF),
    sectionLabel: Color(0xFF5B5FA8),
    selection: Color(0xFFE3DAB9),
    hover: Color(0x14000000),
    success: Color(0xFF2E9E85),
    warning: Color(0xFFB58900),
    danger: Color(0xFFDC322F),
    info: Color(0xFF1F7FC4),
    synKeyword: Color(0xFF859900),
    synString: Color(0xFF2AA198),
    synNumber: Color(0xFFCB4B16),
    synComment: Color(0xFF8E9C9C),
    synType: Color(0xFFB58900),
    synFunction: Color(0xFF1F7FC4),
    synHeading: Color(0xFFCB4B16),
    synLink: Color(0xFF6C71C4),
    synMarker: Color(0xFFA8B2AE),
  );

  static const nord = AppPalette(
    id: 'nord',
    name: 'Nord',
    brightness: Brightness.dark,
    sidebarBg: Color(0xFF242933),
    listBg: Color(0xFF2A303B),
    editorBg: Color(0xFF2E3440),
    surface: Color(0xFF3B4252),
    codeBg: Color(0xFF2A303B),
    border: Color(0xFF3B4252),
    text: Color(0xFFD8DEE9),
    textMuted: Color(0xFFB6BFCF),
    textFaint: Color(0xFFA6AFC0),
    accent: Color(0xFF88C0D0),
    onAccent: Color(0xFF242933),
    sectionLabel: Color(0xFF81A1C1),
    selection: Color(0xFF3F4A5E),
    hover: Color(0x14FFFFFF),
    success: Color(0xFFA3BE8C),
    warning: Color(0xFFEBCB8B),
    danger: Color(0xFFBF616A),
    info: Color(0xFF81A1C1),
    synKeyword: Color(0xFF81A1C1),
    synString: Color(0xFFA3BE8C),
    synNumber: Color(0xFFB48EAD),
    synComment: Color(0xFF69758C),
    synType: Color(0xFF8FBCBB),
    synFunction: Color(0xFF88C0D0),
    synHeading: Color(0xFF88C0D0),
    synLink: Color(0xFF81A1C1),
    synMarker: Color(0xFF5B677D),
  );

  static const dracula = AppPalette(
    id: 'dracula',
    name: 'Dracula',
    brightness: Brightness.dark,
    sidebarBg: Color(0xFF1E1F29),
    listBg: Color(0xFF232430),
    editorBg: Color(0xFF282A36),
    surface: Color(0xFF343746),
    codeBg: Color(0xFF21222C),
    border: Color(0xFF373A4D),
    text: Color(0xFFF1F1EC),
    textMuted: Color(0xFFA9AECE),
    textFaint: Color(0xFF9AA0BE),
    accent: Color(0xFFBD93F9),
    onAccent: Color(0xFF1E1F29),
    sectionLabel: Color(0xFF9AA0C8),
    selection: Color(0xFF41445A),
    hover: Color(0x14FFFFFF),
    success: Color(0xFF50FA7B),
    warning: Color(0xFFFFB86C),
    danger: Color(0xFFFF6E6E),
    info: Color(0xFF8BE9FD),
    synKeyword: Color(0xFFFF79C6),
    synString: Color(0xFFF1FA8C),
    synNumber: Color(0xFFBD93F9),
    synComment: Color(0xFF7082B8),
    synType: Color(0xFF8BE9FD),
    synFunction: Color(0xFF50FA7B),
    synHeading: Color(0xFFBD93F9),
    synLink: Color(0xFF8BE9FD),
    synMarker: Color(0xFF5B6085),
  );

  static const List<AppPalette> all = [
    light,
    dark,
    solarizedLight,
    solarizedDark,
    nord,
    dracula,
  ];

  /// Everyday themes; the rest sit under "More themes".
  static const List<AppPalette> main = [light, dark];

  static const List<AppPalette> more = [
    solarizedLight,
    solarizedDark,
    nord,
    dracula,
  ];

  static AppPalette byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => dark);

  /// The theme id that follows the operating system's light or dark mode.
  static const system = 'system';

  /// Resolves a stored theme id; `system` follows the OS brightness.
  static AppPalette resolve(String themeId, Brightness platform) {
    if (themeId == system) {
      return platform == Brightness.dark ? dark : light;
    }
    return byId(themeId);
  }

  /// `system`, `light` or `dark` for the three-way appearance control, or
  /// null for Solarized, Nord and Dracula.
  static String? modeOf(String themeId) => switch (themeId) {
    'system' || 'light' || 'dark' => themeId,
    _ => null,
  };
}

/// Accent colours offered for the Light and Dark themes. Each has a
/// light and a dark tone so it stays readable on both backgrounds.
enum AccentColor {
  blue('Blue', Color(0xFF2B7FFF), Color(0xFF2B7FFF)),
  indigo('Indigo', Color(0xFF615FFF), Color(0xFF615FFF)),
  purple('Purple', Color(0xFF8E51FF), Color(0xFF8E51FF)),
  pink('Pink', Color(0xFFF6339A), Color(0xFFF6339A)),
  red('Red', Color(0xFFFB2C36), Color(0xFFFB2C36)),
  orange('Orange', Color(0xFFFF6900), Color(0xFFFF6900)),
  green('Green', Color(0xFF00C950), Color(0xFF00C950)),
  graphite('Graphite', Color(0xFF737373), Color(0xFF737373));

  const AccentColor(this.label, this.light, this.dark);
  final String label;
  final Color light;
  final Color dark;

  Color forBrightness(Brightness b) => b == Brightness.dark ? dark : light;

  static AccentColor byName(String? name) =>
      values.firstWhere((a) => a.name == name, orElse: () => blue);

  /// Applies this accent to [p]. Solarized, Nord and Dracula keep their own
  /// accent, which belongs to their colour scheme.
  AppPalette apply(AppPalette p) {
    if (this == blue) return p;
    if (!(p.id == 'light' || p.id == 'dark')) return p;
    return p.withAccent(forBrightness(p.brightness));
  }
}

extension PaletteContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>()!;
}
