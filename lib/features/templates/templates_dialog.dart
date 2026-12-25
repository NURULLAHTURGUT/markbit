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
import '../../core/theme/app_theme.dart';
import '../../domain/markdown_utils.dart';
import '../../domain/template_variables.dart';
import '../../domain/search_query.dart';
import '../../core/widgets/safe_markdown_image.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../editor/preview/markdown_render.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_search_field.dart';
import '../../data/models/library_models.dart';
import '../../data/models/note.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/select.dart';
import '../../core/widgets/kit/text_menu.dart';

/// Asks for a template and puts its text into the note being edited.
Future<void> showTemplatePicker(BuildContext context) async {
  final container = ProviderScope.containerOf(context);
  final target = container.read(templateTargetProvider);
  if (target == null) return;
  final template = await showAppDialog<NoteTemplate>(
    context: context,
    builder: (_) => _TemplatePicker(target: target),
  );
  if (template != null && context.mounted) {
    container.read(templateInsertionProvider.notifier).insert(target, template);
  }
}

/// Templates whose name, title or text contains [query].
List<NoteTemplate> matchingTemplates(
  List<NoteTemplate> templates,
  String query,
) {
  final needle = foldSearch(query.trim());
  return [
    for (final template in templates)
      if (needle.isEmpty ||
          foldSearch(template.name).contains(needle) ||
          foldSearch(template.title).contains(needle) ||
          foldSearch(template.body).contains(needle))
        template,
  ];
}

/// [template] with its variables filled in, as it would look in a note in
/// [notebookId]. [title] is the title of the note it goes into, if any.
({String title, String body}) templatePreview(
  BuildContext context,
  Library library,
  NoteTemplate template, {
  String? title,
  String? notebookId,
}) {
  final notebook =
      library.notebook(notebookId) ??
      library.notebook(template.notebookId) ??
      library.inbox;
  final now = DateTime.now();
  TemplateContext variables(String title) => TemplateContext(
    title: title,
    now: now,
    language: Localizations.localeOf(context).languageCode,
    notebook: notebook.isInbox ? context.tr('General') : notebook.name,
  );
  final name =
      title ??
      expandTemplate(template.title, variables(template.name)).text.trim();
  return (
    title: name,
    body: expandTemplate(template.body, variables(name)).text,
  );
}

/// The text of a template as it will look in a note.
class TemplateBody extends StatelessWidget {
  const TemplateBody({
    super.key,
    required this.template,
    required this.title,
    required this.body,
  });

  final NoteTemplate template;
  final String title, body;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title.isNotEmpty) ...[
        Text(
          title,
          style: TextStyle(
            fontSize: Fs.headline,
            fontWeight: FontWeight.w600,
            color: context.palette.text,
          ),
        ),
        const SizedBox(height: Sp.lg),
      ],
      MarkdownBody(
        data: body,
        styleSheet: markdownStyleSheet(context),
        imageBuilder: (uri, title, alt) {
          final data = uri.scheme == 'attachment'
              ? template.images[uri.path]
              : null;
          return safeMarkdownImage(
            data == null ? uri : Uri.tryParse(data) ?? uri,
            title,
            alt,
          );
        },
      ),
    ],
  );
}

/// Shows [template] in full; true when the user wants to use it.
Future<bool> showTemplatePreview(
  BuildContext context,
  NoteTemplate template,
  ({String title, String body}) content, {
  required String confirmLabel,
}) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        width: 740,
        height: 620,
        icon: LucideIcons.layoutTemplate,
        title: template.name,
        subtitle: context.tr('Preview'),
        content: SelectionArea(
          contextMenuBuilder: selectionMenu,
          child: TemplateBody(
            template: template,
            title: content.title,
            body: content.body,
          ),
        ),
        actions: [
          const DialogCancelButton(),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ) ??
    false;

/// Edits [template], or makes a new one when it is null.
Future<void> editTemplate(
  BuildContext context,
  WidgetRef ref,
  NoteTemplate? template,
) async {
  final library = ref.read(libraryProvider.notifier);
  final result = await showAppDialog<NoteTemplate>(
    context: context,
    builder: (_) => _TemplateEditor(template: template),
  );
  if (result == null) return;
  library.saveTemplate(
    id: result.id.isEmpty ? null : result.id,
    name: result.name,
    title: result.title,
    body: result.body,
    notebookId: result.notebookId,
    tagIds: result.tagIds,
    images: result.images,
    attachments: result.attachments,
  );
}

class _TemplatePicker extends ConsumerStatefulWidget {
  const _TemplatePicker({required this.target});

  /// The note the template goes into.
  final String target;

  @override
  ConsumerState<_TemplatePicker> createState() => _TemplatePickerState();
}

