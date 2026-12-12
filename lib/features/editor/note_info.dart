// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/kit/button.dart';
import '../../data/models/note.dart';
import '../../domain/markdown_utils.dart';
import '../canvas/canvas_note.dart' show revealCanvasCards;
import 'heading_bookmark_button.dart';

class NoteInfo extends ConsumerStatefulWidget {
  const NoteInfo({
    super.key,
    required this.note,
    required this.body,
    required this.onOpenNote,
  });

  final Note note;
  final String body;
  final ValueChanged<String> onOpenNote;

  @override
  ConsumerState<NoteInfo> createState() => _NoteInfoState();
}

class _NoteInfoState extends ConsumerState<NoteInfo> {
  bool _mentionsExpanded = false;

  @override
  void didUpdateWidget(NoteInfo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note.id != widget.note.id) _mentionsExpanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final library = ref.watch(libraryProvider);
    final note = widget.note;
    final body = widget.body;
    final progress = taskProgress(body);
    final backlinks = library.backlinkReferencesTo(note).toList();
    final outgoing = library.outgoingLinksFrom(note, body: body);
    final mentions = _mentionsExpanded
        ? library.unlinkedMentionsTo(note).take(50).toList()
        : const [];
    final notebook = library.notebook(note.notebookId);
    final headings =
        note.isLocked || note.trashed || note.kind != NoteKind.markdown
        ? const <Heading>[]
        : extractHeadings(body);
    final canvases = library.canvasReferencesTo(note).toList();
    final dates = MaterialLocalizations.of(context);
    final words = wordCount(body);
    final lines = '\n'.allMatches(body).length + 1;
    final minutes = (words / 200).ceil();
    final created = note.createdAt.toLocal();
    final updated = note.updatedAt.toLocal();
    String formatTimestamp(DateTime dt) =>
        '${dates.formatShortDate(dt)} ${dates.formatTimeOfDay(TimeOfDay.fromDateTime(dt))}';
    final info = <(String, String, IconData)>[
      (context.tr('Created'), formatTimestamp(created), LucideIcons.calendar),
      (context.tr('Updated'), formatTimestamp(updated), LucideIcons.clock),
      (
        context.tr('Notebook'),
        notebook?.isInbox == true
            ? context.tr('General')
            : notebook?.name ?? context.tr('No notebook'),
        LucideIcons.folder,
      ),
      (
        context.tr('Reading time'),
        context.tr('{n} min', {'n': dates.formatDecimal(minutes)}),
        LucideIcons.bookOpen,
      ),
      (context.tr('Lines'), dates.formatDecimal(lines), LucideIcons.alignLeft),
      ('ID', note.id, LucideIcons.hash),
    ];

