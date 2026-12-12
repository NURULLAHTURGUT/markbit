// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/kit/modal.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/button.dart';
import '../../../core/widgets/kit/spinner.dart';
import '../../../core/widgets/kit/toggles.dart';
import '../../../data/mcp/mcp_catalogue.dart';
import '../../../data/mcp/mcp_connectors.dart';
import 'connection_catalog.dart';
import 'mcp_brand.dart';
import 'mcp_detail.dart';
import 'mcp_strings.dart';

class McpTab extends ConsumerWidget {
  const McpTab({super.key, this.search = ''});
  final String search;

  void _open(BuildContext context, McpServer? server) {
    showAppDialog<void>(
      context: context,
      builder: (_) => McpDetail(server: server),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(mcpProvider);
    final settings = state.value;
    final connections =
        settings?.connections ?? const <String, McpConnection>{};
    final sections = <String, List<ConnectionEntry>>{};
    for (final server in mcpCatalogue) {
      sections
          .putIfAbsent(mcpText(context, server.category), () => [])
          .add(
            ConnectionEntry(
              brand: mcpBrand(server.brand),
              title: server.name,
              description: mcpText(context, server.description),
              connected: connections[server.id]?.failed == false,
              status: connections[server.id]?.failed == true
                  ? 'Needs attention'
                  : null,
              action: connections.containsKey(server.id) ? 'Manage' : 'Connect',
              open: () => _open(context, server),
            ),
          );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xl,
      children: [
        ConnectionHeader(
          mcpText(context, 'Connectors'),
          mcpText(
            context,
            'Let the AI assistant use tools from your connected services.',
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: palette.bgSecondary,
            border: Border.all(color: palette.border),
            borderRadius: BorderRadius.circular(Rad.lg),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Sp.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Sp.sm,
              children: [
                Text(
                  context.tr('Connected'),
                  style: TextStyle(
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
                if (state.isLoading)
                  const AppSpinner(size: 16)
                else if (state.hasError)
                  Row(
                    spacing: Sp.sm,
                    children: [
                      Expanded(
                        child: Text(
                          mcpText(
                            context,
                            'Could not load connector settings.',
                          ),
                        ),
                      ),
                      AppButton.secondary(
                        label: context.tr('Retry'),
                        onPressed: () => ref.invalidate(mcpProvider),
                      ),
                    ],
                  )
                else if (connections.isEmpty)
                  Text(
                    mcpText(context, 'No connectors yet'),
                    style: TextStyle(
                      color: palette.textMuted,
                      fontSize: Fs.small,
                    ),
                  )
                else
                  Wrap(
                    spacing: Sp.sm,
                    runSpacing: Sp.sm,
                    children: [
                      for (final connection in connections.values)
                        AppButton(
                          variant: AppButtonVariant.secondary,
                          onPressed: () => _open(context, connection.server),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: Sp.xs,
                            children: [
                              BrandLogo(
                                mcpBrand(connection.server.brand),
                                16,
                                tile: false,
                              ),
                              Flexible(
                                child: Text(
                                  connection.server.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Icon(
                                connection.failed
                                    ? LucideIcons.circleAlert
                                    : LucideIcons.circleCheck,
                                size: 13,
                                color: connection.failed
                                    ? palette.danger
                                    : palette.successFg,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                Divider(height: Sp.md, color: palette.border),
                Row(
                  spacing: Sp.md,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: Sp.xs,
                        children: [
                          Text(
                            mcpText(context, 'Auto-run read-only tools'),
                            style: TextStyle(
                              fontSize: Fs.small,
                              fontWeight: FontWeight.w600,
                              color: palette.text,
                            ),
                          ),
                          Text(
                            mcpText(
                              context,
                              'Applies to tools the connector marks as read-only.',
                            ),
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: Fs.caption,
                            ),
                          ),
                        ],
                      ),
                    ),
                    AppSwitch(
                      value: settings?.autoReadOnly ?? false,
                      semanticLabel: mcpText(
                        context,
                        'Auto-run read-only tools',
                      ),
                      onChanged: settings == null
                          ? null
                          : (value) async {
                              try {
                                await ref
                                    .read(mcpProvider.notifier)
                                    .autoReadOnly(value);
                              } catch (_) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      mcpText(
                                        context,
                                        'Could not save connector settings.',
                                      ),
                                    ),
                                  ),
                                );
                              }
                            },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        ConnectionCard(
          ConnectionEntry(
            brand: Brand.mcp,
            title: mcpText(context, 'Add custom connector'),
            description: mcpText(
              context,
              'Use your own Streamable HTTP server',
            ),
            action: 'Add',
            open: () => _open(context, null),
          ),
        ),
        ConnectionCatalog(
          key: ValueKey(search),
          initialQuery: search,
          sections: sections,
          previewCount: 4,
        ),
      ],
    );
  }
}
