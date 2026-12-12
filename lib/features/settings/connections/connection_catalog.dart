// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../domain/search_query.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/brand_logo.dart';
import '../../../core/widgets/kit/pressable.dart';
import '../../../core/widgets/kit/button.dart';

enum ConnectionType {
  account('Account sign-in'),
  feed('Feed'),
  import('Import'),
  local('Local');

  const ConnectionType(this.label);
  final String label;
}

class ConnectionEntry {
  const ConnectionEntry({
    required this.brand,
    required this.description,
    required this.open,
    this.title,
    this.connected = false,
    this.types = const {},
    this.action = 'Connect',
    this.status,
  });

  final Brand brand;
  final String? title;
  final String description;
  final bool connected;
  final Set<ConnectionType> types;
  final String action;
  final String? status;
  final VoidCallback open;

  String get name => title ?? brand.name;
}

class ConnectionHeader extends StatelessWidget {
  const ConnectionHeader(this.title, this.description, {super.key});

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: Sp.xs,
    children: [
      Text(
        context.tr(title),
        style: TextStyle(
          fontSize: Fs.headline - 2,
          fontWeight: FontWeight.w600,
          color: context.palette.text,
        ),
      ),
      Text(
        context.tr(description),
        style: TextStyle(fontSize: Fs.small, color: context.palette.textMuted),
      ),
    ],
  );
}

class ConnectionCatalog extends StatefulWidget {
  const ConnectionCatalog({
    super.key,
    required this.sections,
    this.showCategory = true,
    this.showTypes = false,
    this.previewCount = 6,
    this.initialQuery = '',
  });

  final Map<String, List<ConnectionEntry>> sections;
  final bool showCategory, showTypes;
  final int previewCount;
  final String initialQuery;

  @override
  State<ConnectionCatalog> createState() => _ConnectionCatalogState();
}

class _ConnectionCatalogState extends State<ConnectionCatalog> {
  late String _query = foldSearch(widget.initialQuery);
  late final _controller = TextEditingController(text: widget.initialQuery);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _category;
  ConnectionType? _type;
  final _expanded = <String>{};

  Widget _filter({
    required String id,
    required String all,
    required String? selected,
    required Map<String, String> labels,
    required ValueChanged<String> onChanged,
  }) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: PopupMenuButton<String>(
      key: ValueKey(id),
      tooltip: context.tr(all),
      onSelected: onChanged,
      itemBuilder: (context) => [
        // A distinct sentinel makes "All" a selection, not dismissal.
        CheckedPopupMenuItem<String>(
          value: '',
          checked: selected == null,
          child: Text(context.tr(all)),
        ),
        for (final item in labels.entries)
          CheckedPopupMenuItem<String>(
            value: item.key,
            checked: selected == item.key,
            child: Text(context.tr(item.value)),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.sm, vertical: Sp.md),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Sp.xs,
          children: [
            Text(
              context.tr(labels[selected] ?? all),
              style: const TextStyle(fontSize: Fs.small),
            ),
            const Icon(LucideIcons.chevronDown, size: Density.iconSm),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final sections = <String, List<ConnectionEntry>>{};
    final query = _query.split(RegExp(r'\s+'));
    for (final section in widget.sections.entries) {
      if (_category != null && section.key != _category) continue;
      final results = section.value.where((entry) {
        if (_type != null && !entry.types.contains(_type)) return false;
        final content = foldSearch(
          [
            for (final text in [
              entry.name,
              entry.brand.name,
              entry.description,
              section.key,
            ])
              '$text ${context.tr(text)}',
          ].join(' '),
        );
        return query.every(content.contains);
      }).toList();
      if (results.isNotEmpty) sections[section.key] = results;
    }

    final search = TextField(
      key: const ValueKey('connection-search'),
      controller: _controller,
      onChanged: (value) => setState(() => _query = foldSearch(value.trim())),
      decoration: InputDecoration(
        isDense: true,
        hintText: context.tr('Search connections'),
        prefixIcon: Icon(
          LucideIcons.search,
          size: Density.icon,
          color: p.textMuted,
        ),
      ),
    );
    final filters = [
      if (widget.showCategory)
        _filter(
          id: 'connection-category',
          all: 'All categories',
          selected: _category,
          labels: {for (final name in widget.sections.keys) name: name},
          onChanged: (value) =>
              setState(() => _category = value == '' ? null : value),
        ),
      if (widget.showTypes)
        _filter(
          id: 'connection-type',
          all: 'All types',
          selected: _type?.name,
          labels: {
            for (final type in ConnectionType.values)
              if (widget.sections.values
                  .expand((items) => items)
                  .any((item) => item.types.contains(type)))
                type.name: type.label,
          },
          onChanged: (value) => setState(
            () => _type = value == ''
                ? null
                : ConnectionType.values.byName(value),
          ),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sp.xl,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (filters.isEmpty) return search;
            if (constraints.maxWidth < 600 ||
                MediaQuery.textScalerOf(context).scale(Fs.small) >
                    Fs.small * 1.3) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  search,
                  Wrap(spacing: Sp.sm, children: filters),
                ],
              );
            }
            return Row(
              spacing: Sp.sm,
              children: [
                Expanded(child: search),
                ...filters,
              ],
            );
          },
        ),
        if (sections.isEmpty)
          Text(
            context.tr('No matching connections.'),
            style: TextStyle(color: p.textMuted),
          ),
        for (final section in sections.entries)
          Column(
            key: ValueKey(section.key),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Sp.sm,
            children: [
              Text(
                context.tr(section.key),
                style: TextStyle(
                  color: p.text,
                  fontSize: Fs.title - 1,
                  fontWeight: FontWeight.w600,
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return Wrap(
                    spacing: Sp.md,
                    runSpacing: Sp.xs,
                    children: [
                      for (final entry in _visible(section))
                        SizedBox(
                          width: width < 560 ? width : (width - Sp.md) / 2,
                          child: ConnectionCard(entry),
                        ),
                    ],
                  );
                },
              ),
              if (_query.isEmpty &&
                  _type == null &&
                  section.value.length > widget.previewCount)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _more(section),
                ),
            ],
          ),
      ],
    );
  }

  Iterable<ConnectionEntry> _visible(
    MapEntry<String, List<ConnectionEntry>> section,
  ) => _expanded.contains(section.key) || _query.isNotEmpty || _type != null
      ? section.value
      : section.value.take(widget.previewCount);

  Widget _more(MapEntry<String, List<ConnectionEntry>> section) {
    final open = _expanded.contains(section.key);
    final hidden = section.value.skip(widget.previewCount).toList();
    final label = context.tr(open ? 'Show less' : 'and {n} more', {
      'n': hidden.length,
    });
    return AppButton(
      key: ValueKey('connection-more-${section.key}'),
      variant: AppButtonVariant.ghost,
      onPressed: () => setState(() {
        if (open) {
          _expanded.remove(section.key);
        } else {
          _expanded.add(section.key);
        }
      }),
      trailingIcon: open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Sp.sm,
        children: [
          if (!open)
            ExcludeSemantics(
              child: SizedBox(
                width: 24 + 17.0 * (hidden.take(3).length - 1),
                height: 24,
                child: Stack(
                  children: [
                    for (final (index, entry) in hidden.take(3).indexed)
                      PositionedDirectional(
                        start: 17.0 * index,
                        child: BrandLogo(entry.brand, 24),
                      ),
                  ],
                ),
              ),
            ),
          Text(label),
        ],
      ),
    );
  }
}

