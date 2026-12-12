import 'dart:convert';

import 'package:http/http.dart' as http;

/// The running app version; keep in step with `version:` in pubspec.yaml.
const appVersion = '2.2.1';

const _repo = 'NURULLAHTURGUT/markbit';
const _latestRelease = 'https://api.github.com/repos/$_repo/releases/latest';

/// Redirects to the newest release's page. Unlike the API, it is not
/// subject to GitHub's 60-requests-an-hour limit for anonymous callers.
const _latestReleasePage = 'https://github.com/$_repo/releases/latest';

const _timeout = Duration(seconds: 10);

/// Result of asking GitHub for the newest release.
class UpdateInfo {
  const UpdateInfo({required this.latest, required this.url, this.installer});
  final String latest;
  final String url;

  /// The release's Windows installer, when the API listed it with a
  /// SHA-256 digest. Null when the version came from the release page.
  final UpdateAsset? installer;

  bool get available => compareVersions(latest, appVersion) > 0;

  /// [latest] without the tag's leading "v".
  String get version => latest.replaceFirst(RegExp('^[vV]'), '');
}

/// A file attached to a release, with the digest GitHub computed for it.
class UpdateAsset {
  const UpdateAsset({
    required this.name,
    required this.url,
    required this.sha256,
    this.size,
  });
  final String name;
  final String url;

  /// Lowercase hex SHA-256 of the file.
  final String sha256;
  final int? size;
}

final _installerName = RegExp(r'^Markbit-Setup-\d+\.\d+\.\d+-x64\.exe$');

/// Picks the Windows installer from the API's `assets` list. Only files
/// served from this repository's release downloads and carrying a SHA-256
/// digest qualify, so the download can be checked before it is run.
UpdateAsset? _installerAsset(Object? assets) {
  if (assets is! List) return null;
  for (final asset in assets.whereType<Map<String, dynamic>>()) {
    final name = asset['name'];
    final url = Uri.tryParse(asset['browser_download_url'] as String? ?? '');
    final digest = asset['digest'];
    if (name is! String || !_installerName.hasMatch(name)) continue;
    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'github.com' ||
        !url.path.startsWith('/$_repo/releases/download/')) {
      continue;
    }
    if (digest is! String) continue;
    final hex = digest.toLowerCase();
    if (!RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(hex)) continue;
    return UpdateAsset(
      name: name,
      url: url.toString(),
      sha256: hex.substring('sha256:'.length),
      size: asset['size'] as int?,
    );
  }
  return null;
}

/// Compares dotted versions ("v1.2.0" > "1.1.9"); returns <0, 0 or >0.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp('^[vV]'), '')
      .split(RegExp(r'[+-]'))
      .first
      .split('.')
      .map((s) => int.tryParse(s) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Asks GitHub for the latest published release. When the API refuses
/// (rate limit or outage), reads the release page redirect instead.
/// Throws when neither answers.
Future<UpdateInfo> checkForUpdates({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(
          Uri.parse(_latestRelease),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(_timeout);
    if (res.statusCode == 404) {
      return const UpdateInfo(latest: appVersion, url: '');
    }
    if (res.statusCode == 200) {
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return UpdateInfo(
        latest: (json['tag_name'] as String?) ?? appVersion,
        url: _githubPage(json['html_url'] as String?),
        installer: _installerAsset(json['assets']),
      );
    }
    return await _fromReleasePage(c);
  } finally {
    if (client == null) c.close();
  }
}

/// `releases/latest` answers with a redirect to `releases/tag/<tag>`, or to
/// `releases` when nothing has been published yet.
Future<UpdateInfo> _fromReleasePage(http.Client c) async {
  final page = Uri.parse(_latestReleasePage);
  final request = http.Request('GET', page)..followRedirects = false;
  final res = await c.send(request).timeout(_timeout);
  await res.stream.drain<void>();
  final location = res.headers['location'];
  final redirect = res.statusCode >= 300 && res.statusCode < 400;
  if (!redirect || location == null) {
    throw http.ClientException('HTTP ${res.statusCode}', page);
  }
  final target = page.resolve(location);
  final segments = target.pathSegments;
  final at = segments.indexOf('tag');
  if (at < 0 || at + 1 >= segments.length) {
    return const UpdateInfo(latest: appVersion, url: '');
  }
  return UpdateInfo(
    latest: segments[at + 1],
    url: _githubPage(target.toString()),
  );
}

/// Only a GitHub page is offered as the download link.
String _githubPage(String? raw) {
  final page = Uri.tryParse(raw ?? '');
  return page != null && page.scheme == 'https' && page.host == 'github.com'
      ? page.toString()
      : '';
}
