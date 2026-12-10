import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/widgets/brand_logo.dart';
import '../../../data/repository/settings_store.dart';

class AiProviderPreset {
  const AiProviderPreset(
    this.brand,
    this.endpoint,
    this.description, {
    this.keyPage,
    this.downloadPage,
    this.validationModel,
    this.defaultModel,
    this.allowManualModel = false,
    this.editableEndpoint = false,
  });

  final Brand brand;
  final String endpoint;
  final String description;
  final String? keyPage;
  final String? downloadPage;
  final String? validationModel, defaultModel;
  final bool allowManualModel, editableEndpoint;

  String get endpointPreference => 'ai_provider_endpoint_${brand.name}';

  bool get local => downloadPage != null;
}

const popularAiProviderPresets = [
  AiProviderPreset(
    Brand.openAi,
    'https://api.openai.com/v1',
    'Use GPT models from OpenAI.',
    keyPage: 'https://platform.openai.com/api-keys',
  ),
  AiProviderPreset(
    Brand.anthropic,
    'https://api.anthropic.com/v1',
    'Use Claude models from Anthropic.',
    keyPage: 'https://console.anthropic.com/settings/keys',
  ),
  AiProviderPreset(
    Brand.openRouter,
    'https://openrouter.ai/api/v1',
    'Access models from multiple providers with one account.',
    keyPage: 'https://openrouter.ai/settings/keys',
  ),
  AiProviderPreset(
    Brand.groq,
    'https://api.groq.com/openai/v1',
    'Use models hosted on GroqCloud.',
    keyPage: 'https://console.groq.com/keys',
  ),
  AiProviderPreset(
    Brand.gemini,
    'https://generativelanguage.googleapis.com/v1beta/openai',
    'Use Google Gemini models.',
    keyPage: 'https://aistudio.google.com/apikey',
  ),
  AiProviderPreset(
    Brand.deepSeek,
    'https://api.deepseek.com/v1',
    'Use DeepSeek chat and reasoning models.',
    keyPage: 'https://platform.deepseek.com/api_keys',
  ),
  AiProviderPreset(
    Brand.mistral,
    'https://api.mistral.ai/v1',
    'Use models from Mistral AI.',
    keyPage: 'https://console.mistral.ai/api-keys',
  ),
  AiProviderPreset(
    Brand.xAi,
    'https://api.x.ai/v1',
    'Use Grok models from xAI.',
    keyPage: 'https://console.x.ai',
  ),
  AiProviderPreset(
    Brand.together,
    'https://api.together.xyz/v1',
    'Use open models hosted by Together AI.',
    keyPage: 'https://api.together.ai/settings/api-keys',
  ),
  AiProviderPreset(
    Brand.fireworks,
    'https://api.fireworks.ai/inference/v1',
    'Use models hosted by Fireworks AI.',
    keyPage: 'https://fireworks.ai/account/api-keys',
  ),
  AiProviderPreset(
    Brand.nvidia,
    'https://integrate.api.nvidia.com/v1',
    'Use models served by NVIDIA NIM.',
    keyPage: 'https://build.nvidia.com',
    validationModel: 'google/gemma-3-4b-it',
  ),
  AiProviderPreset(
    Brand.ollamaCloud,
    'https://ollama.com/v1',
    'Use models hosted by Ollama Cloud.',
    keyPage: 'https://ollama.com/settings/keys',
    validationModel: 'gpt-oss:20b',
  ),
];

const localAiProviderPresets = [
  AiProviderPreset(
    Brand.ollama,
    'http://localhost:11434/v1',
    'Run Ollama models on your computer.',
    downloadPage: 'https://ollama.com/download',
  ),

  AiProviderPreset(
    Brand.lmStudio,
    'http://localhost:1234/v1',
    'Use models served by LM Studio on your computer.',
    downloadPage: 'https://lmstudio.ai/download',
  ),
];

const customAiProvider = AiProviderPreset(
  Brand.custom,
  '',
  'Connect to your own OpenAI-compatible server.',
);

const moreAiProviderPresets = [
  AiProviderPreset(
    Brand.perplexity,
    'https://api.perplexity.ai',
    'Use Sonar models with web search.',
    keyPage: 'https://www.perplexity.ai/account/api/keys',
    defaultModel: 'sonar',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.cohere,
    'https://api.cohere.ai/compatibility/v1',
    'Use Cohere Command models.',
    keyPage: 'https://dashboard.cohere.com/api-keys',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.cerebras,
    'https://api.cerebras.ai/v1',
    'Use open models hosted by Cerebras.',
    keyPage: 'https://cloud.cerebras.ai/platform',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.sambaNova,
    'https://api.sambanova.ai/v1',
    'Use open models hosted by SambaNova.',
    keyPage: 'https://cloud.sambanova.ai/apis',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.deepInfra,
    'https://api.deepinfra.com/v1/openai',
    'Use models served by DeepInfra.',
    keyPage: 'https://deepinfra.com/dash/api_keys',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.novita,
    'https://api.novita.ai/openai/v1',
    'Use models served by Novita AI.',
    keyPage: 'https://novita.ai/settings/key-management',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.hyperbolic,
    'https://api.hyperbolic.ai/inference/v1',
    'Use open models hosted by Hyperbolic.',
    keyPage: 'https://app.hyperbolic.ai/settings/api-keys',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.huggingFace,
    'https://router.huggingface.co/v1',
    'Use models from Hugging Face Inference Providers.',
    keyPage: 'https://huggingface.co/settings/tokens',
    validationModel: 'Qwen/Qwen4-35B-A3B',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.moonshot,
    'https://api.moonshot.ai/v1',
    'Use Kimi models from Moonshot AI.',
    keyPage: 'https://platform.kimi.ai/console/api-keys',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.qwen,
    'https://dashscope-intl.aliyuncs.com/compatible-mode/v1',
    'Use Qwen through Alibaba Cloud Model Studio.',
    keyPage: 'https://modelstudio.console.alibabacloud.com/',
    defaultModel: 'qwen-plus',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.zhipu,
    'https://api.z.ai/api/paas/v4',
    'Use GLM models from Z.ai.',
    keyPage: 'https://z.ai/manage-apikey/apikey-list',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.miniMax,
    'https://api.minimax.io/v1',
    'Use MiniMax chat models.',
    keyPage:
        'https://platform.minimax.io/user-center/basic-information/interface-key',
    allowManualModel: true,
  ),
  AiProviderPreset(
    Brand.azure,
    '',
    'Use a model deployed to your Azure OpenAI resource.',
    keyPage: 'https://ai.azure.com/',
    editableEndpoint: true,
    allowManualModel: true,
  ),
];