class ConnectionCard extends StatelessWidget {
  const ConnectionCard(this.entry, {super.key});

  final ConnectionEntry entry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      key: ValueKey('connection-${entry.brand.name}'),
      cursor: SystemMouseCursors.click,
      pressScale: 1,
      onTap: entry.open,
      builder: (context, state) => AnimatedContainer(
        duration: Motion.fast,
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.all(Sp.sm),
        decoration: BoxDecoration(
          color: state.hover || state.press ? p.menuHover : Colors.transparent,
          borderRadius: BorderRadius.circular(Rad.lg),
          border: Border.all(
            color: state.focused ? p.focusRing : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            BrandLogo(entry.brand, 48),
            const SizedBox(width: Sp.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr(entry.name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontSize: Fs.small + 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (entry.connected || entry.status != null)
                    _ConnectionBadge(
                      connected: entry.connected,
                      status: entry.status,
                    ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight:
                          MediaQuery.textScalerOf(context).scale(Fs.caption) *
                          Fs.lineHeight(Fs.caption) *
                          2,
                    ),
                    child: Text(
                      context.tr(entry.description),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: Fs.caption,
                        height: Fs.lineHeight(Fs.caption),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Sp.sm),
            // The entire card, including the outlined action, is one focus target.
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: p.borderBtn),
                color: p.bgPrimary,
                borderRadius: BorderRadius.circular(Rad.sm),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Sp.sm,
                  vertical: Sp.xs,
                ),
                child: Text(
                  context.tr(entry.connected ? 'Manage' : entry.action),
                  style: TextStyle(
                    fontSize: Fs.caption,
                    color: p.text,
                    fontWeight: FontWeight.w600,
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

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.connected, this.status});

  final bool connected;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = connected ? p.successFg : p.textMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          connected ? LucideIcons.circleCheck : LucideIcons.info,
          size: Fs.micro,
          color: color,
        ),
        const SizedBox(width: Sp.xs),
        Flexible(
          child: Text(
            context.tr(connected ? 'Connected' : status!),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: Fs.micro),
          ),
        ),
      ],
    );
  }
}
