// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/pressable.dart';

class ConnectionMethod {
  const ConnectionMethod(
    this.title,
    this.subtitle,
    this.icon,
    this.build, {
    this.connected = false,
    this.heading,
  });

  final String title;
  final String subtitle;
  final String? heading;
  final IconData icon;
  final WidgetBuilder build;
  final bool connected;
}

class ConnectionDetailDialog extends StatefulWidget {
  const ConnectionDetailDialog({
    super.key,
    required this.brand,
    required this.methods,
    this.title,
    this.footer,
    this.initialMethod = 0,
  });

  final Brand brand;
  final List<ConnectionMethod> methods;
  final String? title;
  final Widget? footer;
  final int initialMethod;

  @override
  State<ConnectionDetailDialog> createState() => _ConnectionDetailDialogState();
}

class _ConnectionDetailDialogState extends State<ConnectionDetailDialog> {
  late int _selection = widget.initialMethod;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final name = context.tr(widget.title ?? widget.brand.name);
    final connected = widget.methods.where((method) => method.connected).length;
    final method = widget.methods[_selection];
    return AppDialogSurface(
      width: 860,
      height: 560,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < 610 || constraints.maxHeight < 330;
          final sidebar = Container(
            width: compact ? null : 245,
            decoration: BoxDecoration(
              color: p.bgSecondary,
              border: compact
                  ? Border(bottom: BorderSide(color: p.border))
                  : Border(right: BorderSide(color: p.border)),
            ),
            padding: const EdgeInsets.all(Sp.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BrandLogo(widget.brand, compact ? 36 : 44),
                    if (compact) ...[
                      const SizedBox(width: Sp.sm),
                      Expanded(child: _name(context, name, connected)),
                      DialogCloseButton(
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ],
                ),
                if (!compact) ...[
                  const SizedBox(height: Sp.sm),
                  _name(context, name, connected),
                ],
                const SizedBox(height: Sp.md),
                if (compact)
                  Row(
                    spacing: Sp.xs,
                    children: [
                      for (var i = 0; i < widget.methods.length; i++)
                        Expanded(child: _method(context, i, compact: true)),
                    ],
                  )
                else
                  Expanded(
                    child: ListView(
                      children: [
                        for (var i = 0; i < widget.methods.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Sp.xs),
                            child: _method(context, i, compact: false),
                          ),
                      ],
                    ),
                  ),
                if (!compact && widget.footer != null) widget.footer!,
              ],
            ),
          );
          final detail = Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Sp.xl,
                    Sp.lg,
                    Sp.lg,
                    Sp.xs,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          context.tr(method.heading ?? method.title),
                          style: TextStyle(
                            color: p.text,
                            fontSize: Fs.headline,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!compact)
                        DialogCloseButton(
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey(_selection),
                    child: Builder(builder: method.build),
                  ),
                ),
              ],
            ),
          );
          return compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [sidebar, detail],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [sidebar, detail],
                );
        },
      ),
    );
  }

  Widget _name(BuildContext context, String name, int connected) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Sp.xs,
    children: [
      Text(
        name,
        style: TextStyle(
          color: context.palette.text,
          fontSize: Fs.title2,
          fontWeight: FontWeight.w600,
        ),
      ),
      Text(
        context.tr('{connected} of {total} methods connected', {
          'connected': connected,
          'total': widget.methods.length,
        }),
        style: TextStyle(
          color: context.palette.textMuted,
          fontSize: Fs.caption,
        ),
      ),
    ],
  );

  Widget _method(BuildContext context, int index, {required bool compact}) {
    final p = context.palette;
    final method = widget.methods[index];
    final selected = index == _selection;
    final title = Text(
      context.tr(method.title),
      style: TextStyle(
        color: p.text,
        fontSize: Fs.small,
        fontWeight: FontWeight.w600,
      ),
    );
    return AppPressable(
      key: ValueKey('connection-method-${method.title}'),
      cursor: SystemMouseCursors.click,
      pressScale: 1,
      onTap: () => setState(() => _selection = index),
      selected: selected,
      builder: (context, state) => AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.all(Sp.sm),
        decoration: BoxDecoration(
          color: selected
              ? p.fill
              : state.hover
              ? p.menuHover
              : Colors.transparent,
          borderRadius: BorderRadius.circular(Rad.md),
          border: Border.all(
            color: state.focused ? p.focusRing : Colors.transparent,
          ),
        ),
        child: Row(
          spacing: Sp.sm,
          children: [
            Container(
              width: Density.control,
              height: Density.control,
              decoration: BoxDecoration(
                color: p.bgPrimary,
                borderRadius: BorderRadius.circular(Rad.sm),
              ),
              child: Icon(method.icon, size: Density.icon, color: p.textMuted),
            ),
            if (compact)
              Expanded(child: title)
            else
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    Text(
                      context.tr(method.subtitle),
                      style: TextStyle(color: p.textMuted, fontSize: Fs.micro),
                    ),
                  ],
                ),
              ),
            if (method.connected)
              Icon(
                LucideIcons.circleCheck,
                size: Density.iconSm,
                color: p.successFg,
              ),
          ],
        ),
      ),
    );
  }
}

