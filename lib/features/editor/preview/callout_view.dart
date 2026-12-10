// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../domain/markdown_callout.dart';
import '../note_tools.dart';

class CalloutFrame extends StatelessWidget {
  const CalloutFrame({super.key, required this.type, required this.child});

  final CalloutType type;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = type.tint(context.palette);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        border: Border.all(color: color.withValues(alpha: .24)),
        borderRadius: BorderRadius.circular(Rad.md),
      ),
      child: Padding(padding: const EdgeInsets.all(Sp.md), child: child),
    );
  }
}

class CalloutView extends StatefulWidget {
  const CalloutView({super.key, required this.header, required this.body});

  final CalloutHeader header;
  final Widget? body;

  @override
  State<CalloutView> createState() => _CalloutViewState();
}

class _CalloutViewState extends State<CalloutView> {
  late bool _expanded = widget.header.fold != CalloutFold.collapsed;

  @override
  void didUpdateWidget(CalloutView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.header.fold != widget.header.fold) {
      _expanded = widget.header.fold != CalloutFold.collapsed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    final foldable = header.fold != CalloutFold.fixed;
    final color = header.type.tint(context.palette);
    final title = header.title.isEmpty
        ? context.tr(header.type.label)
        : header.title;
    final row = Row(
      children: [
        Icon(header.type.icon, size: Density.icon, color: color),
        const SizedBox(width: Sp.sm),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: Fs.body,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (foldable)
          Icon(
            _expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
            size: Density.icon,
            color: color,
          ),
      ],
    );
    return CalloutFrame(
      type: header.type,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (foldable)
            Semantics(
              button: true,
              expanded: _expanded,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(Rad.sm),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: row,
                ),
              ),
            )
          else
            row,
          if ((!foldable || _expanded) && widget.body != null) ...[
            const SizedBox(height: Sp.sm),
            widget.body!,
          ],
        ],
      ),
    );
  }
}
