import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'calendar_source.dart';
import 'ical.dart';

final iCloudCalDavEndpoint = Uri.https('caldav.icloud.com', '/');

const _dav = 'DAV:';
const _cal = 'urn:ietf:params:xml:ns:caldav';
const _headers =
    'xmlns:d="$_dav" xmlns:c="$_cal" xmlns:a="http://apple.com/ns/ical/"';

bool isCalDavEndpoint(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !uri.hasQuery &&
    !uri.hasFragment;

Iterable<XmlElement> _children(XmlElement element, String name, String ns) =>
    element.childElements.where(
      (node) => node.name.local == name && node.namespaceUri == ns,
    );

XmlElement? _child(XmlElement? element, String name, String ns) =>
    element == null ? null : _children(element, name, ns).firstOrNull;

Iterable<XmlElement> _properties(XmlElement response) sync* {
  for (final result in _children(response, 'propstat', _dav)) {
    final status = _child(result, 'status', _dav)?.innerText.trim() ?? '';
    if (!RegExp(r'^HTTP/\S+ 2\d\d(?:\s|$)').hasMatch(status)) continue;
    final prop = _child(result, 'prop', _dav);
    if (prop != null) yield prop;
  }
}

Iterable<XmlElement> _responses(String body) {
  final root = XmlDocument.parse(body).rootElement;
  if (root.name.local != 'multistatus' || root.namespaceUri != _dav) {
    throw const FormatException('Expected a WebDAV multistatus response');
  }
  return _children(root, 'response', _dav);
}

String? _propertyHref(String body, String name, String namespace) {
  for (final response in _responses(body)) {
    for (final prop in _properties(response)) {
      final href = _child(
        _child(prop, name, namespace),
        'href',
        _dav,
      )?.innerText.trim();
      if (href != null && href.isNotEmpty) return href;
    }
  }
  return null;
}

class CalDavApi implements CalendarAccountApi {
  CalDavApi(this.client, this.endpoint, String username, String password)
    : _authorization =
          'Basic ${base64Encode(utf8.encode('$username:$password'))}' {
    if (!isCalDavEndpoint(endpoint) ||
        username.isEmpty ||
        username.contains(':') ||
        password.isEmpty) {
      throw const CalendarConnectionException(
        'Enter a valid CalDAV server, username and password.',
      );
    }
  }

  final http.Client client;
  final Uri endpoint;
  final String _authorization;

  bool _trusted(Uri uri) =>
      isCalDavEndpoint(uri) &&
      (uri.origin == endpoint.origin ||
          (endpoint == iCloudCalDavEndpoint &&
              uri.port == 443 &&
              RegExp(r'^p\d+-caldav\.icloud\.com$').hasMatch(uri.host)));

  Future<({Uri uri, String body})> _request(
    Uri uri,
    String method,
    String body, {
    required String depth,
  }) async {
    for (var redirects = 0; redirects <= 5; redirects++) {
      if (!_trusted(uri)) {
        throw const CalendarConnectionException(
          'CalDAV discovery pointed to another server. Enter its HTTPS address directly.',
        );
      }
      final request = http.Request(method, uri)
        ..followRedirects = false
        ..headers.addAll({
          'Authorization': _authorization,
          'Content-Type': 'application/xml; charset=utf-8',
          'Depth': depth,
        })
        ..body = body;
      final response = await http.Response.fromStream(
        await client.send(request),
      ).timeout(calendarRequestTimeout);
      final location = response.headers['location'];
      if (const {301, 302, 307, 308}.contains(response.statusCode) &&
          location != null) {
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const CalendarConnectionException(
          'The CalDAV server rejected your credentials.',
        );
      }
      if (response.statusCode != 207) {
        throw const CalendarConnectionException(
          'The CalDAV server could not sync.',
        );
      }
      return (uri: uri, body: utf8.decode(response.bodyBytes));
    }
    throw const CalendarConnectionException(
      'The CalDAV server redirected too many times.',
    );
  }

  Future<({Uri uri, String body})> _propfind(
    Uri uri,
    String properties,
    String depth,
  ) => _request(
    uri,
    'PROPFIND',
    '<d:propfind $_headers><d:prop>$properties</d:prop></d:propfind>',
    depth: depth,
  );

  @override
  Future<List<AccountCalendar>> calendars() async {
    late final ({Uri uri, String body}) first;
    const properties = '<d:current-user-principal/><c:calendar-home-set/>';
    if (endpoint.path.isEmpty || endpoint.path == '/') {
      // RFC 6764 allows an origin-wide discovery path. Some providers only
      // implement PROPFIND on the origin, including iCloud installations.
      try {
        first = await _propfind(
          endpoint.resolve('/.well-known/caldav'),
          properties,
          '0',
        );
      } on CalendarConnectionException catch (error) {
        if (error.message != 'The CalDAV server could not sync.') rethrow;
        first = await _propfind(endpoint, properties, '0');
      }
    } else {
      first = await _propfind(endpoint, properties, '0');
    }
    var home = _propertyHref(first.body, 'calendar-home-set', _cal);
    var base = first.uri;
    if (home == null) {
      final principal = _propertyHref(
        first.body,
        'current-user-principal',
        _dav,
      );
      if (principal != null) {
        final response = await _propfind(
          base.resolve(principal),
          '<c:calendar-home-set/>',
          '0',
        );
        base = response.uri;
        home = _propertyHref(response.body, 'calendar-home-set', _cal);
      }
    }
    if (home == null) {
      throw const CalendarConnectionException(
        'Could not discover calendars on this CalDAV server.',
      );
    }

    final listing = await _propfind(
      base.resolve(home),
      '<d:displayname/><d:resourcetype/><c:supported-calendar-component-set/><a:calendar-color/>',
      '1',
    );
    final calendars = <Uri, AccountCalendar>{};
    for (final response in _responses(listing.body)) {
      final href = _child(response, 'href', _dav)?.innerText.trim();
      if (href == null || href.isEmpty) continue;
      final uri = listing.uri.resolve(href);
      if (!_trusted(uri)) continue;
      final properties = _properties(
        response,
      ).expand((prop) => prop.childElements).toList();
      XmlElement? property(String name, String ns) => properties
          .where((node) => node.name.local == name && node.namespaceUri == ns)
          .firstOrNull;
      if (_child(property('resourcetype', _dav), 'calendar', _cal) == null) {
        continue;
      }
      final components = property('supported-calendar-component-set', _cal);
      if (components != null &&
          !_children(components, 'comp', _cal).any(
            (value) => value.getAttribute('name')?.toUpperCase() == 'VEVENT',
          )) {
        continue;
      }
      final name = property('displayname', _dav)?.innerText.trim();
      final hex = property(
        'calendar-color',
        'http://apple.com/ns/ical/',
      )?.innerText.trim();
      final rgb =
          hex != null &&
              RegExp(r'^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(hex)
          ? int.parse(hex.substring(1, 7), radix: 16)
          : 0x537bd6;
      calendars[uri] = AccountCalendar(
        uri.toString(),
        name == null || name.isEmpty ? uri.path : name,
        0xff000000 | rgb,
      );
    }
    return calendars.values.toList();
  }

  @override
  Future<List<CalendarEvent>> events(
    AccountCalendar calendar,
    CalendarRange range,
  ) async {
    String timestamp(DateTime value) =>
        '${value.toUtc().toIso8601String().split('.').first.replaceAll(RegExp('[:-]'), '')}Z';
    const pad = Duration(days: 1);
    final start = timestamp(range.start.subtract(pad));
    final end = timestamp(range.end.add(pad));
    final result = await _request(Uri.parse(calendar.id), 'REPORT', '''
<c:calendar-query $_headers>
  <d:prop><d:getetag/><c:calendar-data/></d:prop>
  <c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">
    <c:time-range start="$start" end="$end"/>
  </c:comp-filter></c:comp-filter></c:filter>
</c:calendar-query>''', depth: '1');
    return [
      for (final response in _responses(result.body))
        for (final prop in _properties(response))
          if (_child(prop, 'calendar-data', _cal)?.innerText case final ics?)
            ...parseIcal(
              ics,
              range,
              source: calendar.name,
              color: calendar.color,
            ),
    ];
  }
}