class _TemplatePickerState extends ConsumerState<_TemplatePicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(libraryProvider.select((l) => l.templates));
    final matches = matchingTemplates(templates, _query);
    return AppDialog(
      icon: LucideIcons.layoutTemplate,
      title: context.tr('Insert template…'),
      width: 640,
      height: 560,
      scrollable: false,
      bodyPadding: const EdgeInsets.all(Sp.md),
      content: Column(
        children: [
          AppSearchField(
            primary: true,
            hint: context.tr('Search'),
            autofocus: true,
            onChanged: (query) => setState(() => _query = query),
            onSubmitted: (_) {
              if (matches.length == 1) Navigator.pop(context, matches.single);
            },
          ),
          const SizedBox(height: Sp.sm),
          Expanded(
            child: matches.isEmpty
                ? DialogEmptyState(
                    icon: LucideIcons.searchX,
                    message: context.tr('No results'),
                  )
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (context, i) => _row(context, matches[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, NoteTemplate template) {
    return DialogListItem(
      leading: const Icon(LucideIcons.layoutTemplate),
      title: Text(template.name),
      titleStyle: const TextStyle(fontWeight: FontWeight.w600),
      subtitle: Text(
        makeSnippet(template.body),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => Navigator.pop(context, template),
      trailing: AppIconButton(
        key: ValueKey('template-preview-${template.id}'),
        icon: LucideIcons.eye,
        tooltip: context.tr('Preview'),
        onPressed: () => _preview(template),
      ),
    );
  }

  Future<void> _preview(NoteTemplate template) async {
    final library = ref.read(libraryProvider);
    final Note? note = library.notes[widget.target];
    final use = await showTemplatePreview(
      context,
      template,
      templatePreview(
        context,
        library,
        template,
        title: note?.title,
        notebookId: note?.notebookId,
      ),
      confirmLabel: context.tr('Insert'),
    );
    if (use && mounted) Navigator.pop(context, template);
  }
}

class _TemplateEditor extends ConsumerStatefulWidget {
  const _TemplateEditor({this.template});
  final NoteTemplate? template;

  @override
  ConsumerState<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends ConsumerState<_TemplateEditor> {
  late final _name = TextEditingController(text: widget.template?.name ?? '');
  late final _title = TextEditingController(text: widget.template?.title ?? '');
  late final _body = TextEditingController(text: widget.template?.body ?? '');

  late String? _notebookId = widget.template?.notebookId;
  late final Set<String> _tags = (widget.template?.tagIds ?? []).toSet();
  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final lib = ref.watch(libraryProvider);
    return AppDialog(
      icon: widget.template == null
          ? LucideIcons.filePlus
          : LucideIcons.notebookPen,
      title: widget.template == null
          ? context.tr('New template')
          : context.tr('Edit template'),
      width: 560,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              contextMenuBuilder: fieldMenu,
              controller: _name,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.tr('Template name'),
              ),
            ),
            const SizedBox(height: Sp.md),
            TextField(
              contextMenuBuilder: fieldMenu,
              controller: _title,
              decoration: InputDecoration(
                labelText: context.tr('Default note title'),
              ),
            ),
            const SizedBox(height: Sp.md),
            TextField(
              contextMenuBuilder: fieldMenu,
              controller: _body,
              minLines: 8,
              maxLines: 14,
              style: AppTheme.mono(size: 12.5, color: p.text),
              decoration: InputDecoration(
                labelText: context.tr('Markdown body'),
                helperText: context.tr(
                  'Variables: {{title}}, {{date}}, {{weekday}}, {{notebook}}, {{cursor}}… (see the list below)',
                ),
              ),
            ),
            Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  context.tr('Available variables'),
                  style: const TextStyle(fontSize: Fs.small),
                ),
                children: [
                  Wrap(
                    spacing: Sp.sm,
                    runSpacing: Sp.sm,
                    children: [
                      for (final (variable, meaning) in templateVariables)
                        Tooltip(
                          message: context.tr(meaning),
                          child: ActionChip(
                            mouseCursor: WidgetStateMouseCursor.clickable,
                            label: Text(
                              variable,
                              style: AppTheme.mono(size: 11.5, color: p.text),
                            ),
                            onPressed: () {
                              // Insert at the caret of the body field.
                              final v = variable.split(' ').first;
                              final sel = _body.selection;
                              final at = sel.isValid
                                  ? sel.start
                                  : _body.text.length;
                              final end = sel.isValid ? sel.end : at;
                              _body.value = TextEditingValue(
                                text: _body.text.replaceRange(at, end, v),
                                selection: TextSelection.collapsed(
                                  offset: at + v.length,
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Sp.sm),
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppSelect<String?>(
              label: context.tr('Default notebook'),
              value: lib.notebook(_notebookId) == null ? null : _notebookId,
              items: [
                AppSelectItem(null, context.tr('Current notebook')),
                for (final n in lib.notebooks) AppSelectItem(n.id, n.name),
              ],
              onChanged: (v) => setState(() => _notebookId = v),
            ),
            const SizedBox(height: Sp.lg),
            if (lib.tags.isNotEmpty) DialogLabel(context.tr('Tags')),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in lib.tags)
                  FilterChip(
                    mouseCursor: WidgetStateMouseCursor.clickable,
                    label: Text(t.name),
                    selected: _tags.contains(t.id),
                    onSelected: (v) => setState(() {
                      v ? _tags.add(t.id) : _tags.remove(t.id);
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        const DialogCancelButton(),
        FilledButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () {
                  final name = _name.text.trim();
                  Navigator.pop(
                    context,
                    NoteTemplate(
                      id: widget.template?.id ?? '',
                      name: name,
                      title: _title.text,
                      body: _body.text,
                      notebookId: _notebookId,
                      tagIds: _tags.toList(),
                      images: widget.template?.images ?? {},
                      attachments: widget.template?.attachments ?? {},
                    ),
                  );
                },
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}
