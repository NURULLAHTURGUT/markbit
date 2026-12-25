import '../../../core/theme/markbit_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../application/ai_notifier.dart';
import '../../../application/providers.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/button.dart';
import '../../../data/integrations/openrouter_oauth.dart';
import '../../../data/repository/settings_store.dart';
import '../../../domain/ai/ai_client.dart';
import '../../../domain/ai/ai_model.dart';
import 'ai_provider_presets.dart';
import 'connection_detail_dialog.dart';
import '../../../core/widgets/kit/text_menu.dart';

typedef AiConnection = ({String endpoint, List<AiModel> models, String? model});

final openRouterHttpClientProvider = Provider<http.Client Function()>(
  (ref) => http.Client.new,
);

String connectionError(BuildContext context, Object error, String key) {
  if (error is! AiException) {
    return context.tr('Could not connect to the provider.');
  }
  final message = context.tr(error.message);
  return key.isEmpty ? message : message.replaceAll(key, '••••');
}

enum _Method { browser, key, local, custom }

class AiProviderDetail extends ConsumerWidget {
  const AiProviderDetail({
    super.key,
    required this.preset,
    required this.endpoint,
    required this.onConnected,
  });

  final AiProviderPreset preset;
  final String endpoint;
  final ValueChanged<AiConnection> onConnected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final store = ref.read(settingsStoreProvider);
    final currentEndpoint =
        preset == customAiProvider &&
            store.lastCustomAiEndpoint ==
                SettingsStore.endpointKey(settings.aiBaseUrl)
        ? store.lastCustomAiEndpoint
        : endpoint;
    final savedMethod = store.aiConnectionMethodFor(currentEndpoint);
    final hasKey = store.aiApiKeyFor(currentEndpoint).isNotEmpty;
    final methods = <ConnectionMethod>[];

    ConnectionMethod method(
      String title,
      String subtitle,
      IconData icon,
      _Method kind,
      bool connected,
    ) => ConnectionMethod(
      title,
      subtitle,
      icon,
      (_) => _AiMethod(
        preset: preset,
        endpoint: currentEndpoint,
        kind: kind,
        onConnected: onConnected,
      ),
      connected: connected,
    );

    if (preset.brand == Brand.openRouter) {
      methods.add(
        method(
          'Sign in with OpenRouter',
          'Authorize in your browser',
          LucideIcons.logIn,
          _Method.browser,
          hasKey && savedMethod == _Method.browser.name,
        ),
      );
    }
    if (preset.local) {
      methods.add(
        method(
          'On this computer',
          'Use a local server',
          LucideIcons.monitor,
          _Method.local,
          savedMethod != null || store.aiModelFor(currentEndpoint).isNotEmpty,
        ),
      );
    } else if (preset == customAiProvider) {
      methods.add(
        method(
          'Custom endpoint',
          'Enter your server URL and API key',
          LucideIcons.server,
          _Method.custom,
          currentEndpoint.isNotEmpty &&
              (savedMethod != null ||
                  hasKey ||
                  store.aiModelFor(currentEndpoint).isNotEmpty),
        ),
      );
    } else {
      methods.add(
        method(
          'API key',
          'Connect with a provider key',
          LucideIcons.keyRound,
          _Method.key,
          hasKey && savedMethod != _Method.browser.name,
        ),
      );
    }
    return ConnectionDetailDialog(
      brand: preset.brand,
      title: preset == customAiProvider ? 'Custom (OpenAI-compatible)' : null,
      methods: methods,
      initialMethod: methods.length > 1 && methods.last.connected ? 1 : 0,
    );
  }
}

class _AiMethod extends ConsumerStatefulWidget {
  const _AiMethod({
    required this.preset,
    required this.endpoint,
    required this.kind,
    required this.onConnected,
  });

  final AiProviderPreset preset;
  final String endpoint;
  final _Method kind;
  final ValueChanged<AiConnection> onConnected;

  @override
  ConsumerState<_AiMethod> createState() => _AiMethodState();
}

class _AiMethodState extends ConsumerState<_AiMethod> {
  final _form = GlobalKey<FormState>();
  final _formStart = GlobalKey();
  final _url = TextEditingController();
  final _key = TextEditingController();
  final _model = TextEditingController();
  late String _editedEndpoint;
  bool _showKey = false;
  bool _busy = false;
  bool _checking = false;
  String? _message;
  bool _success = false;
  List<AiModel>? _localModels;
  OpenRouterOAuth? _oauth;

