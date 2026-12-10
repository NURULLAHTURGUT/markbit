import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../theme/app_palette.dart';
import '../theme/tokens.dart';
import 'app_icon_button.dart';
import 'kit/spinner.dart';

/// Shared modal frame with inline header, padded body and optional footer.
///
/// Keeping all dialogs on this one widget is what makes them look like part
/// of the same product instead of a mix of Material defaults.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.onBack,
    this.content,
    this.icon,
    this.iconColor,
    this.subtitle,
    this.actions = const [],
    this.footerLeading,
    this.headerActions = const [],
    this.width = 440,
    this.height,
    this.maxHeight,
    this.scrollable = true,
    this.bodyPadding = const EdgeInsets.all(Sp.xlg),
    this.showClose = true,
    this.onClose,
  });

  final String title;
  final VoidCallback? onBack;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget? content;

  /// Footer buttons, right aligned. The last one is the primary action.
  final List<Widget> actions;

  /// Optional widget shown on the left of the footer (e.g. a destructive
  /// "Remove" action or a status text).
  final Widget? footerLeading;

  /// Extra icon buttons shown in the header before the close button.
  final List<Widget> headerActions;

  /// Preferred width; shrinks on narrow windows.
  final double width;

  /// Fixed body+chrome height (for list / split layouts). When null the
  /// dialog hugs its content up to [maxHeight].
  final double? height;
  final double? maxHeight;

  /// Wraps [content] in a scroll view. Disable for content that manages its
  /// own scrolling (lists with `Expanded`, split panes).
  final bool scrollable;
  final EdgeInsets bodyPadding;
  final bool showClose;
  final VoidCallback? onClose;

  /// Footer button styling: medium buttons, and text buttons read as
  /// secondary (white, bordered) actions, the way a Modal pairs Cancel with
  /// its primary action.
  static ThemeData footerTheme(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.outlinedButtonTheme.style;
    return theme.copyWith(
      textButtonTheme: TextButtonThemeData(style: secondary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    final available =
        media.size.height - media.viewInsets.bottom - media.padding.vertical;
    final double ceiling = (available - 88).clamp(160.0, double.infinity);
    final double limit = (maxHeight ?? 760.0).clamp(160.0, ceiling);
    final titleStyle = TextStyle(
      color: p.text,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    final titleText = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );
    final subtitleStyle = TextStyle(color: p.textMuted, fontSize: Fs.small);
    final flexibleActions = headerActions.any((action) => action is Flexible);
    final header = _Header(
      subtitle: subtitle,
      builder: (context, open, toggle) => SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Sp.lg),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                if (onBack != null) ...[
                  AppIconButton(
                    icon: LucideIcons.chevronLeft,
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                    onPressed: onBack,
                  ),
                  const SizedBox(width: Sp.xs),
                ] else if (icon != null &&
                    !(icon == LucideIcons.info &&
                        subtitle != null &&
                        !_fits(
                          context,
                          constraints.maxWidth - _chromeWidth,
                          titleStyle,
                          subtitleStyle,
                        ))) ...[
                  // A plain info glyph would repeat the "i" button on the right.
                  Icon(
                    icon,
                    size: Density.icon,
                    color: iconColor ?? p.textMuted,
                  ),
                  const SizedBox(width: Sp.sm),
                ],
                if (subtitle == null && flexibleActions)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .4,
                    ),
                    child: titleText,
                  )
                else
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, area) {
                        // A description that does not fit beside the title
                        // moves behind an "i" button, so it never cuts the
                        // title short.
                        if (subtitle == null ||
                            _fits(
                              context,
                              area.maxWidth,
                              titleStyle,
                              subtitleStyle,
                            )) {
                          return Row(
                            children: [
                              Flexible(child: titleText),
                              if (subtitle != null) ...[
                                const SizedBox(width: Sp.sm),
                                Flexible(
                                  flex: 3,
                                  child: Text(
                                    subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: subtitleStyle,
                                  ),
                                ),
                              ],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: titleText),
                            const SizedBox(width: Sp.xs),
                            AppIconButton(
                              icon: LucideIcons.info,
                              tooltip: context.tr('Details'),
                              active: open,
                              onPressed: toggle,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                if (headerActions.isNotEmpty) ...[
                  const SizedBox(width: Sp.sm),
                  ...headerActions,
                ],
                if (showClose) ...[
                  const SizedBox(width: Sp.xs),
                  DialogCloseButton(
                    onPressed: onClose ?? () => Navigator.maybePop(context),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    Widget? body;
    if (content != null) {
      body = DefaultTextStyle.merge(
        style: TextStyle(
          color: p.textMuted,
          fontSize: Fs.body,
          height: Fs.lineHeight(Fs.body),
        ),
        child: scrollable
            ? SingleChildScrollView(padding: bodyPadding, child: content)
            : Padding(padding: bodyPadding, child: content),
      );
      body = height != null ? Expanded(child: body) : Flexible(child: body);
    }

    final hasFooter = actions.isNotEmpty || footerLeading != null;
    final footer = hasFooter
        ? Theme(
            data: footerTheme(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Sp.lg,
                vertical: Sp.md,
              ),
              child: Row(
                children: [
                  if (footerLeading != null) ...[
                    // Align fills the leading half, so the actions' half
                    // starts mid-way and ends at the right edge. A bare
                    // Flexible left its unused width after the actions,
                    // pulling them towards the centre.
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: footerLeading,
                      ),
                    ),
                    const SizedBox(width: Sp.sm),
                  ],
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Sp.sm,
                      runSpacing: Sp.sm,
                      children: actions,
                    ),
                  ),
                ],
              ),
            ),
          )
        : null;

    return AppDialogSurface(
      width: width.clamp(0.0, 1120.0),
      height: height?.clamp(0.0, limit),
      maxHeight: limit,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (body != null) ...[const Divider(), body],
          if (footer != null) ...[const Divider(), footer],
        ],
      ),
    );
  }
}

