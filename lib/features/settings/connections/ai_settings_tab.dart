import '../../../core/theme/markbit_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../application/ai_notifier.dart';
import '../../../application/persistence_coordinator.dart';
import '../../../application/providers.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_dialog.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/button.dart';
import '../../../core/widgets/kit/modal.dart';
import '../../../data/repository/settings_store.dart';
import '../../../domain/ai/ai_client.dart';
import '../settings_section.dart';
import 'ai_provider_detail.dart';
import 'ai_provider_presets.dart';
import 'connection_catalog.dart';
import '../../../core/widgets/kit/text_menu.dart';

class AiSettingsTab extends ConsumerStatefulWidget {
  const AiSettingsTab({super.key});

  @override
  ConsumerState<AiSettingsTab> createState() => _AiSettingsTabState();
}

class _AiSettingsTabState extends ConsumerState<AiSettingsTab> {
  final _model = TextEditingController();
  final _prompt = TextEditingController();
  bool _testing = false;
  bool _loadingModels = false;
  String? _testResult;
  bool _testOk = false;
  String _endpoint = '';

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _endpoint = settings.aiBaseUrl;
    _model.text = settings.aiModel;
    _prompt.text = settings.aiSystemPrompt;
  }

  @override
  void dispose() {
    _model.dispose();
    _prompt.dispose();
    super.dispose();
  }

  String _providerEndpoint(AiProviderPreset preset) => aiProviderEndpoint(
    preset,
    ref.read(sharedPrefsProvider),
    ref.read(settingsStoreProvider),
    ref.read(settingsProvider).aiBaseUrl,
  );

  bool _configured(AiProviderPreset preset) => aiProviderConnected(
    preset,
    ref.read(sharedPrefsProvider),
    ref.read(settingsStoreProvider),
    ref.read(settingsProvider).aiBaseUrl,
  );

  void _open(AiProviderPreset preset) {
    final endpoint = _providerEndpoint(preset);
    showAppDialog<void>(
      context: context,
      builder: (_) => AiProviderDetail(
        preset: preset,
        endpoint: endpoint,
        onConnected: _activate,
      ),
    );
  }

  void _activate(AiConnection connection) {
    if (!mounted) return;
    final store = ref.read(settingsStoreProvider);
    final previous = ref.read(settingsProvider);
    final url = connection.endpoint;
    final models = connection.models;
    final saved =
        SettingsStore.endpointKey(url) ==
            SettingsStore.endpointKey(previous.aiBaseUrl)
        ? previous.aiModel
        : store.aiModelFor(url);
    final model =
        connection.model ??
        (saved.isNotEmpty ? saved : models.firstOrNull?.id ?? '');
    _endpoint = url;
    _model.text = model;
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(aiBaseUrl: url, aiModel: model));
    ref
        .read(persistenceProvider)
        .write('ai-model:$url', () => store.setAiModelFor(url, model));
    ref.invalidate(aiModelsProvider);
    setState(() => _testResult = null);
  }

  Future<void> _chooseModel() async {
    final url = _endpoint;
    setState(() => _loadingModels = true);
    try {
      final models = await ref.refresh(aiModelsProvider.future);
      if (!mounted || _endpoint != url) return;
      var query = '';
      final chosen = await showAppDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AppDialog(
            icon: MarkbitIcons.ai,
            title: context.tr('Choose model'),
            width: 480,
            height: 540,
            scrollable: false,
            bodyPadding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  contextMenuBuilder: fieldMenu,
                  autofocus: true,
                  onChanged: (v) => update(() => query = v.toLowerCase()),
                  decoration: InputDecoration(
                    hintText: context.tr('Search models'),
                    prefixIcon: Icon(
                      LucideIcons.search,
                      size: 18,
                      color: context.palette.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: Sp.sm),
                Expanded(
                  child: ListView(
                    children: [
                      for (final m in models.where(
                        (m) =>
                            '${m.id} ${m.name}'.toLowerCase().contains(query),
                      ))
                        DialogListItem(
                          title: Text(m.name),
                          subtitle: Text(m.id),
                          selected: m.id == _model.text,
                          onTap: () => Navigator.pop(context, m.id),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            actions: const [DialogCancelButton()],
          ),
        ),
      );
      if (chosen != null && mounted && _endpoint == url) {
        _model.text = chosen;
        _saveModel(chosen);
      }
    } catch (e) {
      if (mounted && _endpoint == url) {
        setState(() {
          _testOk = false;
          _testResult = context.tr(
            'Could not load models. You can enter a model ID below.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  void _saveModel(String value) {
    final store = ref.read(settingsStoreProvider);
    final url = _endpoint;
    final model = value.trim();
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(aiModel: model));
    ref
        .read(persistenceProvider)
        .write('ai-model:$url', () => store.setAiModelFor(url, model));
  }

  Future<void> _test() async {
    final url = _endpoint;
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final settings = ref.read(settingsProvider);
    final key = ref.read(settingsStoreProvider).aiApiKeyFor(settings.aiBaseUrl);
    final client = ref.read(aiClientFactoryProvider)(settings, key);
    try {
      final buf = StringBuffer();
      await for (final delta in client.streamChat(const [
        ChatMessage(ChatRole.user, 'Reply with the single word: OK'),
      ])) {
        buf.write(delta);
        if (buf.length > 40) break;
      }
      if (!mounted || _endpoint != url) return;
      _testOk = true;
      _testResult = context.tr('Connected. Model replied: {reply}', {
        'reply': buf.toString().trim(),
      });
    } catch (error) {
      if (!mounted || _endpoint != url) return;
      _testOk = false;
      _testResult = connectionError(context, error, key);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final settings = ref.watch(settingsProvider);
    final configured = aiProviderPresets.where(_configured);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xl,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Sp.sm,
          children: [
            Text(
              context.tr('Connected'),
              style: TextStyle(
                color: p.text,
                fontSize: Fs.title - 1,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (configured.isEmpty)
              Text(
                context.tr('No providers connected yet.'),
                style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
              ),
            if (configured.isNotEmpty)
              Wrap(
                spacing: Sp.sm,
                runSpacing: Sp.sm,
                children: [
                  for (final preset in configured)
                    AppButton.secondary(
                      onPressed: () => _open(preset),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: Sp.xs,
                        children: [
                          BrandLogo(preset.brand, 22),
                          Icon(
                            LucideIcons.circleCheck,
                            size: Density.iconSm,
                            color: p.successFg,
                          ),
                          Text(preset.brand.name),
                          if (SettingsStore.endpointKey(
                                _providerEndpoint(preset),
                              ) ==
                              SettingsStore.endpointKey(settings.aiBaseUrl))
                            Text(
                              context.tr('Active'),
                              style: TextStyle(
                                color: p.accentText,
                                fontSize: Fs.caption,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
        ConnectionCatalog(
          sections: {
            for (final section in aiProviderSections.entries)
              section.key: [
                for (final preset in section.value)
                  ConnectionEntry(
                    brand: preset.brand,
                    title: preset == customAiProvider
                        ? 'Custom (OpenAI-compatible)'
                        : null,
                    description: preset.description,
                    connected: _configured(preset),
                    open: () => _open(preset),
                  ),
              ],
          },
        ),
        SettingsGroup(
          context.tr('Assistant settings'),
          children: [
            SettingsRow(
              context.tr('Model'),
              below: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: Sp.sm,
                children: [
                  TextField(
                    contextMenuBuilder: fieldMenu,
                    controller: _model,
                    onChanged: _saveModel,
                    decoration: InputDecoration(
                      hintText: context.tr(
                        'Choose a current model or enter its ID',
                      ),
                    ),
                  ),
                  AppButton.secondary(
                    onPressed: _loadingModels ? null : _chooseModel,
                    leadingIcon: LucideIcons.refreshCw,
                    label: context.tr(
                      _loadingModels
                          ? 'Loading models...'
                          : 'Fetch current models',
                    ),
                  ),
                ],
              ),
            ),
            SettingsRow(
              context.tr('Behaviour'),
              description: context.tr('System prompt'),
              below: TextField(
                contextMenuBuilder: fieldMenu,
                controller: _prompt,
                minLines: 3,
                maxLines: 6,
                onChanged: (v) => ref
                    .read(settingsProvider.notifier)
                    .update((s) => s.copyWith(aiSystemPrompt: v)),
              ),
            ),
            SettingsRow(
              context.tr('Connection'),
              trailing: AppButton.primary(
                label: context.tr('Test connection'),
                leadingIcon: LucideIcons.zap,
                busy: _testing,
                onPressed: _test,
              ),
              below: _testResult == null
                  ? null
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: Sp.sm,
                      children: [
                        Icon(
                          _testOk
                              ? LucideIcons.circleCheck
                              : LucideIcons.circleAlert,
                          size: Density.icon,
                          color: _testOk ? p.successFg : p.danger,
                        ),
                        Expanded(
                          child: SelectableText(
                            contextMenuBuilder: fieldMenu,
                            _testResult!,
                            style: const TextStyle(fontSize: Fs.small),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ],
    );
  }
}
