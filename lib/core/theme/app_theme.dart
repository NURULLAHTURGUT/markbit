// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app_palette.dart';
import 'tokens.dart';
import '../widgets/kit/button.dart' show AppButtonVariant;
import '../widgets/kit/slider_shapes.dart';

/// Builds a [ThemeData] from an [AppPalette].
abstract final class AppTheme {
  /// UI font. Theme text styles that are applied through DefaultTextStyle
  /// (chips, list tiles, dialogs, tooltips) replace the inherited style, so
  /// each one names the family explicitly instead of falling back to the
  /// platform font.
  static const String uiFont = 'Inter';

  static const List<String> monoFallback = [
    'Cascadia Code',
    'JetBrains Mono',
    'Fira Code',
    'Consolas',
    'SF Mono',
    'Menlo',
    'Roboto Mono',
    'DejaVu Sans Mono',
    'Ubuntu Mono',
    'monospace',
  ];

  /// Monospace text style used by the editor, code blocks and output.
  static TextStyle mono({
    double size = 13,
    Color? color,
    double height = 1.6,
  }) => TextStyle(
    fontFamily: monoFallback.first,
    fontFamilyFallback: monoFallback.sublist(1),
    fontSize: size,
    height: height,
    color: color,
  );

  /// A text style from the type ramp.
  static TextStyle ts(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: uiFont,
    fontSize: size,
    height: Fs.lineHeight(size),
    letterSpacing: Fs.tracking(size),
    fontWeight: weight,
    color: color,
  );

  static ThemeData build(AppPalette p) {
    final base = ThemeData(
      brightness: p.brightness,
      useMaterial3: true,
      fontFamily: uiFont,
    );
    final scheme = ColorScheme(
      brightness: p.brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      secondary: p.accent,
      onSecondary: p.onAccent,
      error: p.danger,
      onError: Colors.white,
      surface: p.editorBg,
      onSurface: p.text,
      surfaceContainerHighest: p.surface,
      outline: p.border,
      outlineVariant: p.border,
      surfaceTint: Colors.transparent,
    );

    final colored = base.textTheme.apply(
      bodyColor: p.text,
      displayColor: p.text,
    );
    TextStyle? t(TextStyle? s, double size, FontWeight w) => s?.copyWith(
      fontSize: size,
      height: Fs.lineHeight(size),
      letterSpacing: Fs.tracking(size),
      fontWeight: w,
    );
    final textTheme = colored.copyWith(
      bodyLarge: t(colored.bodyLarge, Fs.body, FontWeight.w400),
      bodyMedium: t(colored.bodyMedium, Fs.body, FontWeight.w400),
      bodySmall: t(colored.bodySmall, Fs.caption, FontWeight.w400),
      labelLarge: t(colored.labelLarge, Fs.body, FontWeight.w500),
      labelMedium: t(colored.labelMedium, Fs.caption, FontWeight.w500),
      labelSmall: t(colored.labelSmall, Fs.micro, FontWeight.w500),
      titleSmall: t(colored.titleSmall, Fs.body, FontWeight.w500),
      titleMedium: t(colored.titleMedium, Fs.title, FontWeight.w500),
      titleLarge: t(colored.titleLarge, Fs.dialogTitle, FontWeight.w500),
      headlineSmall: t(colored.headlineSmall, Fs.title2, FontWeight.w600),
      headlineMedium: t(colored.headlineMedium, Fs.headline, FontWeight.w600),
    );

    final popupColor = p.bgPrimary;
    final barrier = Colors.black.withValues(alpha: .7);
    OutlinedBorder sq(double r, [BorderSide side = BorderSide.none]) =>
        Squircle.border(r, side: side);
    final hairline = BorderSide(color: p.borderBtn);
    const buttonSize = Size(Density.control, Density.control);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 12);
    final buttonText = ts(Fs.small, weight: FontWeight.w500);
    final inputBorder = WidgetStateInputBorder.resolveWith((states) {
      final focused = states.contains(WidgetState.focused);
      final color = states.contains(WidgetState.error)
          ? p.danger
          : focused
          ? p.accent
          : states.contains(WidgetState.hovered)
          ? Color.alphaBlend(p.text.withValues(alpha: .08), p.border)
          : p.border;
      return _FieldBorder(
        borderSide: BorderSide(color: color),
        glow: focused ? color.withValues(alpha: .18) : Colors.transparent,
      );
    });

