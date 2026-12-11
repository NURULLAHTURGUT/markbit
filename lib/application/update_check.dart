import 'dart:convert';

import 'package:http/http.dart' as http;

/// The running app version; keep in step with `version:` in pubspec.yaml.
const appVersion = '2.1.0';

const _repo = 'NURULLAHTURGUT/markbit';
const _latestRelease = 'https://api.github.com/repos/$_repo/releases/latest';

/// Redirects to the newest release's page. Unlike the API, it is not
/// subject to GitHub's 60-requests-an-hour limit for anonymous callers.
const _latestReleasePage = 'https://github.com/$_repo/releases/latest';

const _timeout = Duration(seconds: 10);

/// Result of asking GitHub for the newest release.
class UpdateInfo {
  const UpdateInfo({required this.latest, required this.url});
  final String latest;
  final String url;

  bool get available => compareVersions(latest, appVersion) > 0;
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