  bool get _local => widget.kind == _Method.local;
  bool get _custom => widget.kind == _Method.custom;
  bool get _browser => widget.kind == _Method.browser;
  bool get _editableEndpoint => _custom || widget.preset.editableEndpoint;
  bool get _editableModel => _custom || widget.preset.allowManualModel;
  bool get _azure => widget.preset.brand == Brand.azure;

  @override
  void initState() {
    super.initState();
    final store = ref.read(settingsStoreProvider);
    _url.text = widget.endpoint;
    _editedEndpoint = SettingsStore.endpointKey(widget.endpoint);
    if (widget.kind != _Method.key ||
        store.aiConnectionMethodFor(widget.endpoint) != _Method.browser.name) {
      _key.text = store.aiApiKeyFor(widget.endpoint);
    }
    if (_editableModel && widget.endpoint.isNotEmpty) {
      _model.text = store.aiModelFor(widget.endpoint);
    }
    if (_model.text.isEmpty) _model.text = widget.preset.defaultModel ?? '';
    if (_local) _detect();
  }

  @override
  void dispose() {
    _oauth?.cancel();
    _url.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  AiClient _client(String endpoint, String key, {String model = ''}) =>
      ref.read(aiClientFactoryProvider)(
        ref
            .read(settingsProvider)
            .copyWith(aiBaseUrl: endpoint, aiModel: model),
        key,
      );

  Future<void> _detect() async {
    if (_checking || _validateUrl(_url.text) != null) return;
    setState(() => _checking = true);
    final models = await detectLocalAi(
      _client(_editedEndpoint, _key.text.trim()),
    );
    if (mounted) {
      setState(() {
        _localModels = models;
        _checking = false;
      });
    }
  }

  void _changeUrl(String value) {
    final endpoint = SettingsStore.endpointKey(value);
    if (endpoint == _editedEndpoint) return;
    _editedEndpoint = endpoint;
    final store = ref.read(settingsStoreProvider);
    _key.text = store.aiApiKeyFor(endpoint);
    _model.text = store.aiModelFor(endpoint);
    setState(() {
      _showKey = false;
      _message = null;
      if (_local) _localModels = null;
    });
  }

  void _clearStatus() {
    if (_message != null) setState(() => _message = null);
  }

  String? _validateUrl(String? value) {
    final url = Uri.tryParse(value?.trim() ?? '');
    if (url == null ||
        (url.scheme != 'https' && url.scheme != 'http') ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      return context.tr('Enter a valid HTTP or HTTPS base URL.');
    }
    if (_azure &&
        (url.scheme != 'https' ||
            !url.path
                .replaceFirst(RegExp(r'/+$'), '')
                .endsWith('/openai/v1'))) {
      return context.tr(
        'Enter an HTTPS Azure OpenAI URL ending in /openai/v1.',
      );
    }
    return null;
  }

  Future<void> _openLink(String link) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(link),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      // Keep the action available to retry.
    }
    if (mounted && !opened) {
      setState(() {
        _success = false;
        _message = context.tr('Could not open the browser.');
      });
    }
  }

  Future<String?> _authorize() async {
    final httpClient = ref.read(openRouterHttpClientProvider)();
    final oauth = _oauth = OpenRouterOAuth(httpClient);
    setState(() {});
    try {
      return await oauth.authorize(
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
        successPage: context.tr(
          'Authorization received. You can return to Markbit.',
        ),
        failedPage: context.tr(
          'Authorization could not be completed. Return to Markbit.',
        ),
      );
    } finally {
      _oauth = null;
      httpClient.close();
    }
  }

  Future<List<AiModel>> _models(
    String url,
    String key,
    String? model, {
    required bool newAuthorization,
  }) async {
    if (widget.preset.brand == Brand.openRouter && !newAuthorization) {
      final client = ref.read(openRouterHttpClientProvider)();
      try {
        await checkOpenRouterKey(client, key);
      } finally {
        client.close();
      }
    }
    if (!mounted) return [];
    if (model != null && widget.preset.allowManualModel) {
      await _client(url, key, model: model).verifyChat();
      return [AiModel(id: model)];
    }
    final List<AiModel> models;
    try {
      models = await _client(url, key).models();
    } on AiException {
      if (!_custom || model == null) rethrow;
      await _client(url, key, model: model).streamChat(const [
        ChatMessage(ChatRole.user, 'Reply with the single word: OK'),
      ]).first;
      return [];
    }
    final validationModel = widget.preset.validationModel;
    if (validationModel == null || !mounted) return models;
    await _client(url, key, model: validationModel).verifyChat();
    return [
      for (final model in models.where((m) => m.id == validationModel)) model,
      for (final model in models.where((m) => m.id != validationModel)) model,
    ];
  }

  Future<void> _connect() async {
    if (_busy || _checking) return;
    if (_form.currentState?.validate() == false) {
      await Scrollable.ensureVisible(
        _formStart.currentContext!,
        duration: Motion.normal,
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final store = ref.read(settingsStoreProvider);
    final prefs = ref.read(sharedPrefsProvider);
    final url = _editableEndpoint
        ? SettingsStore.endpointKey(_url.text)
        : widget.endpoint;
    final manualModel = _editableModel && _model.text.trim().isNotEmpty
        ? _model.text.trim()
        : null;
    final savedMethod = store.aiConnectionMethodFor(url);
    var key = _browser && savedMethod == _Method.browser.name
        ? store.aiApiKeyFor(url)
        : _browser
        ? ''
        : _key.text.trim();
    final newAuthorization = _browser && key.isEmpty;
    try {
      if (newAuthorization) {
        final authorizedKey = await _authorize();
        if (!mounted || authorizedKey == null) return;
        key = authorizedKey;
      }
      final models = _local
          ? await detectLocalAi(_client(url, key))
          : await _models(
              url,
              key,
              manualModel,
              newAuthorization: newAuthorization,
            );
      if (!mounted) return;
      if (models == null) {
        setState(() => _localModels = null);
        return;
      }
      if (!_local || _editableEndpoint || key.isNotEmpty) {
        await store.setAiApiKey(key, baseUrl: url);
      }
      await store.setAiConnectionMethod(url, widget.kind.name);
      if (_custom) await store.setLastCustomAiEndpoint(url);
      if (widget.preset.editableEndpoint &&
          !await prefs.setString(widget.preset.endpointPreference, url)) {
        throw StateError('Could not save the provider endpoint');
      }
      if (!mounted) return;
      widget.onConnected((endpoint: url, models: models, model: manualModel));
      setState(() {
        _success = true;
        _message = context.tr('Provider connected.');
        if (_local) _localModels = models;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _success = false;
          _message = connectionError(context, error, key);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect(String endpoint) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final store = ref.read(settingsStoreProvider);
    try {
      await store.setAiApiKey('', baseUrl: endpoint);
      await store.clearAiConnectionMethod(endpoint);
      if (!mounted) return;
      _key.clear();
      ref.read(settingsProvider.notifier).update((s) => s.copyWith());
      ref.invalidate(aiModelsProvider);
      setState(() {
        _success = true;
        _message = context.tr('Provider disconnected.');
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _success = false;
          _message = connectionError(context, error, _key.text);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final brand = widget.preset.brand;
    final keyPage = widget.preset.keyPage;
    final downloadPage = widget.preset.downloadPage;
    final endpoint = _editableEndpoint ? _editedEndpoint : widget.endpoint;
    final store = ref.read(settingsStoreProvider);
    final savedMethod = store.aiConnectionMethodFor(endpoint);
    final canDisconnect =
        !_local &&
        store.aiApiKeyFor(endpoint).isNotEmpty &&
        (_custom || _browser == (savedMethod == _Method.browser.name));
    final useExistingAuthorization = _browser && canDisconnect;
    return ConnectionMethodPane(
      brand: brand,
      mockIcon: MarkbitIcons.ai,
      description: _browser
          ? 'Open OpenRouter in your browser to authorize Markbit.'
          : widget.preset.description,
      capabilities: const ['Use this provider in the Markbit assistant.'],
      form: [
        if (_local && _editableEndpoint)
          Column(
            spacing: Sp.sm,
            children: [
              TextField(
                contextMenuBuilder: fieldMenu,
                controller: _url,
                enabled: !_busy && !_checking,
                onChanged: _changeUrl,
                decoration: InputDecoration(
                  labelText: context.tr('API base URL'),
                ),
              ),
              TextField(
                contextMenuBuilder: fieldMenu,
                controller: _key,
                enabled: !_busy && !_checking,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                onChanged: (_) => setState(() => _localModels = null),
                decoration: InputDecoration(
                  labelText: context.tr('API key (optional)'),
                ),
              ),
            ],
          ),
        if (_local)
          Wrap(
            spacing: Sp.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _checking
                    ? context.tr('Checking local server…')
                    : _localModels == null
                    ? context.tr('Not running')
                    : context.tr('Running · {count} models', {
                        'count': _localModels!.length,
                      }),
                style: TextStyle(
                  color: _localModels != null ? p.successFg : p.textMuted,
                  fontSize: Fs.small,
                ),
              ),
              if (!_checking)
                AppButton.secondary(
                  label: context.tr('Check again'),
                  leadingIcon: LucideIcons.refreshCw,
                  size: AppButtonSize.small,
                  onPressed: _busy ? null : _detect,
                ),
              if (downloadPage != null)
                AppButton(
                  variant: AppButtonVariant.link,
                  label: context.tr('Download {provider}', {
                    'provider': brand.name,
                  }),
                  trailingIcon: LucideIcons.externalLink,
                  onPressed: () => _openLink(downloadPage),
                ),
            ],
          ),
        if (_browser && _oauth != null)
          Text(
            context.tr('Waiting for browser…'),
            style: TextStyle(color: p.textMuted),
          ),
        if (!_browser && !_local)
          KeyedSubtree(
            key: _formStart,
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Sp.sm,
                children: [
                  if (_editableEndpoint)
                    TextFormField(
                      contextMenuBuilder: fieldMenu,
                      controller: _url,
                      enabled: !_busy,
                      keyboardType: TextInputType.url,
                      onChanged: _changeUrl,
                      decoration: InputDecoration(
                        labelText: context.tr('API base URL'),
                        hintText: _azure
                            ? 'https://resource.openai.azure.com/openai/v1'
                            : null,
                      ),
                      validator: _validateUrl,
                    ),
                  if (keyPage != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AppButton.secondary(
                        label: context.tr('Get API key'),
                        trailingIcon: LucideIcons.externalLink,
                        onPressed: () => _openLink(keyPage),
                      ),
                    ),
                  TextFormField(
                    contextMenuBuilder: fieldMenu,
                    key: const ValueKey('provider-api-key'),
                    controller: _key,
                    enabled: !_busy,
                    obscureText: !_showKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => _clearStatus(),
                    validator: (value) =>
                        !_custom && (value?.trim().isEmpty ?? true)
                        ? context.tr('Enter an API key.')
                        : null,
                    onFieldSubmitted: (_) => _connect(),
                    decoration: InputDecoration(
                      labelText: context.tr(
                        _custom ? 'API key (optional)' : 'API key',
                      ),
                      suffixIcon: IconButton(
                        mouseCursor: SystemMouseCursors.click,
                        tooltip: context.tr(_showKey ? 'Hide key' : 'Show key'),
                        onPressed: () => setState(() => _showKey = !_showKey),
                        icon: Icon(
                          _showKey ? LucideIcons.eyeOff : LucideIcons.eye,
                          size: Density.icon,
                        ),
                      ),
                    ),
                  ),
                  if (_editableModel)
                    TextFormField(
                      contextMenuBuilder: fieldMenu,
                      controller: _model,
                      enabled: !_busy,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          _azure ? 'Deployment name' : 'Model ID (optional)',
                        ),
                      ),
                      validator: (value) =>
                          _azure && (value?.trim().isEmpty ?? true)
                          ? context.tr('Enter the Azure deployment name.')
                          : null,
                    ),
                ],
              ),
            ),
          ),
        if (canDisconnect)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton.secondary(
              size: AppButtonSize.small,
              label: context.tr('Disconnect'),
              onPressed: _busy ? null : () => _disconnect(endpoint),
            ),
          ),
      ],
      action: Row(
        spacing: Sp.sm,
        children: [
          Expanded(
            child: _message == null
                ? const SizedBox.shrink()
                : Text(
                    _message!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: Fs.caption,
                      color: _success ? p.successFg : p.danger,
                    ),
                  ),
          ),
          if (_browser && _oauth != null)
            AppButton.secondary(
              label: context.tr('Cancel'),
              onPressed: _oauth!.cancel,
            )
          else
            AppButton.primary(
              label: context.tr(
                _local || useExistingAuthorization
                    ? 'Use'
                    : _browser
                    ? 'Sign in with OpenRouter'
                    : 'Connect',
              ),
              leadingIcon: _browser && !useExistingAuthorization
                  ? LucideIcons.logIn
                  : null,
              busy: _busy,
              onPressed: _checking || (_local && _localModels == null)
                  ? null
                  : _connect,
            ),
        ],
      ),
    );
  }
}
