import 'dart:io';

import 'package:markbit/data/mcp/mcp_catalogue.dart';
import 'package:markbit/data/mcp/mcp_client.dart';
import 'package:markbit/data/mcp/mcp_oauth.dart';

// Vendor URLs and candidates from https://github.com/jaw9c/awesome-remote-mcp-servers.
// A candidate does not become a built-in card until the probe passes.
const candidates = <String, String>{
  'linear': 'https://mcp.linear.app/mcp',
  'notion': 'https://mcp.notion.com/mcp',
  'sentry': 'https://mcp.sentry.dev/mcp',
  'stripe': 'https://mcp.stripe.com',
  'atlassian': 'https://mcp.atlassian.com/v1/mcp',
  'asana': 'https://mcp.asana.com/v2/mcp',
  'canva': 'https://mcp.canva.com/mcp',
  'huggingface': 'https://huggingface.co/mcp',
  'cloudflare': 'https://docs.mcp.cloudflare.com/mcp',
  'cloudflare-bindings': 'https://bindings.mcp.cloudflare.com/mcp',
  'cloudflare-builds': 'https://builds.mcp.cloudflare.com/mcp',
  'cloudflare-observability': 'https://observability.mcp.cloudflare.com/mcp',
  'cloudflare-radar': 'https://radar.mcp.cloudflare.com/mcp',
  'vercel': 'https://mcp.vercel.com',
  'supabase': 'https://mcp.supabase.com/mcp',
  'netlify': 'https://mcp.netlify.com/mcp',
  'neon': 'https://mcp.neon.tech/mcp',
  'prisma': 'https://mcp.prisma.io/mcp',
  'webflow': 'https://mcp.webflow.com/mcp',
  'wix': 'https://mcp.wix.com/mcp',
  'paypal': 'https://mcp.paypal.com/mcp',
  'square': 'https://mcp.squareup.com/mcp',
  'intercom': 'https://mcp.intercom.com/mcp',
  'monday': 'https://mcp.monday.com/mcp',
  'box': 'https://mcp.box.com',
  'zapier': 'https://mcp.zapier.com/api/v1/mcp',
  'hubspot': 'https://mcp.hubspot.com/anthropic',
  'plaid': 'https://api.dashboard.plaid.com/mcp',
  'jam': 'https://mcp.jam.dev/mcp',
  'context7': 'https://mcp.context7.com/mcp',
  'deepwiki': 'https://mcp.deepwiki.com/mcp',
  'exa': 'https://mcp.exa.ai/mcp',
  'firecrawl': 'https://mcp.firecrawl.dev/v2/mcp',
  'make': 'https://mcp.make.com',
  'github': 'https://api.githubcopilot.com/mcp/',
  'figma': 'https://mcp.figma.com/mcp',
  'miro': 'https://mcp.miro.com',
  'todoist': 'https://ai.todoist.net/mcp',
  'clickup': 'https://mcp.clickup.com/mcp',
  'airtable': 'https://mcp.airtable.com/mcp',
  'dropbox': 'https://mcp.dropbox.com/mcp',
  'aws': 'https://knowledge-mcp.global.api.aws',
  'gitlab': 'https://gitlab.com/api/v4/mcp',
  'sanity': 'https://mcp.sanity.io',
  'mux': 'https://mcp.mux.com/mcp',
  'browserstack': 'https://mcp.browserstack.com/mcp',
  'lovable': 'https://mcp.lovable.dev/mcp',
  'shopify': 'https://shopify.dev/mcp',
  'chrome': 'https://developer.chrome.com/mcp',
  'microsoft': 'https://learn.microsoft.com/api/mcp',
  'flutter': 'https://docs.flutter.dev/mcp',
  'dart': 'https://dart.dev/mcp',
  'astro': 'https://mcp.docs.astro.build/mcp',
  'svelte': 'https://mcp.svelte.dev/mcp',
  'nuxt': 'https://nuxt.com/mcp',
  'nuxtui': 'https://ui.nuxt.com/mcp',
  'shadcn': 'https://ui.shadcn.com/mcp',
  'daisyui': 'https://daisyui.com/mcp/',
  'framer': 'https://mcp.framer.com/mcp',
  'postman': 'https://mcp.postman.com/mcp',
  'mongodb': 'https://mcp.mongodb.com/mcp',
  'databricks': 'https://mcp.databricks.com/mcp',
  'grafana': 'https://mcp.grafana.com/mcp',
  'render': 'https://mcp.render.com/mcp',
  'railway': 'https://mcp.railway.com',
  'buildkite': 'https://mcp.buildkite.com/mcp',
  'cypress': 'https://mcp.cypress.io/mcp',
};