class ConnectionMethodPane extends StatelessWidget {
  const ConnectionMethodPane({
    super.key,
    required this.brand,
    required this.description,
    required this.capabilities,
    required this.action,
    this.form = const [],
    this.mockIcon = LucideIcons.calendarDays,
  });

  final Brand brand;
  final String description;
  final List<String> capabilities;
  final List<Widget> form;
  final Widget action;
  final IconData mockIcon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('connection-detail-scroll'),
            padding: const EdgeInsets.fromLTRB(Sp.xl, Sp.md, Sp.xl, Sp.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Sp.md,
              children: [
                _ConnectionHero(brand, mockIcon),
                Text(
                  context.tr(description),
                  style: TextStyle(color: p.textMuted, fontSize: Fs.small),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Sp.xs,
                  children: [
                    Text(
                      context.tr('What you can do'),
                      style: TextStyle(
                        color: p.text,
                        fontSize: Fs.small,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final capability in capabilities)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: Sp.sm,
                        children: [
                          Icon(
                            LucideIcons.check,
                            size: Density.icon,
                            color: p.successFg,
                          ),
                          Expanded(
                            child: Text(
                              context.tr(capability),
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: Fs.caption,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                ...form,
              ],
            ),
          ),
        ),
        Container(
          alignment: AlignmentDirectional.centerEnd,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: p.border)),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.xl,
            vertical: Sp.md,
          ),
          child: action,
        ),
      ],
    );
  }
}

class _ConnectionHero extends StatelessWidget {
  const _ConnectionHero(this.brand, this.mockIcon);

  final Brand brand;
  final IconData mockIcon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 132,
      padding: const EdgeInsets.symmetric(horizontal: Sp.md),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(Rad.lg),
        gradient: LinearGradient(
          colors: [
            Color.alphaBlend(p.accent.withValues(alpha: .08), p.bgSecondary),
            p.bgSecondary,
          ],
        ),
      ),
      child: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: Sp.sm,
          children: [
            BrandLogo(brand, 44),
            Icon(LucideIcons.ellipsis, size: Density.icon, color: p.accentText),
            Icon(
              LucideIcons.arrowRight,
              size: Density.icon,
              color: p.accentText,
            ),
            Flexible(
              child: Container(
                width: 142,
                padding: const EdgeInsets.all(Sp.sm),
                decoration: BoxDecoration(
                  color: p.bgPrimary,
                  borderRadius: BorderRadius.circular(Rad.md),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Sp.xs,
                  children: [
                    Row(
                      spacing: Sp.xs,
                      children: [
                        Icon(
                          LucideIcons.bookOpen,
                          size: Density.iconSm,
                          color: p.textMuted,
                        ),
                        Flexible(
                          child: Text(
                            'Markbit',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontSize: Fs.caption,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      spacing: Sp.xs,
                      children: [
                        Icon(
                          mockIcon,
                          size: Density.iconSm,
                          color: p.accentText,
                        ),
                        Flexible(
                          child: Container(
                            width: 76,
                            height: Sp.xs,
                            decoration: BoxDecoration(
                              color: p.ghostHover,
                              borderRadius: BorderRadius.circular(Rad.pill),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
