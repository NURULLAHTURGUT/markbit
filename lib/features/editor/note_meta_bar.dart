import '../../core/widgets/app_menu_item.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/l10n/app_strings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/library_notifier.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/status_visuals.dart';
import '../../core/widgets/tag_chip.dart';
import '../../data/models/library_models.dart';
import '../../data/models/note.dart';
import '../../domain/languages.dart';
import '../dialogs/dialogs.dart';
import '../dialogs/searchable_picker.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/toggles.dart';
import '../../core/widgets/tag_glyph.dart';

List<(Notebook, int)> flattenNotebooks(Library lib) {
  final out = <(Notebook, int)>[];
  void walk(String? parent, int depth) {
    for (final nb in lib.childrenOf(parent)) {
      out.add((nb, depth));
      walk(nb.id, depth + 1);
    }
  }

  out.add((lib.inbox, 0));
  walk(null, 0);
  return out;
}

/// Notebook / status / language / tags row under the note title.
class NoteMetaBar extends ConsumerWidget {
  const NoteMetaBar({super.key, required this.noteId});
  final String noteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final note = ref.watch(noteProvider(noteId));
    if (note == null) return const SizedBox.shrink();
    // The note itself comes from noteProvider; only notebooks and tags are
    // read from the library.
    ref.watch(libraryProvider.select((l) => (l.notebooks, l.tags)));
    final lib = ref.read(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final notebook = lib.notebook(note.notebookId);
    final status = statusVisual(note.status, p);

    // Parent notebooks, outermost first, for the breadcrumb.
    final chain = <Notebook>[];
    for (var id = notebook?.parentId; id != null && chain.length < 8;) {
      final parent = lib.notebook(id);
      if (parent == null) break;
      chain.insert(0, parent);
      id = parent.parentId;
    }
    Future<void> pickNotebook() async {
      final id = await showSearchablePicker<String>(
        context,
        title: context.tr('Move to notebook'),
        selected: note.notebookId,
        options: [
          for (final (nb, depth) in flattenNotebooks(lib))
            PickerOption(
              nb.id,
              '${'  ' * depth}${nb.isInbox ? context.tr('General') : nb.name}',
              icon: nb.isInbox ? LucideIcons.inbox : LucideIcons.folder,
            ),
        ],
        action: PickerOption(
          '__new__',
          context.tr('New notebook\u2026'),
          icon: LucideIcons.plus,
        ),
      );
      if (id == null || !context.mounted) return;
      if (id == '__new__') {
        final name = await promptText(
          context,
          title: context.tr('New notebook'),
          hint: context.tr('Notebook name'),
          confirmLabel: context.tr('Create'),
        );
        if (name != null) {
          final nb = notifier.createNotebook(name);
          notifier.setNotebook(noteId, nb.id);
        }
        return;
      }
      notifier.setNotebook(noteId, id);
    }

    return Wrap(
      spacing: Sp.sm,
      runSpacing: Sp.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final nb in chain)
          _MetaButton(
            icon: LucideIcons.folder,
            label: nb.name,
            onTap: () => ref
                .read(navFilterProvider.notifier)
                .select(NavFilter.notebook(nb.id)),
          ),
        _MetaButton(
          label: notebook == null
              ? context.tr('No notebook')
              : notebook.isInbox
              ? context.tr('General')
              : notebook.name,
          icon: notebook?.isInbox == true
              ? LucideIcons.inbox
              : LucideIcons.folder,
          onTap: pickNotebook,
        ),
        PopupMenuButton<NoteStatus>(
          borderRadius: BorderRadius.circular(Rad.md),
          tooltip: context.tr('Status'),
          onSelected: (s) => notifier.setStatus(noteId, s),
          itemBuilder: (_) => [
            for (final s in NoteStatus.values)
              AppMenuItem<NoteStatus>(
                value: s,
                child: Row(
                  children: [
                    Icon(
                      statusVisual(s, p).icon,
                      size: 18,
                      color: statusVisual(s, p).color,
                    ),
                    const SizedBox(width: 10),
                    Text(context.tr(s.label)),
                    if (s == note.status) ...[
                      const Spacer(),
                      Icon(LucideIcons.check, size: 16, color: p.accent),
                    ],
                  ],
                ),
              ),
          ],
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: _MetaButton(
              icon: status.icon,
              label: context.tr(note.status.label),
            ),
          ),
        ),
        if (note.kind == NoteKind.code)
          InkWell(
            mouseCursor: WidgetStateMouseCursor.clickable,
            borderRadius: BorderRadius.circular(Rad.sm),
            onTap: () async {
              final id = await showSearchablePicker<String>(
                context,
                title: context.tr('Language'),
                selected: note.language,
                options: [
                  for (final l in Languages.all)
                    PickerOption(
                      l.id,
                      context.tr(l.name),
                      icon: LucideIcons.code,
                    ),
                ],
              );
              if (id != null && context.mounted) {
                notifier.setLanguage(noteId, id);
              }
            },
            child: _MetaButton(
              icon: LucideIcons.code,
              label: context.tr(
                Languages.find(note.language)?.name ?? 'Plain text',
              ),
            ),
          ),
        for (final id in note.tagIds)
          if (lib.tag(id) case final tag?)
            TagChip(
              label: tag.name,
              color: Color(tag.colorValue),
              icon: tag.icon,
              property: true,
              // Like the notebook path: shows the notes with this tag.
              onTap: () => ref
                  .read(navFilterProvider.notifier)
                  .select(NavFilter.tag(id)),
              onRemove: () => notifier.toggleTag(noteId, id),
            ),
        _MetaButton(
          icon: LucideIcons.plus,
          label: note.tagIds.isEmpty
              ? context.tr('Add Tags')
              : context.tr('Tag'),
          onTap: () => showAppDialog<void>(
            context: context,
            builder: (_) => TagPickerDialog(noteId: noteId),
          ),
        ),
      ],
    );
  }
}

