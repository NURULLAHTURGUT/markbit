import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/button.dart';
import '../../../core/widgets/kit/toggles.dart';
import '../../../data/mcp/mcp_client.dart';
import '../../../data/mcp/mcp_connectors.dart';
import 'mcp_brand.dart';
import 'mcp_strings.dart';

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
          operation: operation,
          openBrowser: (uri) async {
            if (!mounted || operation.cancelled) return false;
            setState(() => _browser = true);
            return launchUrl(uri, mode: LaunchMode.externalApplication);
          },
        );
    if (mounted) {
      _token.clear();
      setState(() => _server = server);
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
                  LucideIcons.circleCheck,
                  size: 20,
                  color: p.successFg,
                  semanticLabel: context.tr('Connected'),
                ),
            ],
          ),
          Divider(height: 1, color: p.border),
          if (connection == null) ...[
            if (custom && server == null)
              TextField(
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
            if (server != null)
              Text(
                mcpText(
                  context,
                  server.isPublic
                      ? 'This connector works without an account.'
                      : 'Sign in through your browser to connect.',
                ),
                style: TextStyle(color: p.textMuted, fontSize: Fs.small),
              ),
            if (custom || _showToken)
              TextField(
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
          if (connection != null)
            for (final tool in connection.tools)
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
                          if (tool.readOnly ||
                              connection.always.contains(tool.name))
                            Text(
                              [
                                if (tool.readOnly)
                                  mcpText(context, 'Read-only'),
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
          if (_browser || (_busy && connection == null))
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
        ],
      ),
      actions: [
        if (_operation != null)
          AppButton.secondary(
            label: context.tr('Cancel'),
            onPressed: _operation!.cancel,
          )
        else if (connection != null)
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
