// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/app_dialog.dart';
import '../../core/widgets/app_icon_button.dart';
import '../../core/widgets/app_menu_item.dart';
import '../../core/widgets/kit/modal.dart';
import '../../core/widgets/kit/pressable.dart';
import '../../core/widgets/brand_logo.dart';
import 'canvas_controller.dart';
import 'canvas_library.dart';
import 'canvas_model.dart';
import 'canvas_painters.dart';
import '../../core/widgets/kit/text_menu.dart';

const canvasToneLabels = [
  'None',
  'Neutral',
  'Blue',
  'Violet',
  'Green',
  'Amber',
  'Red',
  'Pink',
];
const canvasAlignLabels = [
  'Align left',
  'Align center',
  'Align right',
  'Align top',
  'Align middle',
  'Align bottom',
  'Distribute horizontally',
  'Distribute vertically',
];

class CanvasProperties extends StatelessWidget {
  const CanvasProperties(
    this.controller, {
    super.key,
    required this.onClose,
    this.imageSize,
  });
  final CanvasController controller;
  final VoidCallback onClose;

  /// The size of the picture an image node shows, once it is decoded.
  final Size? Function(CanvasNode node)? imageSize;

  @override
  Widget build(BuildContext context) {
    final node = controller.selectedNode;
    final edge = controller.selectedEdge;
    final nodes = controller.selectedNodes;
    final p = context.palette;
    final title = edge != null
        ? context.tr('Connector')
        : node != null
        ? context.tr(node.kind.label)
        : context.tr('{n} items selected', {'n': nodes.length});
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Sp.md, Sp.xs, Sp.xs, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: Fs.small,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AppIconButton(
                icon: LucideIcons.x,
                tooltip: context.tr('Close'),
                onPressed: onClose,
              ),
            ],
          ),
        ),
        Divider(height: 1, color: p.border),
        Expanded(
          child: ListView(
            key: ValueKey(node?.id ?? edge?.id ?? 'selection'),
            padding: const EdgeInsets.all(Sp.md),
            children: node != null
                ? _node(context, node)
                : edge != null
                ? _edge(context, edge)
                : [
                    _title(context, 'Align and distribute', first: true),
                    Wrap(
                      children: [
                        for (final (index, mode) in CanvasAlign.values.indexed)
                          AppIconButton(
                            boxSize: 28,
                            icon: const [
                              LucideIcons.alignHorizontalJustifyStart,
                              LucideIcons.alignHorizontalJustifyCenter,
                              LucideIcons.alignHorizontalJustifyEnd,
                              LucideIcons.alignVerticalJustifyStart,
                              LucideIcons.alignVerticalJustifyCenter,
                              LucideIcons.alignVerticalJustifyEnd,
                              LucideIcons.alignHorizontalSpaceBetween,
                              LucideIcons.alignVerticalSpaceBetween,
                            ][index],
                            tooltip: context.tr(canvasAlignLabels[index]),
                            onPressed: index < 6 || nodes.length > 2
                                ? () => controller.align(mode)
                                : null,
                          ),
                      ],
                    ),
                    if (nodes.every((n) => n.locked))
                      ..._locked(context)
                    else
                      ..._look(context, [
                        for (final n in nodes)
                          if (!n.locked) n,
                      ]),
                  ],
          ),
        ),
      ],
    );
  }

  List<Widget> _locked(BuildContext context) => [
    Text(context.tr('Locked'), style: const TextStyle(fontSize: Fs.caption)),
    TextButton(onPressed: controller.lock, child: Text(context.tr('Unlock'))),
  ];

  List<Widget> _node(BuildContext context, CanvasNode n) {
    void update(CanvasNode Function(CanvasNode) mutate) {
      final latest = controller.document.byId[n.id];
      if (latest != null) controller.updateNode(mutate(latest));
    }

    void columns(List<CanvasColumn> Function(List<CanvasColumn>) mutate) =>
        update((n) => n.copyWith(columns: mutate(n.columns)).fitTable());
    if (n.locked) return _locked(context);
    return [
      if (n.kind != CanvasKind.noteCard && !n.kind.isLine)
        CanvasField(
          label: n.kind == CanvasKind.table
              ? 'Table name'
              : n.kind.isLabelled
              ? 'Text'
              : 'Title',
          value: n.title,
          lines: n.kind.isLabelled ? 6 : 1,
          onCommit: (value) => update((n) {
            final next = n.copyWith(title: value);
            return n.kind == CanvasKind.table ? next.fitTable() : next;
          }),
        ),
      if (n.kind == CanvasKind.section)
        CanvasField(
          label: 'Prefix',
          value: n.prefix,
          onCommit: (v) => update((n) => n.copyWith(prefix: v)),
        ),
      if (n.kind == CanvasKind.card) ...[
        CanvasField(
          label: 'Description',
          value: n.description,
          lines: 3,
          onCommit: (v) => update((n) => n.copyWith(description: v)),
        ),
        CanvasField(
          label: 'Footer',
          value: n.footer,
          onCommit: (v) => update((n) => n.copyWith(footer: v)),
        ),
        Wrap(
          spacing: Sp.xs,
          children: [
            TextButton.icon(
              icon: const Icon(LucideIcons.shapes, size: Density.icon),
              label: Text(context.tr('Card icon')),
              onPressed: () async {
                final icon = await _pickIcon(context);
                if (icon != null) update((n) => n.copyWith(icon: icon));
              },
            ),
            TextButton(
              child: Text(context.tr('Footer icon')),
              onPressed: () async {
                final icon = await _pickIcon(context);
                if (icon != null) update((n) => n.copyWith(footerIcon: icon));
              },
            ),
          ],
        ),
      ],
      if (n.kind == CanvasKind.table) ...[
        _title(context, 'Columns'),
        ReorderableListView.builder(
          buildDefaultDragHandles: false,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: n.columns.length,
          onReorderItem: (from, to) => columns((items) {
            final next = [...items];
            next.insert(to, next.removeAt(from));
            return next;
          }),
          itemBuilder: (context, i) {
            final c = n.columns[i];
            void edit(CanvasColumn Function(CanvasColumn) fn) => columns(
              (items) => items
                  .map((item) => item.id == c.id ? fn(item) : item)
                  .toList(),
            );
            final p = context.palette;
            return Padding(
              key: ValueKey(c.id),
              padding: const EdgeInsets.only(bottom: Sp.xs + 2),
              child: Container(
                padding: const EdgeInsets.fromLTRB(2, 2, 2, Sp.xs),
                decoration: BoxDecoration(
                  color: p.hover,
                  borderRadius: BorderRadius.circular(Rad.md),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.grab,
                            child: SizedBox(
                              width: 18,
                              child: Icon(
                                LucideIcons.gripVertical,
                                size: 13,
                                color: p.textFaint,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: CanvasField(
                            label: 'Column name',
                            value: c.name,
                            compact: true,
                            onCommit: (v) => edit((c) => c.copyWith(name: v)),
                          ),
                        ),
                        AppIconButton(
                          icon: LucideIcons.x,
                          tooltip: context.tr('Remove column'),
                          boxSize: 24,
                          onPressed: () => columns(
                            (items) =>
                                items.where((item) => item.id != c.id).toList(),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 18),
                      child: Row(
                        spacing: 2,
                        children: [
                          Expanded(
                            child: CanvasField(
                              label: 'Type',
                              value: c.type,
                              compact: true,
                              mono: true,
                              onCommit: (v) => edit((c) => c.copyWith(type: v)),
                            ),
                          ),
                          _flag(
                            context,
                            'PK',
                            'Primary key',
                            c.primary,
                            () => edit(
                              (c) => c.copyWith(
                                primary: !c.primary,
                                nullable: c.primary && c.nullable,
                              ),
                            ),
                          ),
                          _flag(
                            context,
                            'FK',
                            'Foreign key',
                            c.foreign,
                            () => edit((c) => c.copyWith(foreign: !c.foreign)),
                          ),
                          _flag(
                            context,
                            'UQ',
                            'Unique',
                            c.unique,
                            () => edit((c) => c.copyWith(unique: !c.unique)),
                          ),
                          _flag(
                            context,
                            'NULL',
                            'Nullable',
                            c.nullable && !c.primary,
                            c.primary
                                ? null
                                : () => edit(
                                    (c) => c.copyWith(nullable: !c.nullable),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        TextButton.icon(
          onPressed: () => columns(
            (items) => [...items, CanvasColumn(name: context.tr('Column'))],
          ),
          icon: const Icon(LucideIcons.plus, size: Density.icon),
          label: Text(context.tr('Add column')),
        ),
      ],
      ..._look(context, [n]),
      if (n.kind == CanvasKind.image)
        if (imageSize?.call(n) case final size? when !size.isEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(LucideIcons.proportions, size: Density.icon),
              label: Text(context.tr('Original proportions')),
              onPressed:
                  (n.rect.size.aspectRatio / size.aspectRatio - 1).abs() < .01
                  ? null
                  : () => update((n) {
                      // The frame closes in on the picture inside it.
                      final fitted = applyBoxFit(
                        BoxFit.contain,
                        size,
                        n.rect.size,
                      ).destination;
                      return n.copyWith(
                        rect: Alignment.center.inscribe(fitted, n.rect),
                      );
                    }),
            ),
          ),
    ];
  }

  /// How [nodes] look: every setting that changes at least one of them. It
  /// shows the value they share, or none when they differ.
  List<Widget> _look(BuildContext context, List<CanvasNode> nodes) {
    List<CanvasNode> where(bool Function(CanvasNode) test) =>
        nodes.where(test).toList();
    T? shared<T>(List<CanvasNode> nodes, T Function(CanvasNode) read) {
      final values = {for (final n in nodes) read(n)};
      return values.length == 1 ? values.single : null;
    }

    void style(
      List<CanvasNode> nodes,
      CanvasStyle Function(CanvasStyle) change,
    ) => controller.restyle({for (final n in nodes) n.id}, change);

    // Widths and sizes from presets and older boards lie between the steps.
    double nearest(double value, List<double> steps) =>
        steps.reduce((a, b) => (value - b).abs() < (value - a).abs() ? b : a);

    final filled = where((n) => !n.kind.isLine && n.kind != CanvasKind.image);
    final tinted = where(
      (n) =>
          filled.contains(n) && n.style.fill.index > CanvasTone.neutral.index,
    );
    final stroked = where((n) => n.style.stroke != CanvasTone.none);
    final cornered = where((n) => n.kind.hasCorners && n.hasBox);
    final labelled = where((n) => n.kind.isLabelled);
    final titled = where((n) => n.kind.isLabelled || n.kind.isCard);
    final inked = where(
      (n) => titled.contains(n) || n.kind == CanvasKind.section,
    );
    const widths = [1.0, 2.0, 3.0], sizes = [11.0, 13.0, 16.0, 20.0, 24.0];
    final opacity = nodes.first.style.opacity;
    return [
      if (filled.isNotEmpty) ...[
        _title(
          context,
          filled.every((n) => n.kind == CanvasKind.table)
              ? 'Header colour'
              : 'Fill',
          first: nodes.length == 1,
        ),
        CanvasTones(
          key: const ValueKey('canvas-fill'),
          selected: shared(filled, (n) => n.style.fill),
          onPick: (tone) => style(filled, (s) => s.copyWith(fill: tone)),
        ),
      ],
      if (tinted.isNotEmpty)
        _dropdown(
          context,
          'Fill style',
          shared(tinted, (n) => n.style.solid),
          const [false, true],
          (value) => context.tr(value ? 'Solid' : 'Tinted'),
          (v) => style(tinted, (s) => s.copyWith(solid: v)),
        ),
      _title(context, 'Stroke colour', first: filled.isEmpty),
      CanvasTones(
        key: const ValueKey('canvas-stroke'),
        selected: shared(nodes, (n) => n.style.stroke),
        // Without a colour a line would be gone; its neutral one is that of
        // text.
        none: nodes.any((n) => !n.kind.isLine),
        ink: nodes.every((n) => n.kind.isLine),
        onPick: (tone) => style(
          tone == CanvasTone.none ? where((n) => !n.kind.isLine) : nodes,
          (s) => s.copyWith(stroke: tone),
        ),
      ),
      if (stroked.isNotEmpty) ...[
        _dropdown(
          context,
          'Stroke style',
          shared(stroked, (n) => n.style.pattern),
          CanvasStroke.values,
          (v) => context.tr(const ['Solid', 'Dashed', 'Dotted'][v.index]),
          (v) => style(stroked, (s) => s.copyWith(pattern: v)),
        ),
        _dropdown(
          context,
          'Stroke width',
          shared(stroked, (n) => nearest(n.style.width, widths)),
          widths,
          (v) => context.tr(const ['Thin', 'Regular', 'Bold'][v.toInt() - 1]),
          (v) => style(stroked, (s) => s.copyWith(width: v)),
        ),
      ],
      if (cornered.isNotEmpty)
        _dropdown(
          context,
          'Corners',
          shared(cornered, (n) => n.style.rounded),
          const [false, true],
          (v) => context.tr(v ? 'Rounded' : 'Sharp'),
          (v) => style(cornered, (s) => s.copyWith(rounded: v)),
        ),
      if (inked.isNotEmpty) ...[
        _title(context, 'Text colour'),
        CanvasTones(
          key: const ValueKey('canvas-ink'),
          selected: shared(inked, (n) => n.style.ink),
          none: false,
          ink: true,
          onPick: (tone) => style(inked, (s) => s.copyWith(ink: tone)),
        ),
      ],
      if (titled.isNotEmpty)
        _dropdown(
          context,
          'Text size',
          shared(titled, (n) => nearest(n.style.textSize, sizes)),
          sizes,
          (v) => const ['S', 'M', 'L', 'XL', '2XL'][sizes.indexOf(v)],
          (v) => style(titled, (s) => s.copyWith(textSize: v)),
        ),
      if (labelled.isNotEmpty) ...[
        _dropdown(
          context,
          'Text weight',
          shared(labelled, (n) => n.bold),
          const [false, true],
          (v) => context.tr(v ? 'Bold' : 'Regular'),
          (v) => style(labelled, (s) => s.copyWith(bold: v)),
        ),
        _dropdown(
          context,
          'Text align',
          shared(labelled, (n) => n.style.align),
          const [TextAlign.left, TextAlign.center, TextAlign.right],
          (v) => context.tr(switch (v) {
            TextAlign.left => 'Left',
            TextAlign.right => 'Right',
            _ => 'Center',
          }),
          (v) => style(labelled, (s) => s.copyWith(align: v)),
        ),
      ],
      _title(context, 'Opacity'),
      Slider(
        value: opacity.clamp(.05, 1),
        min: .05,
        max: 1,
        label: '${(opacity * 100).round()}%',
        onChangeStart: (_) => controller.beginGesture(),
        onChanged: (v) => style(nodes, (s) => s.copyWith(opacity: v)),
        onChangeEnd: (_) => controller.endGesture(),
      ),
    ];
  }

  List<Widget> _edge(BuildContext context, CanvasEdge edge) {
    void edit(CanvasEdge Function(CanvasEdge) change) {
      final latest = controller.document.edges
          .where((e) => e.id == edge.id)
          .firstOrNull;
      if (latest != null) controller.updateEdge(change(latest));
    }

    return [
      CanvasField(
        label: 'Label',
        value: edge.label,
        onCommit: (v) => edit((e) => e.copyWith(label: v)),
      ),
      _dropdown(
        context,
        'Route',
        edge.route,
        CanvasRoute.values,
        (v) => context.tr(const ['Straight', 'Elbow', 'Curved'][v.index]),
        (v) => edit((e) => e.copyWith(route: v)),
      ),
      _dropdown(
        context,
        'Start marker',
        edge.start,
        CanvasMarker.values,
        (v) => context.tr(v.label),
        (v) => edit((e) => e.copyWith(start: v)),
      ),
      _dropdown(
        context,
        'End marker',
        edge.end,
        CanvasMarker.values,
        (v) => context.tr(v.label),
        (v) => edit((e) => e.copyWith(end: v)),
      ),
      _dropdown(
        context,
        'Stroke style',
        edge.dashed,
        const [false, true],
        (v) => context.tr(v ? 'Dashed' : 'Solid'),
        (v) => edit((e) => e.copyWith(dashed: v)),
      ),
      _title(context, 'Colour'),
      CanvasTones(
        selected: edge.tone,
        none: false,
        onPick: (tone) => edit((e) => e.copyWith(tone: tone)),
      ),
    ];
  }

  Widget _title(BuildContext context, String name, {bool first = false}) =>
      Padding(
        padding: EdgeInsets.only(top: first ? 0 : Sp.md, bottom: Sp.xs),
        child: Text(
          context.tr(name),
          style: TextStyle(
            fontSize: Fs.caption,
            color: context.palette.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _flag(
    BuildContext context,
    String label,
    String tip,
    bool enabled,
    VoidCallback? action,
  ) {
    final p = context.palette;
    return Tooltip(
      message: context.tr(tip),
      waitDuration: const Duration(milliseconds: 400),
      child: AppPressable(
        onTap: action,
        pressScale: 1,
        builder: (context, st) => AnimatedContainer(
          duration: Motion.fast,
          height: 20,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: enabled
                ? p.accent.withValues(alpha: p.isDark ? .22 : .12)
                : st.hovered
                ? p.menuHover
                : null,
            borderRadius: BorderRadius.circular(Rad.sm),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: .2,
              color: enabled
                  ? p.accent
                  : action == null
                  ? p.textFaint.withValues(alpha: .5)
                  : p.textFaint,
            ),
          ),
        ),
      ),
    );
  }

  /// A labelled choice: a segmented control for up to five options, a
  /// compact menu field beyond that. Without a [value] none is marked.
  Widget _dropdown<T extends Object>(
    BuildContext context,
    String label,
    T? value,
    List<T> values,
    String Function(T) name,
    ValueChanged<T> change,
  ) {
    final p = context.palette;
    final current = values.contains(value) ? value : null;
    final caption = Text(
      context.tr(label),
      style: TextStyle(
        color: p.textMuted,
        fontSize: Fs.caption,
        fontWeight: FontWeight.w500,
      ),
    );
    final Widget control;
    if (values.length <= 5) {
      control = Container(
        height: 28,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: p.hover,
          borderRadius: BorderRadius.circular(Rad.md),
        ),
        child: Row(
          spacing: 2,
          children: [
            for (final option in values)
              Expanded(
                child: AppPressable(
                  onTap: () => change(option),
                  selected: option == current,
                  pressScale: 1,
                  builder: (context, st) {
                    final on = option == current;
                    return AnimatedContainer(
                      duration: Motion.fast,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: on ? p.editorBg : null,
                        borderRadius: BorderRadius.circular(Rad.sm),
                        boxShadow: on ? p.shadowXs : null,
                      ),
                      child: Text(
                        name(option),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: on || st.hovered ? p.text : p.textMuted,
                          fontSize: Fs.caption,
                          fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      );
    } else {
      control = PopupMenuButton<T>(
        tooltip: '',
        position: PopupMenuPosition.under,
        borderRadius: BorderRadius.circular(Rad.md),
        onSelected: change,
        itemBuilder: (_) => [
          for (final option in values)
            AppMenuItem<T>(
              value: option,
              checked: option == current,
              height: 32,
              child: Text(name(option)),
            ),
        ],
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: Sp.sm),
          decoration: BoxDecoration(
            border: Border.all(color: p.border),
            borderRadius: BorderRadius.circular(Rad.md),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  current == null ? '' : name(current),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.text, fontSize: Fs.caption),
                ),
              ),
              Icon(LucideIcons.chevronDown, size: 14, color: p.textMuted),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Sp.sm + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Sp.xs,
        children: [caption, control],
      ),
    );
  }
}

/// The colours of a canvas in one row, with a ring around the current one.
class CanvasTones extends StatelessWidget {
  const CanvasTones({
    super.key,
    required this.selected,
    required this.onPick,
    this.none = true,
    this.ink = false,
  });

  /// Room for every colour next to each other.
  static const width = _size * 8 + Sp.xs * 7;
  static const _size = 24.0;

  /// Null when the items differ.
  final CanvasTone? selected;
  final ValueChanged<CanvasTone> onPick;

  /// Offers to leave the colour out.
  final bool none;

  /// Colours for text and pens: the neutral one is the theme's text colour.
  final bool ink;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Wrap(
      spacing: Sp.xs,
      runSpacing: Sp.xs,
      children: [
        for (final tone in CanvasTone.values)
          if (none || tone != CanvasTone.none)
            Tooltip(
              message: context.tr(canvasToneLabels[tone.index]),
              child: AppPressable(
                key: ValueKey('canvas-tone-${tone.name}'),
                onTap: () => onPick(tone),
                semanticLabel: context.tr(canvasToneLabels[tone.index]),
                selected: selected == tone,
                builder: (context, st) => AnimatedContainer(
                  duration: Motion.fast,
                  width: _size,
                  height: _size,
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: 1.5,
                      color: selected == tone
                          ? p.text
                          : st.hovered || st.focused
                          ? p.textFaint
                          : p.text.withValues(alpha: 0),
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tone != CanvasTone.neutral
                          ? canvasTone(p, tone)
                          : ink
                          ? p.text
                          : p.bgSecondary,
                      shape: BoxShape.circle,
                      border: tone.index > CanvasTone.neutral.index || ink
                          ? null
                          : Border.all(
                              color: Color.lerp(p.border, p.textFaint, .5)!,
                            ),
                    ),
                    child: tone == CanvasTone.none
                        ? Icon(LucideIcons.slash, size: 11, color: p.textMuted)
                        : const SizedBox.expand(),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class CanvasField extends StatefulWidget {
  const CanvasField({
    super.key,
    required this.label,
    required this.value,
    required this.onCommit,
    this.lines = 1,
    this.compact = false,
    this.mono = false,
  });
  final String label, value;
  final ValueChanged<String> onCommit;
  final int lines;
  final bool compact, mono;

  @override
  State<CanvasField> createState() => _CanvasFieldState();
}

class _CanvasFieldState extends State<CanvasField> {
  late final controller = TextEditingController(text: widget.value);
  final focus = FocusNode();

  @override
  void initState() {
    super.initState();
    focus.addListener(_commitOnBlur);
  }

  @override
  void didUpdateWidget(CanvasField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!focus.hasFocus &&
        oldWidget.value != widget.value &&
        controller.text != widget.value) {
      controller.text = widget.value;
    }
  }

  void _commitOnBlur() {
    if (!focus.hasFocus && controller.text != widget.value) {
      widget.onCommit(controller.text);
    }
  }

  @override
  void dispose() {
    focus.removeListener(_commitOnBlur);
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final field = TextField(
      contextMenuBuilder: fieldMenu,
      controller: controller,
      focusNode: focus,
      maxLines: widget.lines,
      minLines: 1,
      style: TextStyle(
        fontSize: widget.mono ? Fs.caption : Fs.small,
        color: widget.mono ? p.textMuted : p.text,
        height: 1.35,
        fontFamily: widget.mono ? AppTheme.monoFallback.first : null,
        fontFamilyFallback: widget.mono ? AppTheme.monoFallback : null,
      ),
      onEditingComplete: widget.lines > 1 ? null : () => focus.nextFocus(),
      decoration: InputDecoration(
        hintText: widget.compact ? context.tr(widget.label) : null,
        isDense: true,
        filled: !widget.compact,
        fillColor: p.hover,
        border: widget.compact
            ? InputBorder.none
            : OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide.none,
              ),
        enabledBorder: widget.compact
            ? InputBorder.none
            : OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide.none,
              ),
        focusedBorder: widget.compact
            ? InputBorder.none
            : OutlineInputBorder(
                borderRadius: BorderRadius.circular(Rad.md),
                borderSide: BorderSide(color: p.accent),
              ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Sp.sm,
          vertical: Sp.sm - 1,
        ),
      ),
    );
    if (widget.compact) return field;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.sm + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Sp.xs,
        children: [
          Text(
            context.tr(widget.label),
            style: TextStyle(
              color: p.textMuted,
              fontSize: Fs.caption,
              fontWeight: FontWeight.w500,
            ),
          ),
          field,
        ],
      ),
    );
  }
}

Future<String?> _pickIcon(BuildContext context) => showAppDialog<String>(
  context: context,
  builder: (_) {
    var query = '';
    return StatefulBuilder(
      builder: (context, setState) {
        final p = context.palette;
        final names = {
          for (final item in canvasSystemItems)
            item.icon: context.tr(item.label),
        };
        bool matches(String key, String name) =>
            '$key $name'.toLowerCase().contains(query);
        final icons = [
          for (final icon in canvasIcons.keys)
            if (matches(icon, names[icon] ?? icon))
              (key: icon, name: names[icon] ?? icon),
        ];
        final brands = [
          for (final brand in Brand.values)
            if (matches(brand.asset, brand.name))
              (key: 'brand:${brand.asset}', name: brand.name),
        ];
        Widget tile(({String key, String name}) entry) {
          final brand = canvasBrand(entry.key);
          return Tooltip(
            message: entry.name,
            waitDuration: const Duration(milliseconds: 400),
            child: AppPressable(
              onTap: () => Navigator.pop(context, entry.key),
              pressScale: 1,
              builder: (context, st) => AnimatedContainer(
                duration: Motion.fast,
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: st.hovered ? p.menuHover : p.hover,
                  borderRadius: BorderRadius.circular(Rad.md),
                ),
                child: brand == null
                    ? Icon(canvasIcons[entry.key], size: 19, color: p.text)
                    : BrandLogo(brand, 20, tile: false),
              ),
            ),
          );
        }

        Widget group(String title, List<({String key, String name})> items) =>
            items.isEmpty
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: Sp.md, bottom: Sp.sm),
                    child: Text(
                      context.tr(title),
                      style: TextStyle(
                        color: p.textMuted,
                        fontSize: Fs.caption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: Sp.xs + 2,
                    runSpacing: Sp.xs + 2,
                    children: [for (final e in items) tile(e)],
                  ),
                ],
              );

        return AppDialog(
          icon: LucideIcons.shapes,
          title: context.tr('Choose an icon'),
          width: 520,
          height: 560,
          scrollable: false,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                contextMenuBuilder: fieldMenu,
                autofocus: true,
                onChanged: (v) =>
                    setState(() => query = v.toLowerCase().trim()),
                style: const TextStyle(fontSize: Fs.small),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: context.tr('Search icons'),
                  prefixIcon: const Icon(LucideIcons.search, size: 16),
                ),
              ),
              Expanded(
                child: icons.isEmpty && brands.isEmpty
                    ? DialogEmptyState(
                        icon: LucideIcons.searchX,
                        message: context.tr('No icons match your search.'),
                      )
                    : SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            group('Icons', icons),
                            group('Brands', brands),
                          ],
                        ),
                      ),
              ),
            ],
          ),
          footerLeading: TextButton.icon(
            onPressed: () => Navigator.pop(context, ''),
            icon: const Icon(LucideIcons.circleSlash, size: 15),
            label: Text(context.tr('No icon')),
          ),
          actions: const [DialogCancelButton()],
        );
      },
    );
  },
);