class _MetaButton extends StatelessWidget {
  const _MetaButton({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final contents = SizedBox(
      height: 26,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Sp.xs,
          children: [
            Icon(icon, size: Density.iconSm, color: p.textMuted),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
              ),
            ),
          ],
        ),
      ),
    );
    return Ink(
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: onTap,
        borderRadius: BorderRadius.circular(Rad.sm),
        hoverColor: p.hover,
        child: contents,
      ),
    );
  }
}

/// Search, toggle and create tags for a note.
class TagPickerDialog extends ConsumerStatefulWidget {
  const TagPickerDialog({super.key, required this.noteId});
  final String noteId;

  @override
  ConsumerState<TagPickerDialog> createState() => _TagPickerDialogState();
}

class _TagPickerDialogState extends ConsumerState<TagPickerDialog> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _query.trim();
    if (name.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final notifier = ref.read(libraryProvider.notifier);
    final existing = ref.read(libraryProvider).tagByName(name);
    final tag = existing ?? notifier.createTag(name);
    final note = ref.read(noteProvider(widget.noteId));
    if (note != null && !note.tagIds.contains(tag.id)) {
      notifier.toggleTag(widget.noteId, tag.id);
    }
    _controller.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    ref.watch(libraryProvider.select((l) => l.tags));
    final lib = ref.read(libraryProvider);
    final note = ref.watch(noteProvider(widget.noteId));
    final q = _query.trim().toLowerCase();
    final matches = lib.tags
        .where((t) => q.isEmpty || t.name.toLowerCase().contains(q))
        .toList();
    final exact = lib.tagByName(_query.trim()) != null;

    return AppDialog(
      icon: LucideIcons.tag,
      title: context.tr('Tags'),
      width: 400,
      height: 480,
      scrollable: false,
      bodyPadding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.md),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              hintText: context.tr('Search or create a tag'),
              prefixIcon: Icon(
                LucideIcons.search,
                size: 18,
                color: p.textMuted,
              ),
            ),
            onChanged: (v) => setState(() => _query = v),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: Sp.sm),
          Expanded(
            child: ListView(
              children: [
                if (_query.trim().isNotEmpty && !exact)
                  DialogListItem(
                    leading: Icon(LucideIcons.circlePlus, color: p.accent),
                    title: Text(
                      context.tr('Create "{name}"', {'name': _query.trim()}),
                    ),
                    titleStyle: TextStyle(color: p.accent),
                    onTap: _submit,
                  ),
                if (matches.isEmpty && _query.trim().isEmpty)
                  SizedBox(
                    height: 200,
                    child: DialogEmptyState(
                      icon: LucideIcons.tag,
                      message: context.tr('Search or create a tag'),
                    ),
                  ),
                for (final t in matches)
                  Builder(
                    builder: (context) {
                      final on = note?.tagIds.contains(t.id) ?? false;
                      return DialogListItem(
                        selected: on,
                        leading: TagGlyph(
                          spec: t.icon,
                          color: Color(t.colorValue),
                          size: t.icon == null ? 20 : Density.icon,
                        ),
                        title: Text(t.name),
                        trailing: SizedBox(
                          width: 20,
                          height: 20,
                          child: AppCheckbox(
                            value: on,
                            onChanged: (_) => ref
                                .read(libraryProvider.notifier)
                                .toggleTag(widget.noteId, t.id),
                          ),
                        ),
                        onTap: () => ref
                            .read(libraryProvider.notifier)
                            .toggleTag(widget.noteId, t.id),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Done')),
        ),
      ],
    );
  }
}
