import '../../core/widgets/app_menu_item.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';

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
import '../../core/widgets/kit/text_menu.dart';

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

  /// Space between the row's start and its first icon.
  static const leading = Sp.sm;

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
    void browse(NavFilter filter) {
      ref.read(navFilterProvider.notifier).select(filter);
      final compact = MediaQuery.sizeOf(context).width < Breakpoints.compact;
      if (compact ||
          !ref.read(noteListVisibleProvider) ||
          ref.read(focusModeProvider)) {
        ref.read(notesOverviewProvider.notifier).set(true);
      }
      if (compact) Navigator.maybePop(context);
    }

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
      if (id == null ||
          !context.mounted ||
          ref.read(noteProvider(noteId))?.trashed != false) {
        return;
      }
      if (id == '__new__') {
        final name = await promptText(
          context,
          title: context.tr('New notebook'),
          hint: context.tr('Notebook name'),
          confirmLabel: context.tr('Create'),
        );
        if (name != null &&
            context.mounted &&
            ref.read(noteProvider(noteId))?.trashed == false) {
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
            onTap: () => browse(NavFilter.notebook(nb.id)),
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
          onTap: note.trashed ? null : pickNotebook,
        ),
        PopupMenuButton<NoteStatus>(
          enabled: !note.trashed,
          borderRadius: BorderRadius.circular(Rad.md),
          tooltip: context.tr('Status'),
          onSelected: (s) {
            if (ref.read(noteProvider(noteId))?.trashed == false) {
              notifier.setStatus(noteId, s);
            }
          },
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
              onTap: () => browse(NavFilter.tag(id)),
              onRemove: note.trashed
                  ? null
                  : () => notifier.toggleTag(noteId, id),
            ),
        _MetaButton(
          icon: LucideIcons.plus,
          label: note.tagIds.isEmpty
              ? context.tr('Add Tags')
              : context.tr('Tag'),
          onTap: note.trashed
              ? null
              : () => showAppDialog<void>(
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
        padding: const EdgeInsets.symmetric(horizontal: NoteMetaBar.leading),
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
  final _scroll = ScrollController();
  final _highlightedRow = GlobalKey();
  String _query = '';
  int _highlight = 0;

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _create() {
    final name = _query.trim();
    if (name.isEmpty ||
        ref.read(noteProvider(widget.noteId))?.trashed != false) {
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
    _setQuery('');
  }

  void _setQuery(String value) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _query = value;
      _highlight = 0;
    });
  }

  void _toggleTag(String id) {
    if (ref.read(noteProvider(widget.noteId))?.trashed != false) return;
    ref.read(libraryProvider.notifier).toggleTag(widget.noteId, id);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    ref.watch(libraryProvider.select((l) => l.tags));
    final lib = ref.read(libraryProvider);
    final note = ref.watch(noteProvider(widget.noteId));
    final q = _query.trim().toLowerCase();
    final exact = lib.tagByName(_query.trim());
    final matches = [
      ?exact,
      for (final tag in lib.tags)
        if (tag.id != exact?.id && tag.name.toLowerCase().contains(q)) tag,
    ];
    final canCreate = q.isNotEmpty && exact == null;
    final canEdit = note?.trashed == false;
    final count = matches.length + (canCreate ? 1 : 0);
    final highlight = count == 0 ? 0 : _highlight.clamp(0, count - 1);
    void move(int delta) {
      if (count == 0) return;
      final next = (highlight + delta) % count;
      setState(() => _highlight = next);
      if (_scroll.hasClients) {
        if (next == 0) {
          _scroll.jumpTo(0);
        } else if (next == count - 1) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_highlightedRow.currentContext case final row?) {
          Scrollable.ensureVisible(
            row,
            alignmentPolicy: delta < 0
                ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
                : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
      });
    }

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
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  move(1),
            },
            child: TextField(
              contextMenuBuilder: fieldMenu,
              controller: _controller,
              autofocus: true,
              enabled: canEdit,
              decoration: InputDecoration(
                hintText: context.tr('Search or create a tag'),
                prefixIcon: Icon(
                  LucideIcons.search,
                  size: 18,
                  color: p.textMuted,
                ),
              ),
              onChanged: _setQuery,
              onEditingComplete: _controller.clearComposing,
              onSubmitted: (_) {
                if (highlight < matches.length) {
                  _toggleTag(matches[highlight].id);
                } else if (canCreate) {
                  _create();
                } else {
                  Navigator.pop(context);
                }
              },
            ),
          ),
          const SizedBox(height: Sp.sm),
          Expanded(
            child: ListView(
              controller: _scroll,
              children: [
                if (matches.isEmpty && _query.trim().isEmpty)
                  SizedBox(
                    height: 200,
                    child: DialogEmptyState(
                      icon: LucideIcons.tag,
                      message: context.tr('Search or create a tag'),
                    ),
                  ),
                for (final (index, t) in matches.indexed)
                  Builder(
                    builder: (context) {
                      final on = note?.tagIds.contains(t.id) ?? false;
                      return DialogListItem(
                        key: index == highlight ? _highlightedRow : null,
                        selected: canEdit && index == highlight,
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
                            onChanged: canEdit ? (_) => _toggleTag(t.id) : null,
                          ),
                        ),
                        onTap: canEdit ? () => _toggleTag(t.id) : null,
                      );
                    },
                  ),
                if (canCreate)
                  DialogListItem(
                    key: highlight == matches.length ? _highlightedRow : null,
                    selected: canEdit && highlight == matches.length,
                    leading: Icon(LucideIcons.circlePlus, color: p.accent),
                    title: Text(
                      context.tr('Create "{name}"', {'name': _query.trim()}),
                    ),
                    titleStyle: TextStyle(color: p.accent),
                    trailing: const SizedBox.shrink(),
                    onTap: canEdit ? _create : null,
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
