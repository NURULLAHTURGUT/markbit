// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../data/models/note.dart';

void openSearchResult(WidgetRef ref, Note note) {
  final query = ref.read(searchQueryProvider);
  if (query.revealRange(note) case (final start, final end)) {
    ref.read(libraryProvider.notifier).queueReveal(note.id, start, end);
  }
  ref.read(openNoteProvider.notifier).open(note.id);
}

const _fields = [
  ('title:', 'Title', LucideIcons.type),
  ('body:', 'Content', LucideIcons.alignLeft),
  ('heading:', 'Headings', LucideIcons.heading),
  ('task:', 'Tasks', LucideIcons.listChecks),
];
const _filters = [
  ('has:open', 'Open tasks', LucideIcons.square),
  ('has:images', 'Images', LucideIcons.image),
  ('has:code', 'Code', LucideIcons.code),
  ('is:starred', 'Starred', LucideIcons.star),
  ('updated:today', 'Today', LucideIcons.calendar),
  ('updated:7d', 'Last 7 days', LucideIcons.history),
];

/// Inline controls for the same query syntax used by saved searches.
class SearchFilters extends StatelessWidget {
  const SearchFilters({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.focus,
    this.global = false,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FocusNode focus;
  final bool global;

  void _apply(String token) {
    final raw = controller.text.trim();
    var next = token;
    var caret = token.length;
    if (token.endsWith(':')) {
      final field = RegExp(r'^(title|body|heading|task):').firstMatch(raw);
      if (field != null) {
        next = raw.replaceFirst(field[0]!, field[0] == token ? '' : token);
      } else if (raw.contains(':') ||
          raw.contains('"') ||
          raw.startsWith('-')) {
        next = '$raw $token';
      } else if (raw.contains(' ')) {
        next = '$token"$raw"';
      } else {
        next = '$token$raw';
      }
      caret = next.length;
    } else if (token.isNotEmpty) {
      final regex = RegExp('(^| )${RegExp.escape(token)}(?= |\$)');
      next = regex.hasMatch(raw)
          ? raw.replaceFirst(regex, '').trim()
          : '$raw $token'.trim();
      caret = next.length;
    }
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: caret),
    );
    focus.requestFocus();
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) {
        final raw = value.text;
        AppMenuItem<String> entry((String, String, IconData) item) {
          final (token, label, icon) = item;
          final active = token.endsWith(':')
              ? raw.startsWith(token)
              : raw.split(' ').contains(token);
          return AppMenuItem(
            value: token,
            child: Row(
              spacing: 10,
              children: [
                Icon(
                  active ? LucideIcons.check : icon,
                  size: 15,
                  color: active ? p.accentText : p.textMuted,
                ),
                Expanded(
                  child: Text(
                    context.tr(label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  token,
                  style: TextStyle(fontSize: Fs.caption, color: p.textMuted),
                ),
              ],
            ),
          );
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (raw.isNotEmpty)
              AppIconButton(
                icon: LucideIcons.x,
                tooltip: context.tr(global ? 'Clear search' : 'Clear filter'),
                onPressed: () => _apply(''),
              ),
            PopupMenuButton<String>(
              tooltip: context.tr('Filter'),
              position: PopupMenuPosition.under,
              onSelected: _apply,
              constraints: const BoxConstraints(minWidth: 264, maxWidth: 312),
              itemBuilder: (_) => [
                for (final item in _fields) entry(item),
                const PopupMenuDivider(),
                if (global)
                  entry(('kind:canvas', 'Canvas', LucideIcons.shapes)),
                for (final item in _filters) entry(item),
              ],
              child: SizedBox.square(
                dimension: 32,
                child: Icon(
                  LucideIcons.listFilter,
                  size: 16,
                  color: raw.contains(':') ? p.accentText : p.textMuted,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
