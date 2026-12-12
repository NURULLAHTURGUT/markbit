import 'package:lucide_icons_flutter/lucide_icons.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../domain/search_query.dart';

Future<List<String>?> pickNotes(
  BuildContext context, {
  List<String> selected = const [],
  String? exclude,
  String? title,
  String? subtitle,
  bool showSubtitle = true,
  bool skipLocked = false,
  String? confirmLabel,
  IconData icon = LucideIcons.libraryBig,
}) => showAppDialog<List<String>>(
  context: context,
  builder: (_) => NotePicker(
    selected: selected,
    exclude: exclude,
    title: title,
    subtitle: subtitle,
    showSubtitle: showSubtitle,
    skipLocked: skipLocked,
    confirmLabel: confirmLabel,
    icon: icon,
  ),
);

class NotePicker extends ConsumerStatefulWidget {
  const NotePicker({
    super.key,
    required this.selected,
    this.exclude,
    this.title,
    this.subtitle,
    this.showSubtitle = true,
    this.skipLocked = false,
    this.confirmLabel,
    this.icon = LucideIcons.libraryBig,
  });
  final List<String> selected;
  final String? exclude;
  final String? title;
  final String? subtitle;
  final bool showSubtitle, skipLocked;
  final String? confirmLabel;
  final IconData icon;
  @override
  ConsumerState<NotePicker> createState() => _NotePickerState();
}

class _NotePickerState extends ConsumerState<NotePicker> {
  late final Set<String> _selected = widget.selected.toSet();
  String _query = '';
  final _controller = TextEditingController();
  final _focus = FocusNode();
  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lib = ref.watch(libraryProvider);
    bool allowed(String id) {
      final note = lib.notes[id];
      return note != null &&
          !note.trashed &&
          id != widget.exclude &&
          !(widget.skipLocked && note.isLocked);
    }

    final selected = _selected.where(allowed).toList();
    void toggle(String id) {
      setState(() {
        if (!_selected.remove(id) && selected.length < 8) _selected.add(id);
      });
    }

    final notes =
        lib.notes.values
            .where(
              (n) =>
                  allowed(n.id) &&
                  (_query.isEmpty ||
                      foldSearch(n.displayTitle).contains(_query) ||
                      foldSearch(
                        lib.notebookPath(n.notebookId),
                      ).contains(_query)),
            )
            .toList()
          ..sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
    final p = context.palette;
    return AppDialog(
      icon: widget.icon,
      title: widget.title ?? context.tr('Choose source notes'),
      subtitle: widget.showSubtitle
          ? (widget.subtitle ??
                context.tr('Up to 8 notes. Only selected sources are sent.'))
          : null,
      width: 640,
      height: 580,
      scrollable: false,
      bodyPadding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSearchField(
            controller: _controller,
            focusNode: _focus,
            primary: true,
            autofocus: true,
            onChanged: (v) => setState(() => _query = foldSearch(v.trim())),
            onSubmitted: (_) {
              if (notes.length == 1) toggle(notes.single.id);
              _focus.requestFocus();
            },
            hint: context.tr('Search your notes'),
            trailing: _query.isEmpty
                ? null
                : AppIconButton(
                    icon: LucideIcons.x,
                    tooltip: context.tr('Clear search'),
                    onPressed: () {
                      _controller.clear();
                      _focus.requestFocus();
                      setState(() => _query = '');
                    },
                  ),
          ),
          if (selected.isNotEmpty) ...[
            const SizedBox(height: Sp.md),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: Sp.xs,
                children: [
                  for (final id in selected)
                    InputChip(
                      key: ValueKey('source-chip-$id'),
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 165),
                        child: Text(
                          lib.notes[id]!.displayTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      deleteIcon: const Icon(LucideIcons.x, size: 13),
                      deleteButtonTooltipMessage: context.tr('Remove'),
                      onDeleted: () => toggle(id),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: Sp.sm),
          Expanded(
            child: notes.isEmpty
                ? DialogEmptyState(
                    icon: LucideIcons.searchX,
                    message: context.tr('No results'),
                  )
                : ListView.builder(
                    itemCount: notes.length,
                    itemBuilder: (ctx, i) {
                      final n = notes[i];
                      final checked = _selected.contains(n.id);
                      final enabled = checked || selected.length < 8;
                      return Opacity(
                        opacity: enabled ? 1 : .52,
                        child: DialogListItem(
                          key: ValueKey('source-row-${n.id}'),
                          selected: checked,
                          leading: SizedBox(
                            width: 20,
                            height: 20,
                            child: AppCheckbox(
                              value: checked,
                              onChanged: enabled ? (_) => toggle(n.id) : null,
                            ),
                          ),
                          title: Text(n.displayTitle),
                          subtitle: Text(lib.notebookPath(n.notebookId)),
                          trailing: const SizedBox.shrink(),
                          onTap: enabled ? () => toggle(n.id) : null,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      footerLeading: Text(
        '${selected.length}/8',
        style: TextStyle(color: p.textFaint, fontSize: Fs.small),
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: () => Navigator.pop(context, selected),
          child: Text(widget.confirmLabel ?? context.tr('Apply')),
        ),
      ],
    );
  }
}