extension on AppDialog {
  /// Rough width of the header around the title: padding, a leading icon,
  /// header actions and the close button. Only used to decide whether the
  /// leading info glyph stays; the exact fit is measured in the title area.
  double get _chromeWidth =>
      Sp.lg * 2 +
      (icon != null ? Density.icon + Sp.sm : 0) +
      headerActions.length * (Density.controlSm + Sp.sm) +
      (showClose ? Density.controlSm + Sp.xs : 0);

  /// Whether the title and the whole description fit on one line in [width].
  bool _fits(
    BuildContext context,
    double width,
    TextStyle titleStyle,
    TextStyle subtitleStyle,
  ) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    return measure(title, titleStyle) +
            Sp.sm +
            measure(subtitle!, subtitleStyle) <=
        width;
  }
}

/// The header row plus, once its "i" button is pressed, the full
/// description on its own lines below it (inside the dialog, so it never
/// covers the dialog's buttons).
class _Header extends StatefulWidget {
  const _Header({required this.subtitle, required this.builder});
  final String? subtitle;
  final Widget Function(BuildContext context, bool open, VoidCallback toggle)
  builder;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final row = widget.builder(
      context,
      _open,
      () => setState(() => _open = !_open),
    );
    if (widget.subtitle == null) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        AnimatedSize(
          duration: Motion.fast,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  key: const ValueKey('dialog-info-card'),
                  padding: const EdgeInsets.fromLTRB(Sp.lg, 0, Sp.lg, Sp.md),
                  child: SelectableText(
                    widget.subtitle!,
                    style: TextStyle(
                      color: p.textMuted,
                      fontSize: Fs.small,
                      height: Fs.lineHeight(Fs.small),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Shared surface and shadow for tool dialogs and settings.
class AppDialogSurface extends StatelessWidget {
  const AppDialogSurface({
    super.key,
    required this.width,
    required this.child,
    this.height,
    this.maxHeight = 760,
  });

  final double width;
  final double? height;
  final double maxHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Rad.dialog),
      side: BorderSide(color: p.border),
    );
    return Center(
      child: Padding(
        // Keeps the dialog's header (and its close button) below the window
        // caption buttons, which are drawn over everything on Windows.
        padding: const EdgeInsets.symmetric(horizontal: Sp.xl, vertical: 44),
        child: Container(
          width: width,
          height: height,
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: ShapeDecoration(
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? .5 : .18),
                blurRadius: 48,
                offset: const Offset(0, 16),
              ),
            ],
            shape: shape.copyWith(side: BorderSide.none),
          ),
          child: Material(
            color: p.surface,
            elevation: 0,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Quiet close control at the trailing edge of a dialog header.
class DialogCloseButton extends StatelessWidget {
  const DialogCloseButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppIconButton(
    icon: LucideIcons.x,
    onPressed: onPressed,
    tooltip: context.tr('Close'),
  );
}

/// Muted secondary "Cancel"-style footer button.
class DialogCancelButton extends StatelessWidget {
  const DialogCancelButton({super.key, this.label = 'Cancel', this.result});
  final String label;
  final Object? result;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => Navigator.pop(context, result),
    child: Text(context.tr(label)),
  );
}

/// Small uppercase label used to title a group of fields in a dialog.
class DialogLabel extends StatelessWidget {
  const DialogLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: p.text,
                fontSize: Fs.body,
                height: Fs.lineHeight(Fs.body),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Selectable row used by list-style pickers inside dialogs.
class DialogListItem extends StatelessWidget {
  const DialogListItem({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.selected = false,
    this.onTap,
    this.titleStyle,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? p.selection : Colors.transparent,
        shape: Squircle.border(Rad.btn),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: onTap,
          hoverColor: p.hover,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.md,
              vertical: Sp.sm,
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      size: Density.icon,
                      color: selected ? p.accentText : p.textMuted,
                    ),
                    child: leading!,
                  ),
                  const SizedBox(width: Sp.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DefaultTextStyle.merge(
                        style: TextStyle(
                          color: p.text,
                          fontSize: Fs.small,
                          height: Fs.lineHeight(Fs.small),
                          fontWeight: FontWeight.w500,
                        ).merge(titleStyle),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        child: title,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        DefaultTextStyle.merge(
                          style: TextStyle(
                            color: p.textMuted,
                            fontSize: Fs.caption,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          child: subtitle!,
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: Sp.sm),
                  trailing!,
                ] else if (selected)
                  Icon(
                    LucideIcons.check,
                    size: Density.icon,
                    color: p.accentText,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Centered empty / loading / error message for dialog bodies.
class DialogEmptyState extends StatelessWidget {
  const DialogEmptyState({
    super.key,
    required this.message,
    this.icon = LucideIcons.inbox,
    this.loading = false,
  });
  final String message;
  final IconData icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Sp.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const AppSpinner(size: 24)
            else
              Icon(icon, size: 28, color: p.textFaint),
            const SizedBox(height: Sp.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: p.textMuted,
                fontSize: Fs.small,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