    ButtonStyle builder(AppButtonVariant v) => ButtonStyle(
      backgroundBuilder: (context, states, child) => _AppButtonBackground(
        palette: p,
        variant: v,
        states: states,
        child: child,
      ),
    );

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: p.editorBg,
      // Dropdown routes use canvasColor when no dropdownColor is specified.
      canvasColor: popupColor,
      dividerColor: p.separator,
      dividerTheme: DividerThemeData(
        color: p.separator,
        space: 1,
        thickness: 1,
      ),
      textTheme: textTheme,
      iconTheme: IconThemeData(color: p.iconSecondary, size: 18),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: sq(Rad.btn),
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
          hoverColor: p.menuHover,
          highlightColor: p.bgTertiary,
        ),
      ),
      listTileTheme: ListTileThemeData(
        mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
          (s) => s.contains(WidgetState.disabled)
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
        ),
        shape: sq(Rad.btn),
        iconColor: p.iconSecondary,
        textColor: p.text,
        selectedColor: p.text,
        selectedTileColor: p.menuHover,
        titleTextStyle: ts(Fs.body, weight: FontWeight.w500, color: p.text),
        subtitleTextStyle: ts(Fs.caption, color: p.textMuted),
        minLeadingWidth: 20,
        horizontalTitleGap: Sp.sm,
      ),
      splashFactory: NoSplash.splashFactory,
      hoverColor: p.menuHover,
      highlightColor: p.bgTertiary,
      focusColor: p.accent.withValues(alpha: 0.2),
      visualDensity: VisualDensity.standard,
      extensions: [p],
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.accent,
        selectionColor: p.accent.withValues(alpha: 0.25),
        selectionHandleColor: p.accent,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(6),
        radius: const Radius.circular(Rad.pill),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          final hovered =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged);
          return p.textFaint.withValues(alpha: hovered ? 0.6 : 0.3);
        }),
      ),
      // Compact dropdown: 14px panel, 4px padding, 1px border and the
      // soft dropdown shadow; rows are AppMenuItem (10px rounded hover).
      popupMenuTheme: PopupMenuThemeData(
        color: popupColor,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: p.isDark ? .6 : .10),
        menuPadding: const EdgeInsets.all(Sp.xs),
        shape: sq(Rad.lg, hairline),
        textStyle: ts(Fs.body, weight: FontWeight.w500, color: p.text),
        mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
          (s) => s.contains(WidgetState.disabled)
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
        ),
        labelTextStyle: WidgetStatePropertyAll(
          ts(Fs.body, weight: FontWeight.w500, color: p.text),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(popupColor),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(3),
          shadowColor: WidgetStatePropertyAll(
            Colors.black.withValues(alpha: p.isDark ? .6 : .10),
          ),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(Sp.xs)),
          shape: WidgetStatePropertyAll(sq(Rad.lg, hairline)),
        ),
      ),
      menuButtonTheme: MenuButtonThemeData(
        style: ButtonStyle(
          mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
            (s) => s.contains(WidgetState.disabled)
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
          ),
          shape: WidgetStatePropertyAll(sq(Rad.btn)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) =>
                s.contains(WidgetState.hovered) ||
                    s.contains(WidgetState.focused)
                ? p.menuHover
                : Colors.transparent,
          ),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          textStyle: WidgetStatePropertyAll(
            ts(Fs.body, weight: FontWeight.w500),
          ),
          foregroundColor: WidgetStatePropertyAll(p.text),
          iconColor: WidgetStatePropertyAll(p.iconSecondary),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.bgFull,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        barrierColor: barrier,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: Sp.lg,
          vertical: Sp.xl,
        ),
        titleTextStyle: ts(Fs.body, weight: FontWeight.w500, color: p.text),
        contentTextStyle: ts(Fs.body, color: p.textMuted),
        actionsPadding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.lg),
        shape: sq(Rad.dialog, BorderSide(color: p.separator)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.bgFull,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: p.bgFull,
        headerForegroundColor: p.text,
        dividerColor: p.separator,
        shape: sq(Rad.dialog, BorderSide(color: p.separator)),
        todayBorder: BorderSide.none,
        todayForegroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.onAccent : p.accentText,
        ),
        dayShape: WidgetStatePropertyAll(sq(Rad.md)),
        dayForegroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? p.onAccent
              : s.contains(WidgetState.disabled)
              ? p.textFaint
              : p.text,
        ),
        dayBackgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : null,
        ),
        dayOverlayColor: WidgetStatePropertyAll(p.menuHover),
        yearForegroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.onAccent : p.text,
        ),
        yearBackgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : null,
        ),
        cancelButtonStyle: builder(AppButtonVariant.secondary),
        confirmButtonStyle: builder(AppButtonVariant.primary),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: p.bgFull,
        shape: sq(Rad.dialog, BorderSide(color: p.separator)),
        dialBackgroundColor: p.bgTertiary,
        hourMinuteShape: sq(Rad.btn),
        hourMinuteColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.ghostBg : p.bgTertiary,
        ),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.ghostFg : p.text,
        ),
        dayPeriodShape: sq(Rad.btn),
        dayPeriodBorderSide: BorderSide.none,
        dayPeriodColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.ghostBg : p.bgTertiary,
        ),
        cancelButtonStyle: builder(AppButtonVariant.secondary),
        confirmButtonStyle: builder(AppButtonVariant.primary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.bgFull,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: barrier,
        showDragHandle: true,
        dragHandleColor: p.iconQuaternary,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Rad.dialog)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.bgTertiary,
        selectedColor: p.ghostBg,
        disabledColor: p.bgSecondary,
        checkmarkColor: p.ghostFg,
        side: BorderSide.none,
        labelStyle: ts(Fs.caption, weight: FontWeight.w500, color: p.textMuted),
        secondaryLabelStyle: ts(
          Fs.caption,
          weight: FontWeight.w500,
          color: p.ghostFg,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
        shape: sq(Rad.sm),
        showCheckmark: false,
      ),
      sliderTheme: appSliderTheme(p),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.borderBtn,
        circularTrackColor: Colors.transparent,
        borderRadius: BorderRadius.circular(Rad.pill),
        linearMinHeight: 6,
      ),
      // Drawer: a floating sheet with a 16px outer radius, a hairline
      // edge and the sidebar shadow over a soft 40% scrim.
      drawerTheme: DrawerThemeData(
        backgroundColor: p.sidebarBg,
        scrimColor: Colors.black.withValues(alpha: .4),
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(Rad.xl),
          ),
          side: BorderSide(color: p.separator),
        ),
        width: 300,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: p.iconSecondary,
        collapsedIconColor: p.iconSecondary,
        textColor: p.text,
        collapsedTextColor: p.text,
        // Accordion: items split by a 1px separator line.
        shape: Border(bottom: BorderSide(color: p.separator)),
        collapsedShape: Border(bottom: BorderSide(color: p.separator)),
        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
        childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        expansionAnimationStyle: const AnimationStyle(
          duration: Motion.normal,
          curve: Motion.curve,
        ),
      ),
      // Tooltip: a light surface (white, 1px border, radius 8,
      // dropdown shadow) with Caption 1/Medium text.
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 300),
        exitDuration: Duration.zero,
        decoration: ShapeDecoration(
          color: p.bgPrimary,
          shadows: p.shadowDropdown,
          shape: sq(Rad.md, hairline),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        textStyle: ts(Fs.caption, weight: FontWeight.w500, color: p.text),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.bgPrimary,
        elevation: 3,
        contentTextStyle: ts(Fs.body, weight: FontWeight.w500, color: p.text),
        shape: sq(Rad.btn, hairline),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: p.fill,
        hoverColor: Colors.transparent,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Sp.md,
          vertical: 6,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: Density.control,
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: Density.control,
          minHeight: Density.control,
        ),
        hintStyle: ts(Fs.small, color: p.textFaint),
        labelStyle: ts(Fs.body, weight: FontWeight.w500, color: p.text),
        floatingLabelStyle: ts(Fs.body, weight: FontWeight.w500, color: p.text),
        helperStyle: ts(
          Fs.caption,
          weight: FontWeight.w500,
          color: p.textMuted,
        ),
        errorStyle: ts(Fs.caption, weight: FontWeight.w500, color: p.danger),
        prefixIconColor: p.iconTertiary,
        suffixIconColor: p.iconTertiary,
        border: inputBorder,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
          backgroundColor: Colors.transparent,
          foregroundColor: p.onAccent,
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: p.isDark
              ? const Color(0xFF737373)
              : const Color(0xFFA1A1A1),
          minimumSize: buttonSize,
          padding: buttonPadding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: buttonText,
          iconSize: Density.icon,
          elevation: 0,
          shape: sq(Rad.btn),
        ).merge(builder(AppButtonVariant.primary)),
      ),
      // Secondary actions: the white bordered button.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
          foregroundColor: p.text,
          disabledForegroundColor: p.textFaint,
          backgroundColor: Colors.transparent,
          side: BorderSide.none,
          minimumSize: buttonSize,
          padding: buttonPadding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: buttonText,
          iconSize: Density.icon,
          shape: sq(Rad.btn),
        ).merge(builder(AppButtonVariant.secondary)),
      ),
      // Quiet text actions: the link button (accent text that
      // underlines on hover).
      textButtonTheme: TextButtonThemeData(
        style:
            TextButton.styleFrom(
                  enabledMouseCursor: SystemMouseCursors.click,
                  disabledMouseCursor: SystemMouseCursors.basic,
                  foregroundColor: p.accentShade(p.isDark ? 400 : 600),
                  disabledForegroundColor: p.textFaint,
                  minimumSize: const Size(0, Density.control),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  iconSize: Density.icon,
                  shape: sq(Rad.md),
                )
                .merge(builder(AppButtonVariant.link))
                .copyWith(
                  textStyle: WidgetStateProperty.resolveWith(
                    (s) =>
                        s.contains(WidgetState.hovered) &&
                            !s.contains(WidgetState.disabled)
                        ? buttonText.copyWith(
                            decoration: TextDecoration.underline,
                          )
                        : buttonText,
                  ),
                ),
      ),
      // Soft accent actions: the ghost button.
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
          foregroundColor: p.ghostFg,
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          elevation: 0,
          minimumSize: buttonSize,
          padding: buttonPadding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: buttonText,
          iconSize: Density.icon,
          shape: sq(Rad.btn),
        ).merge(builder(AppButtonVariant.ghost)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
            (s) => s.contains(WidgetState.disabled)
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
          ),
          visualDensity: VisualDensity.compact,
          textStyle: WidgetStatePropertyAll(buttonText),
          shape: WidgetStatePropertyAll(sq(Rad.sm)),
          side: const WidgetStatePropertyAll(BorderSide.none),
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? p.segmentedThumb
                : p.segmentedBg,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.text : p.textMuted,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
          (s) => s.contains(WidgetState.disabled)
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
        ),
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : p.bgTertiary,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        thumbIcon: const WidgetStatePropertyAll(null),
        padding: EdgeInsets.zero,
      ),
      checkboxTheme: CheckboxThemeData(
        mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
          (s) => s.contains(WidgetState.disabled)
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
        ),
        shape: sq(Rad.xs),
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : p.bgPrimary,
        ),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: WidgetStateBorderSide.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? BorderSide.none
              : BorderSide(color: p.borderBtnHover),
        ),
      ),
      radioTheme: RadioThemeData(
        mouseCursor: WidgetStateProperty.resolveWith<MouseCursor?>(
          (s) => s.contains(WidgetState.disabled)
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
        ),
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accent : p.borderBtnHover,
        ),
      ),
    );
  }
}