Future<void> main(List<String> args) async {
  final check = args.contains('--check');
  final ids = args.where((arg) => arg != '--check').toSet();
  final selected = candidates.entries
      .where((entry) => ids.isEmpty || ids.contains(entry.key))
      .toList();
  if (selected.isEmpty) {
    stderr.writeln('No matching catalogue candidates.');
    exitCode = 64;
    return;
  }
  const allowlistedOnly = {
    'figma',
  }; // developers.figma.com/docs/figma-mcp-server/mcp-clients-issues/
  final results = <String, String>{};
  for (var offset = 0; offset < selected.length; offset += 12) {
    final batch = selected.skip(offset).take(12);
    final outcomes = await Future.wait(
      batch.map((entry) => verify(Uri.parse(entry.value))),
    );
    for (final (index, entry) in batch.indexed) {
      final outcome =
          allowlistedOnly.contains(entry.key) &&
              outcomes[index].startsWith('PASS')
          ? 'EXCLUDED vendor requires an approved client'
          : outcomes[index];
      results[entry.key] = outcome;
      stdout.writeln(
        '${outcome.padRight(50)}  ${entry.key.padRight(25)}  ${entry.value}',
      );
    }
  }
  final oauth = results.values
      .where((outcome) => outcome.startsWith('PASS OAuth'))
      .length;
  final public = results.values
      .where((outcome) => outcome.startsWith('PASS public'))
      .length;
  final date = DateTime.now().toUtc().toIso8601String().split('T').first;
  stdout.writeln(
    '${oauth + public} / ${selected.length} passed on $date ($oauth OAuth with advertised DCR, $public public)',
  );
  if (check) {
    for (final server in mcpCatalogue.where(
      (server) => ids.isEmpty || ids.contains(server.id),
    )) {
      final status = results[server.id];
      if (candidates[server.id] != server.url ||
          status == null ||
          !status.startsWith(server.isPublic ? 'PASS public' : 'PASS OAuth')) {
        stderr.writeln('Shipped connector failed verification: ${server.id}');
        exitCode = 1;
      }
    }
  }
}

Future<String> verify(Uri endpoint) async {
  final client = McpClient(endpoint);
  final oauth = McpOAuth();
  try {
    final tools = await client.listTools();
    return tools.isEmpty
        ? 'FAIL empty tool list'
        : 'PASS public (${tools.length} tools)';
  } on McpException catch (error) {
    if (error.status != 401) return 'FAIL ${error.message}';
    if (McpOAuth.bearerParameter(error.challenge, 'resource_metadata') ==
        null) {
      return 'FAIL no resource metadata challenge';
    }
    try {
      final metadata = await oauth.discover(endpoint, error.challenge);
      return metadata.registration != null
          ? 'PASS OAuth discovery + DCR'
          : 'FAIL no DCR endpoint';
    } on McpException catch (error) {
      return 'FAIL ${error.message}';
    }
  } on Exception catch (error) {
    return 'FAIL ${error.runtimeType}';
  } finally {
    await client.endSession();
    client.close();
    oauth.close();
  }
}
