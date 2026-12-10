import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../l10n/app_strings.dart';

final _typePrefix = RegExp(r'^[A-Za-z_]*(Exception|Error)\b:?\s*');

/// A readable message for [error], instead of Dart's own text such as
/// "SocketException: Failed host lookup ...".
String friendlyError(BuildContext context, Object error) {
  switch (error) {
    case SocketException() || HttpException() || TlsException():
      return context.tr(
        'Could not reach the server. Check your connection and try again.',
      );
    case TimeoutException():
      return context.tr('This took too long. Try again.');
    case FileSystemException(:final path):
      return path == null || path.isEmpty
          ? context.tr('Could not read or write the file.')
          : context.tr('Could not read or write {path}.', {'path': path});
    case FormatException(:final message) when message.trim().isNotEmpty:
      return message;
    case StateError(:final message):
      return message;
  }
  final text = '$error'.replaceFirst(_typePrefix, '').trim();
  return text.isEmpty ? context.tr('Something went wrong. Try again.') : text;
}
