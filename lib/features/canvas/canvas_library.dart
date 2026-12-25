// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/brand_logo.dart';
import 'canvas_model.dart';
import 'canvas_painters.dart';
import '../../core/widgets/kit/text_menu.dart';

const canvasIcons = <String, IconData>{
  'browser': LucideIcons.panelsTopLeft,
  'mobile': LucideIcons.smartphone,
  'user': LucideIcons.user,
  'server': LucideIcons.server,
  'api': LucideIcons.network,
  'service': LucideIcons.box,
  'balancer': LucideIcons.workflow,
  'database': LucideIcons.database,
  'cache': LucideIcons.zap,
  'queue': LucideIcons.listOrdered,
  'storage': LucideIcons.archive,
  'cloud': LucideIcons.cloud,
  'function': LucideIcons.code,
  'container': LucideIcons.container,
  'worker': LucideIcons.clock,
  'auth': LucideIcons.shieldCheck,
  'search': LucideIcons.search,
  'analytics': LucideIcons.chartNoAxesColumn,
  'mail': LucideIcons.mail,
  'webhook': LucideIcons.webhook,
  'thirdParty': LucideIcons.plug,
  'branch': LucideIcons.gitBranch,
  'checks': LucideIcons.listChecks,
  'terminal': LucideIcons.terminal,
  'rocket': LucideIcons.rocket,
  'key': LucideIcons.keyRound,
  'link': LucideIcons.link2,
  'note': LucideIcons.fileText,
  'check': LucideIcons.check,
  'circle': LucideIcons.circle,
};

const canvasKindIcons = <CanvasKind, IconData>{
  CanvasKind.rectangle: LucideIcons.square,
  CanvasKind.ellipse: LucideIcons.circle,
  CanvasKind.diamond: LucideIcons.diamond,
  CanvasKind.card: LucideIcons.idCard,
  CanvasKind.noteCard: LucideIcons.fileText,
  CanvasKind.sticky: LucideIcons.stickyNote,
  CanvasKind.text: LucideIcons.type,
  CanvasKind.line: LucideIcons.minus,
  CanvasKind.pen: LucideIcons.pen,
  CanvasKind.section: LucideIcons.frame,
  CanvasKind.table: LucideIcons.table2,
  CanvasKind.image: LucideIcons.image,
  CanvasKind.rounded: LucideIcons.square,
  CanvasKind.pill: LucideIcons.rectangleHorizontal,
  CanvasKind.cylinder: LucideIcons.database,
  CanvasKind.document: LucideIcons.fileText,
  CanvasKind.cloud: LucideIcons.cloud,
  CanvasKind.hexagon: LucideIcons.hexagon,
  CanvasKind.parallelogram: LucideIcons.layers2,
  CanvasKind.subprocess: LucideIcons.panelsLeftBottom,
};

/// What stands for a kind in lists: the outline of a shape, or an icon.
Widget canvasKindGlyph(
  CanvasKind kind, {
  required double size,
  required Color color,
}) => kind.isLabelled && kind != CanvasKind.text && kind != CanvasKind.sticky
    ? CanvasShapeGlyph(kind, width: size, color: color)
    : Icon(canvasKindIcons[kind] ?? LucideIcons.box, size: size, color: color);

Brand? canvasBrand(String icon) => icon.startsWith('brand:')
    ? Brand.values.where((b) => b.asset == icon.substring(6)).firstOrNull
    : null;

class CanvasLibraryItem {
  const CanvasLibraryItem(
    this.label,
    this.kind, [
    this.icon = '',
    this.tone = CanvasTone.neutral,
  ]);
  final String label, icon;
  final CanvasKind kind;
  final CanvasTone tone;

  Widget glyph(BuildContext context, [double size = 17]) {
    final brand = canvasBrand(icon);
    final color = context.palette.textMuted;
    if (brand != null) return BrandLogo(brand, size, tile: false);
    final own = canvasIcons[icon];
    return own == null
        ? canvasKindGlyph(kind, size: size, color: color)
        : Icon(own, size: size, color: color);
  }
}

