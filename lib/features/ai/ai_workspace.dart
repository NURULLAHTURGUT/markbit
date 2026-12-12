part of 'ai_panel.dart';

class _MessageSearch extends StatelessWidget {
  const _MessageSearch({
    required this.controller,
    required this.count,
    required this.index,
    required this.onMove,
    required this.onClose,
  });
  final TextEditingController controller;
  final int count, index;
  final ValueChanged<int> onMove;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Sp.md, Sp.sm, Sp.sm, 0),
      child: Row(
        spacing: Sp.xs,
        children: [
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): onClose,
                const SingleActivator(
                  LogicalKeyboardKey.enter,
                  shift: true,
                ): () =>
                    onMove(-1),
              },
              child: TextField(
                key: const ValueKey('ai-message-search'),
                autofocus: true,
                controller: controller,
                onChanged: (_) => onMove(0),
                onSubmitted: (_) => onMove(1),
                onEditingComplete: () {},
                decoration: InputDecoration(
                  hintText: context.tr('Search'),
                  prefixIcon: const Icon(LucideIcons.search, size: 15),
                  suffixText: controller.text.trim().isEmpty
                      ? null
                      : count == 0
                      ? '0 / 0'
                      : '${index.clamp(0, count - 1) + 1} / $count',
                  suffixStyle: TextStyle(
                    fontSize: Fs.caption,
                    color: count == 0 ? p.warning : p.textMuted,
                  ),
                ),
              ),
            ),
          ),
          AppIconButton(
            icon: LucideIcons.chevronUp,
            tooltip: context.tr('Previous'),
            onPressed: count == 0 ? null : () => onMove(-1),
          ),
          AppIconButton(
            icon: LucideIcons.chevronDown,
            tooltip: context.tr('Next'),
            onPressed: count == 0 ? null : () => onMove(1),
          ),
          AppIconButton(
            icon: LucideIcons.x,
            tooltip: context.tr('Close'),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({
    required this.quick,
    required this.onPick,
    required this.canvas,
    required this.noteTitle,
  });
  final List<(String, String, IconData)> quick;
  final ValueChanged<String> onPick;
  final bool canvas;
  final String noteTitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: const EdgeInsets.all(Sp.xlg),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (box.maxHeight - 2 * Sp.xlg).clamp(0.0, double.infinity),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 408),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: p.isDark ? .16 : .09),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(MarkbitIcons.ai, size: 23, color: p.accentText),
                  ),
                  const SizedBox(height: Sp.lg),
                  Text(
                    context.tr(
                      canvas ? 'Ask about this canvas' : 'Ask about this note',
                    ),
                    style: TextStyle(
                      fontSize: Fs.title2,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -.45,
                      height: 1.24,
                      color: p.text,
                    ),
                  ),
                  if (noteTitle.isNotEmpty) ...[
                    const SizedBox(height: Sp.sm),
                    Row(
                      spacing: 6,
                      children: [
                        Icon(
                          canvas ? LucideIcons.shapes : LucideIcons.fileText,
                          size: 14,
                          color: p.textMuted,
                        ),
                        Flexible(
                          child: Text(
                            noteTitle,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: Fs.small,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: Sp.xl),
                  Text(
                    context.tr('Quick actions'),
                    style: TextStyle(
                      fontSize: Fs.caption,
                      fontWeight: FontWeight.w500,
                      color: p.textMuted,
                    ),
                  ),
                  const SizedBox(height: Sp.sm),
                  Material(
                    color: p.surface,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: p.border),
                      borderRadius: BorderRadius.circular(Rad.lg),
                    ),
                    child: Column(
                      children: [
                        for (final (i, action) in quick.indexed) ...[
                          if (i > 0)
                            Divider(
                              indent: 42,
                              endIndent: Sp.md,
                              height: 1,
                              color: p.separator,
                            ),
                          Tooltip(
                            message: context.tr(action.$2),
                            child: InkWell(
                              key: ValueKey('ai-starter-$i'),
                              onTap: () => onPick(context.tr(action.$2)),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: Sp.md,
                                  vertical: 14,
                                ),
                                child: Row(
                                  spacing: Sp.md,
                                  children: [
                                    Icon(
                                      action.$3,
                                      size: 17,
                                      color: p.accentText,
                                    ),
                                    Expanded(
                                      child: Text(
                                        context.tr(action.$1),
                                        style: TextStyle(
                                          color: p.text,
                                          fontWeight: FontWeight.w500,
                                          fontSize: Fs.body,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      LucideIcons.arrowDownRight,
                                      size: 15,
                                      color: p.textFaint,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
