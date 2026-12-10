// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/actions.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/time_ago.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/kit/button.dart';
import '../../core/widgets/window_frame.dart';
import '../../data/models/note.dart';
import '../dialogs/dialogs.dart';
import 'canvas_painters.dart';
import 'canvas_templates.dart';

/// The Canvas page: templates to start from and the user's canvases, with a
/// search box and a right-click menu on every canvas.
class CanvasHome extends ConsumerStatefulWidget {
  const CanvasHome({super.key, required this.onNavigation, this.onOpen});
  final VoidCallback onNavigation;
  final VoidCallback? onOpen;

  @override
  ConsumerState<CanvasHome> createState() => _CanvasHomeState();
}

class _CanvasHomeState extends ConsumerState<CanvasHome> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _create(CanvasTemplate template) {
    createNoteInContext(
      ProviderScope.containerOf(context),
      kind: NoteKind.canvas,
      title: template == CanvasTemplate.blank
          ? context.tr('Untitled canvas')
          : context.tr(template.label),
      body: template.build(context.tr).encode(),
    );
    widget.onOpen?.call();
  }

  void _open(Note note) {
    ref.read(openNoteProvider.notifier).open(note.id);
    widget.onOpen?.call();
  }

  Future<void> _rename(Note note) async {
    final name = await promptText(
      context,
      title: context.tr('Rename canvas'),
      initial: note.displayTitle,
      hint: context.tr('Canvas name'),
    );
    if (name == null || !mounted) return;
    ref.read(libraryProvider.notifier).updateContent(note.id, title: name);
  }

  void _trash(Note note) {
    final lib = ref.read(libraryProvider.notifier);
    lib.trash(note.id);
    showToast(
      context,
      context.tr('Moved to trash'),
      actionLabel: context.tr('Undo'),
      onAction: () => lib.restore(note.id),
    );
  }

  Future<void> _menu(Note note, Offset at) async {
    final p = context.palette;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    PopupMenuItem<String> item(
      String value,
      IconData icon,
      String label, {
      bool danger = false,
    }) => AppMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(
            icon,
            size: Density.icon,
            color: danger ? p.danger : p.textMuted,
          ),
          const SizedBox(width: Sp.sm + 2),
          Text(
            context.tr(label),
            style: danger ? TextStyle(color: p.danger) : null,
          ),
        ],
      ),
    );
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(at) & Size.zero,
        Offset.zero & overlay.size,
      ),
      constraints: const BoxConstraints(minWidth: 200),
      items: [
        item('open', LucideIcons.externalLink, 'Open'),
        item('rename', LucideIcons.pencil, 'Rename'),
        item('duplicate', LucideIcons.copy, 'Duplicate'),
        const PopupMenuDivider(),
        item('trash', LucideIcons.trash2, 'Move to trash', danger: true),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'open':
        _open(note);
      case 'rename':
        await _rename(note);
      case 'duplicate':
        ref.read(libraryProvider.notifier).duplicate(note.id);
      case 'trash':
        _trash(note);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final notes = ref.watch(visibleNotesProvider);
    final library = ref.watch(libraryProvider);
    final query = ref.watch(searchTextProvider);
    if (_search.text != query &&
        !ref.read(searchTextProvider.notifier).pending) {
      _search.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    final searching = query.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WindowDragArea(
          child: Container(
            height: Density.toolbar,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.separator)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: Sp.md),
            child: LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  AppIconButton(
                    icon: LucideIcons.panelLeft,
                    tooltip: context.tr('Toggle sidebar'),
                    onPressed: widget.onNavigation,
                  ),
                  const SizedBox(width: Sp.xs),
                  Icon(LucideIcons.shapes, size: Density.icon, color: p.accent),
                  const SizedBox(width: Sp.sm),
                  // One expanding slot for title + count, so the button sits
                  // flush right (a Flexible next to a Spacer splits the room).
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            context.tr('Canvas'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: Fs.body,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: Sp.sm),
                        Text(
                          '${notes.length}',
                          key: const ValueKey('canvas-home-count'),
                          style: TextStyle(
                            color: p.textFaint,
                            fontSize: Fs.small,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Sp.sm),
                  AppButton.primary(
                    key: const ValueKey('canvas-home-new'),
                    label: c.maxWidth < 420 ? null : context.tr('New canvas'),
                    leadingIcon: LucideIcons.plus,
                    onPressed: () => _create(CanvasTemplate.blank),
                  ),
                  const CaptionSpace(),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: LayoutBuilder(
                builder: (context, c) {
                  final gutter = c.maxWidth < 560 ? Sp.lg : Sp.xxl;
                  return ListView(
                    padding: EdgeInsets.fromLTRB(gutter, Sp.lg, gutter, Sp.xxl),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          width: 480,
                          child: AppSearchField(
                            key: const ValueKey('canvas-home-search'),
                            primary: true,
                            hint: context.tr('Search canvases'),
                            controller: _search,
                            focusNode: ref.watch(filterFocusProvider),
                            onChanged: ref
                                .read(searchTextProvider.notifier)
                                .debounce,
                            trailing: query.isEmpty
                                ? null
                                : AppIconButton(
                                    tooltip: context.tr('Clear filter'),
                                    onPressed: () => ref
                                        .read(searchTextProvider.notifier)
                                        .set(''),
                                    icon: LucideIcons.x,
                                  ),
                          ),
                        ),
                      ),
                      if (!searching) ...[
                        const SizedBox(height: Sp.xl),
                        _heading(context, 'Start from a template'),
                        const SizedBox(height: Sp.md),
                        _templates(),
                      ],
                      const SizedBox(height: Sp.xl),
                      _heading(
                        context,
                        searching ? 'Search results' : 'Your canvases',
                      ),
                      const SizedBox(height: Sp.md),
                      if (notes.isEmpty)
                        _empty(searching)
                      else
                        GridView.builder(
                          physics: const NeverScrollableScrollPhysics(),
                          shrinkWrap: true,
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 300,
                                mainAxisExtent: 196,
                                mainAxisSpacing: Sp.md,
                                crossAxisSpacing: Sp.md,
                              ),
                          itemCount: notes.length,
                          itemBuilder: (context, index) {
                            final note = notes[index];
                            final document = note.canvas;
                            final notebook = library.notebook(note.notebookId);
                            final place = notebook?.isInbox == true
                                ? context.tr('General')
                                : notebook?.name ?? context.tr('No notebook');
                            return _CanvasHomeCard(
                              key: ValueKey('canvas-card-${note.id}'),
                              title: note.displayTitle,
                              detail: '$place · ${timeAgo(note.updatedAt)}',
                              preview: document == null
                                  ? Center(
                                      child: Icon(
                                        note.isLocked
                                            ? LucideIcons.lock
                                            : LucideIcons.fileWarning,
                                        color: p.textFaint,
                                      ),
                                    )
                                  : CanvasThumbnail(document),
                              onTap: () => _open(note),
                              onMenu: (at) => _menu(note, at),
                            );
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _templates() => LayoutBuilder(
    builder: (context, c) {
      final columns = c.maxWidth >= 800
          ? 5
          : c.maxWidth >= 490
          ? 3
          : 2;
      final width = (c.maxWidth - (columns - 1) * Sp.md) / columns;
      return Wrap(
        spacing: Sp.md,
        runSpacing: Sp.md,
        children: [
          for (final template in CanvasTemplate.values)
            SizedBox(
              width: width,
              child: _CanvasHomeCard(
                key: ValueKey('canvas-template-${template.name}'),
                title: context.tr(template.label),
                preview: template == CanvasTemplate.blank
                    ? Center(
                        child: Icon(
                          LucideIcons.plus,
                          size: 22,
                          color: context.palette.textFaint,
                        ),
                      )
                    : CanvasThumbnail(template.build(context.tr)),
                onTap: () => _create(template),
              ),
            ),
        ],
      );
    },
  );

  Widget _empty(bool searching) {
    final p = context.palette;
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.all(Sp.xxl),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(Rad.lg),
      ),
      child: Column(
        children: [
          Icon(
            searching ? LucideIcons.searchX : LucideIcons.shapes,
            size: 24,
            color: p.textFaint,
          ),
          const SizedBox(height: Sp.sm),
          Text(
            context.tr(
              searching ? 'No canvases match your search' : 'No canvases yet',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _heading(BuildContext context, String label) => Text(
    context.tr(label),
    style: TextStyle(
      color: context.palette.text,
      fontSize: Fs.body,
      fontWeight: FontWeight.w600,
    ),
  );
}

class _CanvasHomeCard extends StatefulWidget {
  const _CanvasHomeCard({
    super.key,
    required this.title,
    required this.preview,
    required this.onTap,
    this.detail,
    this.onMenu,
  });
  final String title;
  final String? detail;
  final Widget preview;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onMenu;

  @override
  State<_CanvasHomeCard> createState() => _CanvasHomeCardState();
}

class _CanvasHomeCardState extends State<_CanvasHomeCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final detail = widget.detail;
    final onMenu = widget.onMenu;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onSecondaryTapUp: onMenu == null
            ? null
            : (d) => onMenu(d.globalPosition),
        onLongPressStart: onMenu == null
            ? null
            : (d) => onMenu(d.globalPosition),
        child: AnimatedContainer(
          duration: Motion.fast,
          height: detail == null ? 130 : 196,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.bgSecondary,
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(color: _hover ? p.borderBtnHover : p.border),
            boxShadow: _hover ? p.shadowXs : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: IgnorePointer(child: widget.preview)),
              Divider(height: 1, color: p.border),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  Sp.md,
                  Sp.sm,
                  onMenu == null ? Sp.md : Sp.xs,
                  Sp.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.text,
                              fontSize: Fs.small,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (detail != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.textMuted,
                                fontSize: Fs.micro,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (onMenu != null)
                      AnimatedOpacity(
                        duration: Motion.fast,
                        opacity: _hover ? 1 : 0,
                        child: Builder(
                          builder: (anchor) => AppIconButton(
                            icon: LucideIcons.ellipsis,
                            tooltip: context.tr('More'),
                            onPressed: () {
                              final box =
                                  anchor.findRenderObject()! as RenderBox;
                              onMenu(
                                box.localToGlobal(
                                  box.size.bottomLeft(Offset.zero),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