const canvasSystemItems = [
  CanvasLibraryItem(
    'Client / Browser',
    CanvasKind.card,
    'browser',
    CanvasTone.blue,
  ),
  CanvasLibraryItem('Mobile app', CanvasKind.card, 'mobile', CanvasTone.blue),
  CanvasLibraryItem('User', CanvasKind.card, 'user'),
  CanvasLibraryItem('Web server', CanvasKind.card, 'server'),
  CanvasLibraryItem('API gateway', CanvasKind.card, 'api', CanvasTone.violet),
  CanvasLibraryItem(
    'Microservice',
    CanvasKind.card,
    'service',
    CanvasTone.violet,
  ),
  CanvasLibraryItem(
    'Load balancer',
    CanvasKind.card,
    'balancer',
    CanvasTone.blue,
  ),
  CanvasLibraryItem('Database', CanvasKind.card, 'database', CanvasTone.green),
  CanvasLibraryItem('Cache', CanvasKind.card, 'cache', CanvasTone.amber),
  CanvasLibraryItem(
    'Queue / Stream',
    CanvasKind.card,
    'queue',
    CanvasTone.amber,
  ),
  CanvasLibraryItem(
    'Object storage',
    CanvasKind.card,
    'storage',
    CanvasTone.green,
  ),
  CanvasLibraryItem('CDN', CanvasKind.card, 'cloud', CanvasTone.blue),
  CanvasLibraryItem(
    'Serverless function',
    CanvasKind.card,
    'function',
    CanvasTone.violet,
  ),
  CanvasLibraryItem('Container', CanvasKind.card, 'container'),
  CanvasLibraryItem('Worker / Cron', CanvasKind.card, 'worker'),
  CanvasLibraryItem(
    'Authentication',
    CanvasKind.card,
    'auth',
    CanvasTone.green,
  ),
  CanvasLibraryItem('Search', CanvasKind.card, 'search'),
  CanvasLibraryItem('Analytics', CanvasKind.card, 'analytics', CanvasTone.pink),
  CanvasLibraryItem('Notification', CanvasKind.card, 'mail', CanvasTone.pink),
  CanvasLibraryItem('Webhook', CanvasKind.card, 'webhook', CanvasTone.violet),
  CanvasLibraryItem('Third-party service', CanvasKind.card, 'thirdParty'),
];

class CanvasLibrary extends StatefulWidget {
  const CanvasLibrary({
    super.key,
    required this.onInsert,
    required this.onClose,
  });
  final ValueChanged<CanvasLibraryItem> onInsert;
  final VoidCallback onClose;

  @override
  State<CanvasLibrary> createState() => _CanvasLibraryState();
}

class _CanvasLibraryState extends State<CanvasLibrary> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final groups =
        {
              'Basic': [
                for (final kind in const [
                  CanvasKind.rectangle,
                  CanvasKind.rounded,
                  CanvasKind.ellipse,
                  CanvasKind.diamond,
                  CanvasKind.pill,
                  CanvasKind.cylinder,
                  CanvasKind.document,
                  CanvasKind.cloud,
                  CanvasKind.hexagon,
                ])
                  CanvasLibraryItem(kind.label, kind),
              ],
              'System design': canvasSystemItems,
              'Brands': [
                for (final brand in Brand.values)
                  CanvasLibraryItem(
                    brand.name,
                    CanvasKind.card,
                    'brand:${brand.asset}',
                  ),
              ],
              'Database': const [
                CanvasLibraryItem(
                  'Table',
                  CanvasKind.table,
                  'database',
                  CanvasTone.blue,
                ),
                CanvasLibraryItem(
                  'View',
                  CanvasKind.table,
                  'database',
                  CanvasTone.violet,
                ),
                CanvasLibraryItem(
                  'Enum',
                  CanvasKind.table,
                  'database',
                  CanvasTone.green,
                ),
              ],
              'Flowchart': const [
                CanvasLibraryItem(
                  'Start / End',
                  CanvasKind.pill,
                  '',
                  CanvasTone.green,
                ),
                CanvasLibraryItem('Process', CanvasKind.rectangle),
                CanvasLibraryItem(
                  'Decision',
                  CanvasKind.diamond,
                  '',
                  CanvasTone.amber,
                ),
                CanvasLibraryItem('Input / Output', CanvasKind.parallelogram),
                CanvasLibraryItem('Document', CanvasKind.document),
                CanvasLibraryItem('Sub-process', CanvasKind.subprocess),
              ],
            }.entries
            .map(
              (entry) => MapEntry(
                entry.key,
                entry.value
                    .where(
                      (item) => '${item.label} ${context.tr(item.label)}'
                          .toLowerCase()
                          .contains(query),
                    )
                    .toList(),
              ),
            )
            .where((entry) => entry.value.isNotEmpty);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.xs, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('Library'),
                  style: const TextStyle(
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: context.tr('Close'),
                onPressed: widget.onClose,
                icon: const Icon(LucideIcons.x, size: 15),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Sp.sm,
            vertical: Sp.xs,
          ),
          child: TextField(
            contextMenuBuilder: fieldMenu,
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            decoration: InputDecoration(
              isDense: true,
              hintText: context.tr('Search library'),
              prefixIcon: const Icon(LucideIcons.search, size: 15),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(Sp.sm),
            children: [
              for (final group in groups) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(Sp.xs, Sp.sm, 0, Sp.xs),
                  child: Text(
                    context.tr(group.key),
                    style: TextStyle(
                      color: p.textFaint,
                      fontSize: Fs.micro,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final item in group.value)
                  Draggable<CanvasLibraryItem>(
                    data: item,
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    feedback: Material(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(Rad.md),
                      child: Padding(
                        padding: const EdgeInsets.all(Sp.md),
                        child: item.glyph(context, 22),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Rad.md),
                      onTap: () => widget.onInsert(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Sp.sm,
                          vertical: Sp.sm,
                        ),
                        child: Row(
                          children: [
                            item.glyph(context),
                            const SizedBox(width: Sp.sm),
                            Expanded(
                              child: Text(
                                context.tr(item.label),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: Fs.caption),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
              if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Sp.sm),
                  child: Text(context.tr('No results')),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
