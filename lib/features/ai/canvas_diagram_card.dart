// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/kit/spinner.dart';
import '../canvas/canvas_ai.dart';

/// Stands in for a `markbit-canvas` block in a chat answer: what the
/// diagram holds and a button that draws it on the canvas.
class CanvasDiagramCard extends StatelessWidget {
  const CanvasDiagramCard({
    super.key,
    required this.source,
    this.streaming = false,
    this.drawn = false,
    this.onDraw,
  });

  final String source;
  final bool streaming, drawn;
  final VoidCallback? onDraw;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final diagram = streaming ? null : CanvasAiDiagram.parse(source);
    final failed = !streaming && diagram == null;
    final title = diagram == null || diagram.title.isEmpty
        ? context.tr('Diagram')
        : diagram.title;
    final detail = streaming
        ? context.tr('Preparing the diagram…')
        : failed
        ? context.tr('The diagram could not be read.')
        : [
            context.tr('{n} items').replaceAll('{n}', '${diagram!.itemCount}'),
            if (diagram.linkCount > 0)
              context
                  .tr('{n} connections')
                  .replaceAll('{n}', '${diagram.linkCount}'),
            if (diagram.groupCount > 0)
              context
                  .tr('{n} groups')
                  .replaceAll('{n}', '${diagram.groupCount}'),
          ].join(' · ');
    return Container(
      key: const ValueKey('canvas-diagram-card'),
      margin: const EdgeInsets.symmetric(vertical: Sp.sm),
      padding: const EdgeInsets.all(Sp.md),
      decoration: BoxDecoration(
        color: p.bgSecondary,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(Rad.lg),
      ),
      child: Row(
        spacing: Sp.md,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (failed ? p.errorFg : p.accent).withValues(
                alpha: p.isDark ? .16 : .1,
              ),
              borderRadius: BorderRadius.circular(Rad.md),
            ),
            child: streaming
                ? const AppSpinner(size: 16)
                : Icon(
                    failed ? LucideIcons.triangleAlert : LucideIcons.workflow,
                    size: 17,
                    color: failed ? p.errorFg : p.accent,
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
                ),
              ],
            ),
          ),
          if (!streaming && !failed && onDraw != null)
            drawn
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: Sp.xs,
                    children: [
                      Icon(LucideIcons.check, size: 14, color: p.successFg),
                      Text(
                        context.tr('Added'),
                        style: TextStyle(
                          color: p.successFg,
                          fontSize: Fs.caption,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      AppIconButton(
                        key: const ValueKey('canvas-diagram-again'),
                        icon: LucideIcons.copyPlus,
                        tooltip: context.tr('Add again'),
                        boxSize: 26,
                        onPressed: onDraw,
                      ),
                    ],
                  )
                : AppButton.primary(
                    key: const ValueKey('canvas-diagram-draw'),
                    label: context.tr('Add to canvas'),
                    leadingIcon: LucideIcons.squarePlus,
                    size: AppButtonSize.small,
                    onPressed: onDraw,
                  ),
        ],
      ),
    );
  }
}