/// Paints a Material button in the app style, behind its content: gradients
/// with a hover gradient that fades in, the white bordered secondary
/// surface, the soft ghost wash or a bare link, plus the 98% press.
class _AppButtonBackground extends StatelessWidget {
  const _AppButtonBackground({
    required this.palette,
    required this.variant,
    required this.states,
    required this.child,
  });

  final AppPalette palette;
  final AppButtonVariant variant;
  final Set<WidgetState> states;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final disabled = states.contains(WidgetState.disabled);
    final pressed = !disabled && states.contains(WidgetState.pressed);
    final hovered = !disabled && states.contains(WidgetState.hovered);
    final focused = !disabled && states.contains(WidgetState.focused);
    // Buttons can be smaller than the theme radius (icon buttons in tight
    // rows); the shape still reads right at any size.
    const radius = BorderRadius.all(Radius.circular(Rad.btn));
    LinearGradient v(List<Color> c) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: c,
    );

    Widget surface;
    switch (variant) {
      case AppButtonVariant.primary:
        surface = AnimatedContainer(
          duration: Motion.fast,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: disabled
                ? p.fill
                : Color.alphaBlend(
                    Colors.black.withValues(
                      alpha: pressed
                          ? .12
                          : hovered
                          ? .06
                          : 0,
                    ),
                    p.accent,
                  ),
          ),
          child: child,
        );
      case AppButtonVariant.danger:
        surface = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: v(
              p.dangerGradient(
                hovered: hovered,
                pressed: pressed,
                disabled: disabled,
              ),
            ),
          ),
          child: child,
        );
      case AppButtonVariant.secondary:
        surface = AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: disabled
                ? p.bgSecondary
                : pressed
                ? p.bgPrimaryActive
                : hovered
                ? Color.alphaBlend(p.hover, p.surface)
                : p.surface,
            border: Border.all(
              color: disabled
                  ? p.borderBtn
                  : pressed
                  ? p.borderBtnActive
                  : hovered
                  ? p.borderBtnHover
                  : p.borderBtn,
            ),
          ),
          child: child,
        );
      case AppButtonVariant.ghost:
        surface = AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: disabled
                ? p.bgSecondary
                : pressed
                ? p.ghostActive
                : hovered
                ? p.ghostHover
                : p.ghostBg,
          ),
          child: child,
        );
      case AppButtonVariant.link:
        surface = AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.curve,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.all(Radius.circular(Rad.md)),
            color: Colors.transparent,
          ),
          child: child,
        );
    }
    if (focused) {
      surface = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: p.focusRing, width: 2),
        ),
        child: surface,
      );
    }
    // No press scale: shrinking and springing back made icons and buttons
    // look like they jitter. Pressed state is shown by colour only.
    return surface;
  }
}

/// Draws the focus ring outside the field while keeping its layout stable.
class _FieldBorder extends OutlineInputBorder {
  const _FieldBorder({required super.borderSide, required this.glow})
    : super(borderRadius: const BorderRadius.all(Radius.circular(Rad.btn)));

  final Color glow;

  @override
  _FieldBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
    double? gapPadding,
  }) => _FieldBorder(borderSide: borderSide ?? this.borderSide, glow: glow);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is _FieldBorder
      ? _FieldBorder(
          borderSide: BorderSide.lerp(a.borderSide, borderSide, t),
          glow: Color.lerp(a.glow, glow, t)!,
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is _FieldBorder ? b.lerpFrom(this, t) : super.lerpTo(b, t);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    if (glow.a > 0) {
      final edge = borderRadius.toRRect(rect);
      canvas.drawDRRect(edge.inflate(3), edge, Paint()..color = glow);
    }
    super.paint(
      canvas,
      rect,
      gapStart: gapStart,
      gapExtent: gapExtent,
      gapPercentage: gapPercentage,
      textDirection: textDirection,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _FieldBorder &&
      other.borderSide == borderSide &&
      other.glow == glow;

  @override
  int get hashCode => Object.hash(borderSide, glow);
}
