import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_palette.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/brand_logo.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/spinner.dart';
import '../../domain/ai/ai_tool_run.dart';
import '../settings/connections/mcp_brand.dart';
import '../settings/connections/mcp_strings.dart';
import '../../core/widgets/kit/text_menu.dart';

class AiToolCard extends StatefulWidget {
  const AiToolCard(this.run, {super.key, required this.onDecision});

  final AiToolRun run;
  final ValueChanged<AiToolApproval> onDecision;

  @override
  State<AiToolCard> createState() => _AiToolCardState();
}

class _AiToolCardState extends State<AiToolCard> {
  late bool _arguments = widget.run.status == AiToolStatus.pending;
  bool _result = false;
  bool _submitted = false;

  void _decide(AiToolApproval decision) {
    setState(() => _submitted = true);
    widget.onDecision(decision);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final run = widget.run;
    final (status, icon, color) = switch (run.status) {
      AiToolStatus.pending => (
        'Awaiting approval',
        LucideIcons.shield,
        p.textMuted,
      ),
      AiToolStatus.running => ('Running', LucideIcons.loader, p.accentText),
      AiToolStatus.succeeded => (
        'Completed',
        LucideIcons.circleCheck,
        p.successFg,
      ),
      AiToolStatus.failed => ('Failed', LucideIcons.circleAlert, p.errorFg),
      AiToolStatus.denied => ('Denied', LucideIcons.ban, p.textMuted),
      AiToolStatus.cancelled => ('Cancelled', LucideIcons.circleX, p.textMuted),
    };
    final pending = run.status == AiToolStatus.pending;
    return Container(
      padding: const EdgeInsets.all(Sp.sm),
      decoration: BoxDecoration(
        color: p.bgSecondary,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(Rad.lg),
      ),
      child: Column(
        spacing: Sp.sm,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: Sp.sm,
            children: [
              BrandLogo(mcpBrand(run.brand), 34),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      run.tool,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.text,
                        fontSize: Fs.small,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      run.server,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: Fs.caption,
                      ),
                    ),
                  ],
                ),
              ),
              Tooltip(
                message: mcpText(context, status),
                child: run.status == AiToolStatus.running
                    ? const AppSpinner(size: 16)
                    : Icon(
                        icon,
                        size: 16,
                        color: color,
                        semanticLabel: mcpText(context, status),
                      ),
              ),
            ],
          ),
          if (pending)
            Text(
              run.readOnly
                  ? mcpText(context, 'Read-only')
                  : context.tr('May make changes'),
              style: TextStyle(
                color: run.readOnly ? p.textMuted : p.text,
                fontWeight: FontWeight.w600,
                fontSize: Fs.small,
              ),
            ),
          if (pending)
            Text(
              mcpText(
                context,
                'This tool sends the shown arguments to {host}.',
                {'host': run.host},
              ),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          _expander(
            context,
            'Arguments',
            _arguments,
            () => setState(() => _arguments = !_arguments),
          ),
          _payload(context, run.arguments, expanded: _arguments),
          if (pending)
            Wrap(
              spacing: Sp.xs,
              runSpacing: Sp.xs,
              children: [
                AppButton.primary(
                  label: mcpText(context, 'Allow once'),
                  size: AppButtonSize.small,
                  onPressed: _submitted
                      ? null
                      : () => _decide(AiToolApproval.once),
                ),
                AppButton.secondary(
                  label: mcpText(context, 'Always allow for this tool'),
                  size: AppButtonSize.small,
                  onPressed: _submitted
                      ? null
                      : () => _decide(AiToolApproval.always),
                ),
                AppButton(
                  label: mcpText(context, 'Deny'),
                  variant: AppButtonVariant.ghost,
                  size: AppButtonSize.small,
                  onPressed: _submitted
                      ? null
                      : () => _decide(AiToolApproval.deny),
                ),
              ],
            ),
          if (run.result case final result?) ...[
            Divider(height: 1, color: p.border),
            _expander(
              context,
              'Result',
              _result,
              () => setState(() => _result = !_result),
            ),
            if (_result)
              _payload(context, mcpText(context, result), expanded: true),
          ],
        ],
      ),
    );
  }

  Widget _expander(
    BuildContext context,
    String label,
    bool expanded,
    VoidCallback toggle,
  ) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: AppButton(
      label: mcpText(context, label),
      trailingIcon: expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
      variant: AppButtonVariant.ghost,
      size: AppButtonSize.xs,
      onPressed: toggle,
    ),
  );

  Widget _payload(
    BuildContext context,
    String value, {
    required bool expanded,
  }) {
    final p = context.palette;
    final style = TextStyle(
      fontFamily: 'monospace',
      fontSize: Fs.caption,
      color: p.textMuted,
    );
    String pretty;
    try {
      pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(value));
    } on FormatException {
      pretty = value;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.codeBg,
        borderRadius: BorderRadius.circular(Rad.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Sp.sm),
        child: expanded
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 204),
                child: SingleChildScrollView(
                  primary: false,
                  child: SelectableText(
                    contextMenuBuilder: fieldMenu,
                    pretty,
                    style: style,
                  ),
                ),
              )
            : Text(
                value,
                style: style,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
      ),
    );
  }
}