    return ListView(
      shrinkWrap: true,
      primary: false,
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: const EdgeInsets.all(Sp.sm),
          child: Row(
            spacing: Sp.sm,
            children: [
              _StatTile(
                label: context.tr('Words'),
                value: dates.formatDecimal(words),
              ),
              _StatTile(
                label: context.tr('Characters'),
                value: dates.formatDecimal(body.length),
              ),
              _StatTile(
                label: context.tr('Tasks done'),
                value: '${progress.done}/${progress.total}',
              ),
            ],
          ),
        ),
        if (headings.isNotEmpty) ...[
          Divider(height: 1, color: p.separator),
          ExpansionTile(
            dense: true,
            title: Text(
              context.tr('Headings'),
              style: TextStyle(
                color: p.text,
                fontSize: Fs.small,
                fontWeight: FontWeight.w600,
              ),
            ),
            leading: Icon(LucideIcons.listTree, size: 16, color: p.textMuted),
            children: [
              for (final h in headings)
                _InspectorRow(
                  label: h.text,
                  icon: LucideIcons.heading,
                  action: HeadingBookmarkButton(
                    noteId: note.id,
                    heading: h,
                    headings: headings,
                  ),
                ),
            ],
          ),
        ],
        Divider(height: 1, color: p.separator),
        for (final (label, value, icon) in info)
          _InspectorRow(icon: icon, label: label, value: value),
        Divider(height: 1, color: p.separator),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.xs),
          child: Text(
            context.tr('Backlinks'),
            style: TextStyle(
              color: p.text,
              fontSize: Fs.small,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (backlinks.isEmpty && canvases.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.lg,
              vertical: Sp.xs,
            ),
            child: Text(
              context.tr('No backlinks'),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ),
        for (final source in canvases)
          _InspectorRow(
            label: source.displayTitle,
            icon: LucideIcons.shapes,
            excerpt: context.tr('Canvas'),
            onTap: () {
              final scope = ProviderScope.containerOf(context);
              widget.onOpenNote(source.id);
              revealCanvasCards(scope, source.id, {note.id});
            },
          ),
        for (final linked in backlinks)
          _InspectorRow(
            label: linked.note.displayTitle,
            icon: LucideIcons.arrowUpLeft,
            excerpt: linked.excerpt,
            onTap: () {
              ref
                  .read(libraryProvider.notifier)
                  .queueReveal(linked.note.id, linked.start, linked.end);
              widget.onOpenNote(linked.note.id);
            },
          ),
        const SizedBox(height: Sp.sm),
        Divider(height: 1, color: p.separator),
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.lg, Sp.md, Sp.lg, Sp.xs),
          child: Text(
            context.tr('Outgoing links'),
            style: TextStyle(
              color: p.text,
              fontSize: Fs.small,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (outgoing.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.lg,
              vertical: Sp.xs,
            ),
            child: Text(
              context.tr('No outgoing links'),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ),
        for (final target in outgoing)
          _InspectorRow(
            label: target.displayTitle,
            icon: LucideIcons.arrowUpRight,
            onTap: () => widget.onOpenNote(target.id),
          ),
        const SizedBox(height: Sp.sm),
        Divider(height: 1, color: p.separator),
        Semantics(
          expanded: _mentionsExpanded,
          child: _InspectorRow(
            label: context.tr('Unlinked mentions'),
            icon: _mentionsExpanded
                ? LucideIcons.chevronDown
                : LucideIcons.chevronRight,
            onTap: () => setState(() => _mentionsExpanded = !_mentionsExpanded),
          ),
        ),
        if (_mentionsExpanded && mentions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Sp.lg,
              vertical: Sp.xs,
            ),
            child: Text(
              context.tr('No unlinked mentions'),
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
          ),
        for (final mention in mentions)
          _InspectorRow(
            label: mention.note.displayTitle,
            icon: LucideIcons.arrowUpLeft,
            excerpt: mention.excerpt,
            onTap: () {
              ref
                  .read(libraryProvider.notifier)
                  .queueReveal(mention.note.id, mention.start, mention.end);
              widget.onOpenNote(mention.note.id);
            },
            action: AppButton.secondary(
              label: context.tr('Link'),
              size: AppButtonSize.xs,
              onPressed: () => ref
                  .read(libraryProvider.notifier)
                  .linkMention(mention.note.id, note.id),
            ),
          ),
      ],
    );
  }
}

class _InspectorRow extends StatelessWidget {
  const _InspectorRow({
    required this.label,
    this.onTap,
    this.value,
    this.icon,
    this.excerpt,
    this.action,
  });

  final String label;
  final VoidCallback? onTap;
  final String? value;
  final IconData? icon;
  final String? excerpt;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: WidgetStateMouseCursor.clickable,
        onTap: onTap,
        hoverColor: p.menuHover,
        borderRadius: BorderRadius.circular(Rad.sm),
        child: Container(
          constraints: const BoxConstraints(minHeight: Density.controlSm),
          padding: EdgeInsets.symmetric(
            horizontal: Sp.lg,
            vertical: excerpt == null ? 0 : Sp.xs,
          ),
          child: Row(
            spacing: Sp.sm,
            children: [
              if (icon != null)
                Icon(icon, size: Density.icon, color: p.textMuted),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: value != null ? p.text : p.textMuted,
                        fontSize: Fs.small,
                      ),
                    ),
                    if (excerpt case final text?)
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: Fs.caption,
                        ),
                      ),
                  ],
                ),
              ),
              if (value case final text?)
                Expanded(
                  child: Text(
                    text,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
                  ),
                ),
              ?action,
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(Sp.sm),
        decoration: Squircle.decoration(Rad.md, color: p.fill),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Sp.xs,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.textMuted, fontSize: Fs.caption),
            ),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.text,
                fontSize: Fs.body,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
