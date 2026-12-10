// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_palette.dart';
import '../theme/tokens.dart';

enum Brand {
  openAi('OpenAI', 'openai', monochrome: true),
  anthropic('Anthropic', 'anthropic'),
  openRouter('OpenRouter', 'openrouter', monochrome: true),
  groq('Groq', 'groq', tint: Color(0xfff55036)),
  gemini('Gemini', 'googlegemini'),
  deepSeek('DeepSeek', 'deepseek'),
  mistral('Mistral', 'mistralai'),
  xAi('xAI', 'x', monochrome: true),
  together('Together AI', 'together'),
  fireworks('Fireworks', 'fireworks'),
  nvidia('NVIDIA NIM', 'nvidia'),
  ollama('Ollama', 'ollama', monochrome: true),
  ollamaCloud('Ollama Cloud', 'ollama', monochrome: true),
  lmStudio('LM Studio', 'lmstudio', tint: Color(0xffa78bfa)),
  custom('Custom', 'custom', monochrome: true),
  googleCalendar('Google Calendar', 'googlecalendar'),
  iCloud('Apple iCloud Calendar', 'apple', monochrome: true),
  outlook('Outlook Calendar', 'outlook'),
  calendar('Any calendar', 'calendar', monochrome: true),
  calendarFile('Calendar file', 'calendar-file', monochrome: true),
  calDav('CalDAV', 'caldav', monochrome: true),
  folder('Local folder', 'folder', monochrome: true),
  icloudDrive('iCloud Drive', 'icloud-drive'),
  oneDrive('OneDrive', 'onedrive'),
  googleDrive('Google Drive', 'google-drive'),
  dropbox('Dropbox', 'dropbox'),
  notion('Notion', 'notion'),
  evernote('Evernote', 'evernote'),
  obsidian('Obsidian', 'obsidian'),
  joplin('Joplin', 'joplin'),
  perplexity('Perplexity', 'perplexity'),
  cohere('Cohere', 'cohere'),
  cerebras('Cerebras', 'cerebras'),
  sambaNova('SambaNova', 'sambanova'),
  deepInfra('DeepInfra', 'deepinfra'),
  novita('Novita', 'novita'),
  hyperbolic('Hyperbolic', 'hyperbolic'),
  huggingFace('Hugging Face', 'huggingface'),
  moonshot('Moonshot / Kimi', 'moonshot'),
  qwen('Qwen', 'qwen'),
  zhipu('Zhipu GLM', 'zhipu'),
  miniMax('MiniMax', 'minimax'),
  azure('Azure OpenAI', 'azure'),
  jan('Jan', 'jan', monochrome: true),
  vllm('vLLM', 'vllm'),
  llamaCpp('llama.cpp', 'llamacpp'),
  localAi('LocalAI', 'localai'),
  meta('Meta', 'meta'),
  amazonNova('Amazon Nova', 'amazon-nova'),
  byteDance('ByteDance', 'bytedance'),
  baidu('Baidu', 'baidu'),
  tencent('Tencent', 'tencent'),
  mcp('Connectors (MCP)', 'mcp', monochrome: true),
  github('GitHub', 'github', monochrome: true),
  airtable('Airtable', 'airtable'),
  asana('Asana', 'asana'),
  astro('Astro', 'astro'),
  atlassian('Atlassian', 'atlassian'),
  aws('Aws', 'aws'),
  box('Box', 'box'),
  browserstack('Browserstack', 'browserstack'),
  buildkite('Buildkite', 'buildkite'),
  canva('Canva', 'canva', tint: Color(0xff00c4cc)),
  clickup('Clickup', 'clickup'),
  cloudflare('Cloudflare', 'cloudflare'),
  context7('Context7', 'context7'),
  cypress('Cypress', 'cypress', monochrome: true),
  deepwiki('Deepwiki', 'deepwiki', monochrome: true),
  exa('Exa', 'exa'),
  figma('Figma', 'figma'),
  firecrawl('Firecrawl', 'firecrawl'),
  framer('Framer', 'framer', monochrome: true),
  gitlab('GitLab', 'gitlab'),
  gmail('Gmail', 'gmail'),
  grafana('Grafana', 'grafana'),
  hubspot('Hubspot', 'hubspot'),
  intercom('Intercom', 'intercom'),
  jam('Jam', 'jam'),
  linear('Linear', 'linear', tint: Color(0xff8a92f0)),
  make('Make', 'make'),
  microsoft('Microsoft', 'microsoft'),
  miro('Miro', 'miro'),
  monday('Monday', 'monday'),
  n8n('N8n', 'n8n'),
  neon('Neon', 'neon'),
  netlify('Netlify', 'netlify'),
  nuxt('Nuxt', 'nuxt'),
  nuxtui('Nuxtui', 'nuxtui'),
  paypal('Paypal', 'paypal'),
  postman('Postman', 'postman'),
  prisma('Prisma', 'prisma'),
  railway('Railway', 'railway', monochrome: true),
  sanity('Sanity', 'sanity'),
  sentry('Sentry', 'sentry', tint: Color(0xffa58fff)),
  slack('Slack', 'slack'),
  square('Square', 'square', monochrome: true),
  stripe('Stripe', 'stripe', tint: Color(0xff7a73ff)),
  supabase('Supabase', 'supabase'),
  svelte('Svelte', 'svelte'),
  todoist('Todoist', 'todoist'),
  trello('Trello', 'trello'),
  vercel('Vercel', 'vercel', monochrome: true),
  webflow('Webflow', 'webflow', tint: Color(0xff4f8ef7)),
  wix('Wix', 'wix', monochrome: true),
  zapier('Zapier', 'zapier'),
  zoom('Zoom', 'zoom');

  const Brand(this.name, this.asset, {this.monochrome = false, this.tint});

  final String name, asset;
  final bool monochrome;
  final Color? tint;

  String get assetPath => 'assets/brands/$asset.svg';
}

class BrandLogo extends StatelessWidget {
  const BrandLogo(this.brand, this.size, {super.key, this.tile = true});

  final Brand brand;
  final double size;
  final bool tile;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = brand.monochrome ? p.text : brand.tint;
    final glyphSize = tile ? size * .60 : size;
    final glyph = SvgPicture.asset(
      brand.assetPath,
      width: glyphSize,
      height: glyphSize,
      colorFilter: color == null
          ? null
          : ColorFilter.mode(color, BlendMode.srcIn),
      errorBuilder: (_, _, _) =>
          Icon(LucideIcons.plug, size: glyphSize, color: p.textMuted),
    );
    if (!tile) return glyph;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.isDark ? p.bgPrimary : p.bgSecondary,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(size < 30 ? Rad.sm : Rad.lg),
      ),
      child: glyph,
    );
  }
}
