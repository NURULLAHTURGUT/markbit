import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Schemes Markbit hands to the operating system. Anything else in a note,
/// a chat answer or a server response (`file:`, `javascript:`, custom
/// protocol handlers) is never launched.
const externalLinkSchemes = {'https', 'http', 'mailto'};

/// Where people can support Markbit's development.
const sponsorPage = 'https://github.com/sponsors/NURULLAHTURGUT';

/// [href] as a URI when it may be opened outside the app, else null.
Uri? externalLink(String? href) {
  final uri = href == null ? null : Uri.tryParse(href.trim());
  return uri != null && externalLinkSchemes.contains(uri.scheme.toLowerCase())
      ? uri
      : null;
}

/// Opens [href] in the default browser or mail app. Returns false when the
/// link is not allowed or nothing could open it.
Future<bool> openExternalLink(String? href) async {
  final uri = externalLink(href);
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on PlatformException {
    // The desktop may have no handler for this URL scheme.
    return false;
  }
}