const additionalLocalAiProviderPresets = [
  AiProviderPreset(
    Brand.jan,
    'http://127.0.0.1:1337/v1',
    'Run Jan’s local API server.',
    downloadPage: 'https://docs.jan.ai/desktop/api-server',
    editableEndpoint: true,
  ),
  AiProviderPreset(
    Brand.vllm,
    'http://localhost:8000/v1',
    'Run the vLLM OpenAI-compatible server.',
    downloadPage:
        'https://docs.vllm.ai/en/stable/serving/openai_compatible_server/',
    editableEndpoint: true,
  ),
  AiProviderPreset(
    Brand.llamaCpp,
    'http://localhost:8080/v1',
    'Connect to llama.cpp’s llama-server.',
    downloadPage:
        'https://github.com/ggml-org/llama.cpp/tree/master/tools/server',
    editableEndpoint: true,
  ),
  AiProviderPreset(
    Brand.localAi,
    'http://localhost:8080/v1',
    'Run open models through LocalAI.',
    downloadPage: 'https://localai.io/docs/basics/getting_started/',
    editableEndpoint: true,
  ),
];

const aiProviderSections = {
  'Popular': popularAiProviderPresets,
  'More providers': [...moreAiProviderPresets, customAiProvider],
  'Run locally': [
    ...localAiProviderPresets,
    ...additionalLocalAiProviderPresets,
  ],
};

const aiProviderPresets = [
  ...popularAiProviderPresets,
  ...moreAiProviderPresets,
  ...localAiProviderPresets,
  ...additionalLocalAiProviderPresets,
  customAiProvider,
];

/// The endpoint a provider uses: its saved one for providers with an
/// editable address, the last custom address for "Custom".
String aiProviderEndpoint(
  AiProviderPreset preset,
  SharedPreferences prefs,
  SettingsStore store,
  String currentBaseUrl,
) {
  if (preset != customAiProvider) {
    return preset.editableEndpoint
        ? prefs.getString(preset.endpointPreference) ?? preset.endpoint
        : preset.endpoint;
  }
  final known = aiProviderPresets.any(
    (other) =>
        other != customAiProvider &&
        SettingsStore.endpointKey(
              aiProviderEndpoint(other, prefs, store, currentBaseUrl),
            ) ==
            SettingsStore.endpointKey(currentBaseUrl),
  );
  return known ? store.lastCustomAiEndpoint : currentBaseUrl;
}

/// Whether the user connected [preset] (a key, or a local server set up).
bool aiProviderConnected(
  AiProviderPreset preset,
  SharedPreferences prefs,
  SettingsStore store,
  String currentBaseUrl,
) {
  if (preset.editableEndpoint &&
      prefs.getString(preset.endpointPreference) == null) {
    return false;
  }
  final url = aiProviderEndpoint(preset, prefs, store, currentBaseUrl);
  if (url.isEmpty) return false;
  return store.aiApiKeyFor(url).isNotEmpty ||
      ((preset.local || preset == customAiProvider) &&
          (store.aiConnectionMethodFor(url) != null ||
              store.aiModelFor(url).isNotEmpty));
}

/// Connected providers with their endpoints, the active one first.
List<({AiProviderPreset preset, String endpoint})> connectedAiProviders(
  SharedPreferences prefs,
  SettingsStore store,
  String currentBaseUrl,
) {
  final out = <({AiProviderPreset preset, String endpoint})>[];
  final seen = <String>{};
  for (final preset in aiProviderPresets) {
    if (!aiProviderConnected(preset, prefs, store, currentBaseUrl)) continue;
    final endpoint = aiProviderEndpoint(preset, prefs, store, currentBaseUrl);
    if (seen.add(SettingsStore.endpointKey(endpoint))) {
      out.add((preset: preset, endpoint: endpoint));
    }
  }
  final current = SettingsStore.endpointKey(currentBaseUrl);
  out.sort(
    (a, b) =>
        (SettingsStore.endpointKey(a.endpoint) == current ? 0 : 1) -
        (SettingsStore.endpointKey(b.endpoint) == current ? 0 : 1),
  );
  return out;
}
