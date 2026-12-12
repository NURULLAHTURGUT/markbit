// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/heading_bookmarks.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../domain/markdown_utils.dart';

class HeadingBookmarkButton extends ConsumerWidget {
  const HeadingBookmarkButton({
    super.key,
    required this.noteId,
    required this.heading,
    required this.headings,
  });
  final String noteId;
  final Heading heading;
  final List<Heading> headings;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = headingKey(noteId, heading, headings);
    final saved = ref.watch(
      headingBookmarksProvider.select((keys) => keys.contains(key)),
    );
    return AppIconButton(
      icon: saved ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
      tooltip: context.tr(saved ? 'Remove bookmark' : 'Bookmark heading'),
      size: 14,
      boxSize: 26,
      color: saved ? context.palette.accentText : context.palette.textMuted,
      onPressed: () => ref.read(headingBookmarksProvider.notifier).toggle(key),
    );
  }
}
