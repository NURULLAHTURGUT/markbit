import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/util/time_ago.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/button.dart';
import '../../../core/widgets/kit/toggles.dart';
import '../../../data/mcp/mcp_client.dart';
import '../../../data/mcp/mcp_connectors.dart';
import 'mcp_brand.dart';
import 'mcp_strings.dart';
import '../../../core/widgets/kit/text_menu.dart';

class McpDetail extends ConsumerStatefulWidget {
  const McpDetail({super.key, this.server});

  final McpServer? server;

  @override
  ConsumerState<McpDetail> createState() => _McpDetailState();
}

class _McpDetailState extends ConsumerState<McpDetail> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  late McpServer? _server = widget.server;
  McpOperation? _operation;
  bool _busy = false;
  bool _browser = false;
  bool _showToken = false;
  bool _reconnecting = false;
  String _filter = '';
  String? _label;
  String? _error;

  @override
  void dispose() {
    _operation?.cancel();
    _token.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _perform(
    Future<void> Function() action, {
    String failure = 'Could not save connector settings.',
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on McpException catch (error) {
      if (mounted && _operation?.cancelled != true) {
        setState(() => _error = error.message);
      }
    } on TimeoutException {
      if (mounted && _operation?.cancelled != true) {
        setState(() => _error = 'The connector did not respond in time.');
      }
    } catch (_) {
      if (mounted && _operation?.cancelled != true) {
        setState(() => _error = failure);
      }
    } finally {
      if (mounted) {
        setState(() {
          _operation = null;
          _busy = false;
          _browser = false;
        });
      }
    }
  }

  Future<void> _connect() => _perform(() async {
    final server = _server ?? McpServer.custom(mcpUrl(_url.text));
    final operation = _operation = McpOperation();
    await ref
        .read(mcpProvider.notifier)
        .connect(
          server,
          bearer: _token.text,
          reconnect: _reconnecting,
          operation: operation,
          openBrowser: (uri) async {
            if (!mounted || operation.cancelled) return false;
            setState(() => _browser = true);
            return launchUrl(uri, mode: LaunchMode.externalApplication);
          },
        );
    if (mounted) {
      _token.clear();
      setState(() {
        _server = server;
        _reconnecting = false;
        _showToken = false;
        _filter = '';
        _label = null;
      });
    }
  }, failure: 'Could not reach the connector.');

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final server = _server;
    final settings = ref.watch(mcpProvider).value;
    final controller = ref.read(mcpProvider.notifier);
    final connection = settings?.connections[server?.id];
    final custom = widget.server == null;
    final description = server?.description ?? '';
    return AppDialog(
      title: server?.name ?? mcpText(context, 'Add custom connector'),
      width: 560,
      bodyPadding: const EdgeInsets.all(Sp.lg),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Sp.md,
        children: [
          Row(
            spacing: Sp.md,
            children: [
              BrandLogo(mcpBrand(server?.brand), 52),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Sp.xs,
                  children: [
                    if (description.isNotEmpty)
                      Text(
                        mcpText(context, description),
                        style: TextStyle(color: p.text, fontSize: Fs.body),
                      ),
                    if (server != null)
                      Text(
                        Uri.parse(server.url).authority,
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: Fs.small,
                        ),
                      )
                    else
                      Text(
                        mcpText(context, 'Use your own Streamable HTTP server'),
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: Fs.small,
                        ),
                      ),
                  ],
                ),
              ),
              if (connection != null)
                Icon(
                  connection.failed
                      ? LucideIcons.circleAlert
                      : LucideIcons.circleCheck,
                  size: 20,
                  color: connection.failed ? p.danger : p.successFg,
                  semanticLabel: context.tr(
                    connection.failed ? 'Needs attention' : 'Connected',
                  ),
                ),
            ],
          ),
          Divider(height: 1, color: p.border),
          if (_browser || _operation != null)
            Text(
              mcpText(
                context,
                _browser
                    ? 'Finish signing in in your browser.'
                    : 'Waiting for connector…',
              ),
              style: TextStyle(color: p.textMuted),
            ),
          if (_error case final error?)
            Text(mcpText(context, error), style: TextStyle(color: p.errorFg)),
          if (connection != null && !_reconnecting) ...[
            Wrap(
              spacing: Sp.sm,
              runSpacing: Sp.sm,
              children: [
                AppButton.secondary(
                  key: const ValueKey('mcp-test'),
                  label: context.tr('Test connection'),
                  leadingIcon: LucideIcons.refreshCw,
                  size: AppButtonSize.small,
                  onPressed: _busy
                      ? null
                      : () => _perform(
                          () => controller.refreshTools(
                            connection,
                            _operation = McpOperation(),
                          ),
                          failure: 'Could not reach the connector.',
                        ),
                ),
                if (!connection.server.isPublic)
                  AppButton.secondary(
                    label: context.tr('Reconnect'),
                    size: AppButtonSize.small,
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _reconnecting = true;
                            _showToken = connection.bearer != null;
                            _error = null;
                          }),
                  ),
              ],
            ),
            if (connection.failed)
              Text(
                context.tr('Needs attention'),
                style: TextStyle(color: p.errorFg, fontSize: Fs.small),
              ),
            if (connection.activity.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                shape: const Border(),
                title: Text(
                  context.tr('Recent activity'),
                  style: TextStyle(
                    color: p.text,
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  timeAgo(connection.activity.first.at),
                  style: TextStyle(fontSize: Fs.caption, color: p.textMuted),
                ),
                children: [
                  for (final e in connection.activity)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Sp.xs),
                      child: Row(
                        spacing: Sp.sm,
                        children: [
                          Icon(
                            e.success
                                ? LucideIcons.circleCheck
                                : LucideIcons.circleAlert,
                            size: 14,
                            color: e.success ? p.successFg : p.errorFg,
                          ),
                          Expanded(
                            child: Text(
                              e.tool ?? context.tr('Test connection'),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: Fs.small,
                                color: p.text,
                              ),
                            ),
                          ),
                          Text(
                            timeAgo(e.at),
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: Fs.caption,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            if (!connection.server.isPublic)
              TextFormField(
                contextMenuBuilder: fieldMenu,
                key: ValueKey(connection.tools),
                initialValue: connection.label,
                onChanged: (value) => _label = value,
                maxLength: 60,
                enabled: !_busy,
                decoration: InputDecoration(
                  counterText: '',
                  labelText: context.tr('Account or workspace label'),
                  suffixIcon: AppIconButton(
                    icon: LucideIcons.check,
                    tooltip: context.tr('Save'),
                    onPressed: () => _perform(
                      () => controller.setLabel(
                        connection,
                        _label ?? connection.label,
                      ),
                    ),
                  ),
                ),
                onFieldSubmitted: (v) =>
                    _perform(() => controller.setLabel(connection, v)),
              ),
            Divider(height: 1, color: p.border),
          ],
          if (connection == null || _reconnecting) ...[
            if (_reconnecting)
              Text(
                context.tr('Reconnecting resets permanent approvals.'),
                style: TextStyle(color: p.textMuted, fontSize: Fs.small),
              ),
            if (custom && server == null)
              TextField(
                contextMenuBuilder: fieldMenu,
                key: const ValueKey('mcp-url'),
                controller: _url,
                enabled: !_busy,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: mcpText(context, 'MCP server URL'),
                  hintText: 'https://example.com/mcp',
                ),
                onSubmitted: (_) {
                  if (!_busy) unawaited(_connect());
                },
              ),
            if (server != null && server.id != 'notion')
              Text(
                mcpText(
                  context,
                  server.isPublic
                      ? 'This connector works without an account.'
                      : 'Sign in through your browser to connect.',
                ),
                style: TextStyle(color: p.textMuted, fontSize: Fs.small),
              ),
            if (server?.id == 'notion')
              Text(
                context.tr(
                  'Use browser sign-in. Only Business and Enterprise workspace owners can create Notion MCP tokens.',
                ),
                style: TextStyle(color: p.textMuted, fontSize: Fs.small),
              ),
            if (custom || _showToken)
              TextField(
                contextMenuBuilder: fieldMenu,
                key: const ValueKey('mcp-token'),
                controller: _token,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: mcpText(
                    context,
                    'Bearer token or API key (optional)',
                  ),
                ),
                onSubmitted: (_) {
                  if (!_busy) unawaited(_connect());
                },
              )
            else if (server?.isPublic != true)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton(
                  variant: AppButtonVariant.ghost,
                  label: mcpText(context, 'Use a personal access token'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _showToken = true),
                ),
              ),
          ],
          if (!_reconnecting)
            Text(
              mcpText(context, 'What it can do'),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: p.text,
                fontSize: Fs.title,
              ),
            ),
          if (connection == null || connection.tools.isEmpty)
            Text(
              mcpText(
                context,
                connection == null
                    ? 'Connect to see available tools.'
                    : 'This connector exposes no tools.',
              ),
              style: TextStyle(color: p.textMuted),
            ),
          if (!_reconnecting &&
              connection != null &&
              connection.tools.length > 7)
            TextField(
              contextMenuBuilder: fieldMenu,
              decoration: InputDecoration(
                prefixIcon: const Icon(LucideIcons.search, size: 16),
                hintText: context.tr('Search'),
              ),
              onChanged: (s) =>
                  setState(() => _filter = s.trim().toLowerCase()),
            ),
          if (!_reconnecting && connection != null)
            for (final tool in connection.tools)
              if (connection.tools.length <= 7 ||
                  tool.name.toLowerCase().contains(_filter) ||
                  tool.description.toLowerCase().contains(_filter))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Sp.xs),
                  child: Row(
                    spacing: Sp.sm,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: Sp.xs,
                          children: [
                            Text(
                              tool.name,
                              style: TextStyle(
                                color: p.text,
                                fontSize: Fs.small,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (tool.description.isNotEmpty)
                              Text(
                                tool.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: Fs.caption,
                                ),
                              ),
                            Text(
                              [
                                if (tool.readOnly)
                                  mcpText(context, 'Read-only')
                                else
                                  context.tr('May make changes'),
                                if (connection.always.contains(tool.name))
                                  mcpText(context, 'Always allowed'),
                              ].join(' · '),
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: Fs.caption,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (connection.always.contains(tool.name))
                        AppButton(
                          variant: AppButtonVariant.ghost,
                          size: AppButtonSize.small,
                          label: mcpText(context, 'Remove always-allow'),
                          onPressed: _busy
                              ? null
                              : () => _perform(
                                  () => controller.resetApproval(
                                    connection.server.id,
                                    tool.name,
                                  ),
                                ),
                        ),
                      AppSwitch(
                        value: !connection.disabled.contains(tool.name),
                        semanticLabel: tool.name,
                        size: AppToggleSize.sm,
                        onChanged: _busy
                            ? null
                            : (enabled) => _perform(
                                () => controller.enable(
                                  connection.server.id,
                                  tool.name,
                                  enabled,
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
        ],
      ),
      actions: [
        if (_operation != null)
          AppButton.secondary(
            label: context.tr('Cancel'),
            onPressed: _operation!.cancel,
          )
        else if (_reconnecting) ...[
          AppButton.secondary(
            label: context.tr('Cancel'),
            onPressed: _busy
                ? null
                : () => setState(() {
                    _reconnecting = false;
                    _showToken = false;
                    _token.clear();
                    _error = null;
                  }),
          ),
          AppButton.primary(
            label: context.tr('Reconnect'),
            onPressed: _busy ? null : _connect,
          ),
        ] else if (connection != null)
          AppButton(
            label: context.tr('Disconnect'),
            variant: AppButtonVariant.danger,
            onPressed: _busy
                ? null
                : () => _perform(
                    () => controller.disconnect(connection.server.id),
                  ),
          )
        else
          AppButton.primary(
            label: context.tr('Connect'),
            leadingIcon: LucideIcons.plug,
            busy: _busy,
            onPressed: settings == null || _busy ? null : _connect,
          ),
      ],
    );
  }
}
