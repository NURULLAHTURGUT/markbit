// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../application/library_notifier.dart';
import '../../application/providers.dart';
import '../../application/ui_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/app_search_field.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../data/models/library_models.dart';
import '../dialogs/dialogs.dart';
import 'templates_dialog.dart';

/// All note templates, each with a small picture of the note it makes.
class TemplatesPage extends ConsumerStatefulWidget {
  const TemplatesPage({super.key});

  @override
  ConsumerState<TemplatesPage> createState() => _TemplatesPageState();
}

class _TemplatesPageState extends ConsumerState<TemplatesPage> {
  String _query = '';

  void _use(NoteTemplate template) {
    final note = ref
        .read(libraryProvider.notifier)
        .createFromTemplate(template);
    if (note != null) ref.read(openNoteProvider.notifier).open(note.id);
  }

  Future<void> _preview(NoteTemplate template) async {
    final use = await showTemplatePreview(
      context,
      template,
      templatePreview(context, ref.read(libraryProvider), template),
      confirmLabel: context.tr('New note'),
    );
    if (use && mounted) _use(template);
  }

  Future<void> _delete(NoteTemplate template) async {
    final ok = await confirmAction(
      context,
      title: context.tr('Delete template "{name}"?', {'name': template.name}),
      message: context.tr('Notes created from it are not affected.'),
    );
    if (ok && mounted) {
      ref.read(libraryProvider.notifier).deleteTemplate(template.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(libraryProvider.select((l) => l.templates));
    ref.watch(libraryProvider.select((l) => l.notebooks));
    final library = ref.read(libraryProvider);
    final matches = matchingTemplates(templates, _query);
    return AppDialog(
      icon: LucideIcons.layoutTemplate,
      title: context.tr('Note templates'),
      pageWidth: 1200,
      scrollable: false,
      headerActions: [
        PageAction(
          key: const ValueKey('template-new'),
          icon: LucideIcons.plus,
          label: context.tr('New template'),
          onPressed: () => editTemplate(context, ref, null),
        ),
      ],
      content: templates.isEmpty
          ? DialogEmptyState(
              icon: LucideIcons.layoutTemplate,
              message: context.tr(
                'No templates yet. Create one here, or save a note as a template from its menu.',
              ),
              actionLabel: context.tr('New template'),
              onAction: () => editTemplate(context, ref, null),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: AppSearchField(
                      hint: context.tr('Search'),
                      onChanged: (query) => setState(() => _query = query),
                    ),
                  ),
                ),
                const SizedBox(height: Sp.lg),
                Expanded(
                  child: matches.isEmpty
                      ? DialogEmptyState(
                          icon: LucideIcons.searchX,
                          message: context.tr('No results'),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.only(bottom: Sp.lg),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 300,
                                mainAxisExtent: 264,
                                mainAxisSpacing: Sp.lg,
                                crossAxisSpacing: Sp.lg,
                              ),
                          itemCount: matches.length,
                          itemBuilder: (context, i) =>
                              _card(context, library, matches[i]),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _card(BuildContext context, Library library, NoteTemplate template) {
    final p = context.palette;
    return AppPressable(
      key: ValueKey('template-${template.id}'),
      onTap: () => _use(template),
      semanticLabel: '${context.tr('New note')}: ${template.name}',
      builder: (context, state) => AppFocusRing(
        visible: state.focused,
        radius: Rad.lg,
        color: p.focusRing,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.bgPrimary,
            borderRadius: BorderRadius.circular(Rad.lg),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Rad.lg),
            border: Border.all(
              color: state.hover ? p.borderBtnHover : p.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Thumbnail(
                  template: template,
                  content: templatePreview(context, library, template),
                ),
              ),
              Divider(height: 1, color: p.separator),
              Container(
                height: 44,
                // Never null: the row would get a new parent on hover and
                // drop the menu that is open in it.
                color: state.hover ? p.hover : Colors.transparent,
                padding: const EdgeInsets.only(left: Sp.md, right: Sp.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        template.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.text,
                          fontSize: Fs.small,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _menu(context, template),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menu(BuildContext context, NoteTemplate template) {
    final p = context.palette;
    return SizedBox.square(
      dimension: Density.controlSm,
      child: PopupMenuButton<String>(
        key: ValueKey('template-menu-${template.id}'),
        tooltip: context.tr('Template options'),
        borderRadius: BorderRadius.circular(Rad.md),
        padding: EdgeInsets.zero,
        icon: Icon(
          LucideIcons.ellipsis,
          size: Density.icon,
          color: p.textMuted,
        ),
        onSelected: (value) {
          switch (value) {
            case 'preview':
              _preview(template);
            case 'edit':
              editTemplate(context, ref, template);
            case 'delete':
              _delete(template);
          }
        },
        itemBuilder: (context) => [
          for (final (value, icon, label, color) in [
            ('preview', LucideIcons.eye, 'Preview', null),
            ('edit', LucideIcons.pencil, 'Edit template', null),
            ('delete', LucideIcons.trash2, 'Delete template', p.danger),
          ])
            AppMenuItem(
              value: value,
              child: Row(
                spacing: Sp.sm,
                children: [
                  Icon(icon, size: Density.icon, color: color ?? p.textMuted),
                  Flexible(
                    child: Text(
                      context.tr(label),
                      style: TextStyle(color: color),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The top of the note a template makes, drawn smaller than life.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.template, required this.content});

  final NoteTemplate template;
  final ({String title, String body}) content;

  static const _scale = .7;

  /// More lines than ever fit; a long template need not be laid out in full.
  static const _lines = 32;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth / _scale;
                return ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: width,
                    maxWidth: width,
                    minHeight: 0,
                    maxHeight: double.infinity,
                    child: Transform.scale(
                      scale: _scale,
                      alignment: Alignment.topLeft,
                      child: ExcludeFocus(
                        child: Padding(
                          padding: const EdgeInsets.all(Sp.xlg),
                          child: TemplateBody(
                            template: template,
                            title: content.title,
                            body: content.body
                                .split('\n')
                                .take(_lines)
                                .join('\n'),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                height: 32,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.bgPrimary.withValues(alpha: 0), p.bgPrimary],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
