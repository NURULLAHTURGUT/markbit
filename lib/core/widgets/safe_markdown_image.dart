// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Image builder for Markdown that never touches the local disk or a
/// network share: `file:` and Windows paths (which could make the system
/// sign in to a remote server) are shown as their alt text. Embedded `data:`
/// images are drawn; web images only when [allowRemote] is set, because
/// loading one tells its server that the text was viewed (and an AI answer
/// could hide note content in the address).
/// Widest decode for these images: chat and footnote columns are narrower,
/// so a 4K screenshot is not kept at full size (about 33 MB) in memory.
const _maxDecodeWidth = 1600;

ImageProvider _bounded(ImageProvider image) => ResizeImage(
  image,
  width: _maxDecodeWidth,
  policy: ResizeImagePolicy.fit,
  allowUpscaling: false,
);

Widget safeMarkdownImage(
  Uri uri,
  String? title,
  String? alt, {
  bool allowRemote = false,
}) {
  Widget fallback() => Text(
    (alt?.trim().isNotEmpty ?? false) ? alt!.trim() : '[image]',
    style: const TextStyle(fontStyle: FontStyle.italic),
  );
  if (uri.scheme == 'data') {
    try {
      final data = uri.data;
      if (data != null) {
        return Image(
          image: _bounded(MemoryImage(data.contentAsBytes())),
          errorBuilder: (_, _, _) => fallback(),
        );
      }
    } on FormatException {
      return fallback();
    }
  }
  if (allowRemote && (uri.scheme == 'https' || uri.scheme == 'http')) {
    return Image(
      image: _bounded(NetworkImage(uri.toString())),
      errorBuilder: (_, _, _) => fallback(),
    );
  }
  return fallback();
}
