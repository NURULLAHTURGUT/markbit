// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';

/// The title every settings page starts with, already translated.
class SettingsPageHeader extends StatelessWidget {
  const SettingsPageHeader(this.title, this.description, {super.key});

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: Sp.xs,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: Fs.headline - 2,
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
        ),
        Text(
          description,
          style: TextStyle(fontSize: Fs.small, color: p.textMuted),
        ),
      ],
    );
  }
}

/// A titled card with dividers between its settings.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup(
    this.title, {
    super.key,
    this.actions = const [],
    required this.children,
  });

  final String title;
  final List<Widget> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Sp.md,
          runSpacing: Sp.sm,
          children: [
            Text(
              title,
              style: TextStyle(
                color: p.text,
                fontSize: Fs.title - 1,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (actions.isNotEmpty)
              Wrap(spacing: Sp.sm, runSpacing: Sp.xs, children: actions),
          ],
        ),
        const SizedBox(height: Sp.sm),
        Material(
          color: Color.alphaBlend(p.fill.withValues(alpha: .25), p.surface),
          shape: Squircle.border(Rad.lg, side: BorderSide(color: p.border)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  Divider(height: 1, thickness: 1, color: p.separator),
                child,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A title and optional description beside a compact control, with room for
/// fields or other wide controls below.
class SettingsRow extends StatelessWidget {
  const SettingsRow(
    this.title, {
    super.key,
    this.description,
    this.leading,
    this.trailing,
    this.below,
    this.padding = const EdgeInsets.symmetric(
      horizontal: Sp.md + 2,
      vertical: Sp.md,
    ),
  });

  final String title;
  final String? description;
  final Widget? leading;
  final Widget? trailing;
  final Widget? below;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final heading = Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: Sp.md)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: p.text,
                  fontSize: Fs.small,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (description case final description?) ...[
                const SizedBox(height: Sp.xs),
                Text(
                  description,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: Fs.caption,
                    height: Fs.lineHeight(Fs.caption),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final control = trailing;
          final stackControl = constraints.maxWidth < 220;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (control == null || stackControl)
                heading
              else
                Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: Sp.md),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .62,
                      ),
                      child: control,
                    ),
                  ],
                ),
              if (control != null && stackControl) ...[
                const SizedBox(height: Sp.sm),
                control,
              ],
              if (below != null) ...[const SizedBox(height: Sp.sm), below!],
            ],
          );
        },
      ),
    );
  }
}

/// Existing setting call sites can opt into a trailing control.
class SettingsSection extends StatelessWidget {
  const SettingsSection(
    this.title,
    this.child, {
    super.key,
    this.help,
    this.trailing = false,
    this.inline = false,
  });

  final String title;
  final Widget child;
  final String? help;
  final bool trailing;
  final bool inline;

  @override
  Widget build(BuildContext context) => SettingsRow(
    title,
    description: help,
    trailing: trailing ? child : null,
    below: trailing ? null : child,
    padding: inline
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: Sp.md + 2, vertical: Sp.md),
  );
}
