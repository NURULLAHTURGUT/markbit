part of 'canvas_editor.dart';

/// A toolbar family: one button that remembers the last variant used and a
/// flyout that lists every variant with a name and a one-line explanation.
enum _Family {
  shape('Shapes', LucideIcons.shapes),
  card('Cards', LucideIcons.idCard),
  sticky('Sticky notes', LucideIcons.stickyNote),
  text('Text', LucideIcons.type),
  connector('Connectors', LucideIcons.arrowUpRight),
  section('Sections', LucideIcons.frame),
  database('Database', LucideIcons.database);

  const _Family(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// One variant in a family flyout. It either builds a node, styles new
/// connectors, or runs a one-off action (SQL import/export).
class _Preset {
  const _Preset({
    required this.id,
    required this.family,
    required this.tool,
    required this.label,
    required this.description,
    required this.icon,
    this.kind,
    this.size,
    this.node,
    this.edge,
    this.run,
    this.tone,
  });

  final String id;
  final _Family family;
  final _Tool tool;
  final String label, description;
  final IconData icon;

  /// Drawn as a live shape preview in the flyout when set.
  final CanvasKind? kind;

  /// Size of a node placed with a single click.
  final Size? size;
  final CanvasNode Function(String Function(String) tr, Rect rect)? node;
  final CanvasEdge Function(CanvasAnchor from, CanvasAnchor to)? edge;
  final void Function(_CanvasEditorState editor)? run;
  final CanvasTone? tone;
}

CanvasNode _plain(
  CanvasKind kind,
  Rect r, {
  String title = '',
  CanvasTone? fill,
}) => canvasNewNode(kind, r.topLeft, title: title, rect: r, tone: fill);

_Preset _shape(
  String id,
  CanvasKind kind,
  String label,
  String description,
  IconData icon, {
  Size size = const Size(150, 88),
  _Tool tool = _Tool.rectangle,
}) => _Preset(
  id: id,
  family: _Family.shape,
  tool: tool,
  label: label,
  description: description,
  icon: icon,
  kind: kind,
  size: size,
  node: (tr, r) => _plain(kind, r),
);

_Preset _card(
  String id,
  String label,
  String description,
  IconData icon,
  CanvasNode Function(String Function(String) tr, Rect r) build, {
  Size size = const Size(220, 104),
}) => _Preset(
  id: id,
  family: _Family.card,
  tool: _Tool.card,
  label: label,
  description: description,
  icon: icon,
  size: size,
  node: build,
);

CanvasNode _cardNode(
  String Function(String) tr,
  Rect r, {
  required String title,
  String description = '',
  String icon = '',
  String footer = '',
  String footerIcon = '',
  CanvasStroke pattern = CanvasStroke.solid,
  CanvasTone fill = CanvasTone.neutral,
}) => canvasNewNode(CanvasKind.card, r.topLeft, rect: r, tone: fill, icon: icon)
    .copyWith(
      title: tr(title),
      description: tr(description),
      footer: tr(footer),
      footerIcon: footerIcon,
      style: CanvasStyle(fill: fill, pattern: pattern),
    );

_Preset _sticky(String id, String label, CanvasTone tone) => _Preset(
  id: id,
  family: _Family.sticky,
  tool: _Tool.sticky,
  label: label,
  description: 'Quick thought in a soft colour',
  icon: LucideIcons.stickyNote,
  size: const Size.square(150),
  tone: tone,
  node: (tr, r) => _plain(CanvasKind.sticky, r, fill: tone),
);

_Preset _text(
  String id,
  String label,
  String description,
  IconData icon,
  double size,
  String sample,
) => _Preset(
  id: id,
  family: _Family.text,
  tool: _Tool.text,
  label: label,
  description: description,
  icon: icon,
  size: Size(size * 14, size * 1.9 + 12),
  node: (tr, r) => canvasNewNode(CanvasKind.text, r.topLeft, rect: r).copyWith(
    title: tr(sample),
    style: CanvasStyle(
      fill: CanvasTone.none,
      stroke: CanvasTone.none,
      textSize: size,
      align: TextAlign.left,
    ),
  ),
);

_Preset _connector(
  String id,
  String label,
  String description,
  IconData icon, {
  CanvasRoute route = CanvasRoute.elbow,
  CanvasMarker start = CanvasMarker.none,
  CanvasMarker end = CanvasMarker.arrow,
  bool dashed = false,
}) => _Preset(
  id: id,
  family: _Family.connector,
  tool: _Tool.connector,
  label: label,
  description: description,
  icon: icon,
  edge: (from, to) => CanvasEdge(
    from: from,
    to: to,
    route: route,
    start: start,
    end: end,
    dashed: dashed,
  ),
);

_Preset _section(
  String id,
  String label,
  String description,
  IconData icon, {
  CanvasTone fill = CanvasTone.none,
  CanvasStroke pattern = CanvasStroke.solid,
  String prefix = '',
  String title = 'Section',
}) => _Preset(
  id: id,
  family: _Family.section,
  tool: _Tool.section,
  label: label,
  description: description,
  icon: icon,
  size: const Size(340, 240),
  node: (tr, r) => _plain(CanvasKind.section, r).copyWith(
    title: tr(title),
    prefix: prefix,
    style: CanvasStyle(
      fill: fill,
      pattern: pattern,
      solid: fill != CanvasTone.none,
    ),
  ),
);

CanvasNode _tableNode(
  String Function(String) tr,
  Rect r,
  String name,
  List<CanvasColumn> columns, {
  CanvasTone tone = CanvasTone.blue,
}) => canvasNewNode(
  CanvasKind.table,
  r.topLeft,
  tone: tone,
).copyWith(title: name, columns: columns).fitTable();

_Preset _table(
  String id,
  String label,
  String description,
  IconData icon,
  CanvasNode Function(String Function(String) tr, Rect r) build,
) => _Preset(
  id: id,
  family: _Family.database,
  tool: _Tool.table,
  label: label,
  description: description,
  icon: icon,
  size: const Size(240, 140),
  node: build,
);

final _presets = <_Preset>[
  // Shapes: every outline the canvas can draw, named for what it means in
  // a flowchart.
  _shape(
    'rectangle',
    CanvasKind.rectangle,
    'Rectangle',
    'Process or step',
    LucideIcons.square,
  ),
  _shape(
    'rounded',
    CanvasKind.rounded,
    'Rounded box',
    'Softer box for components',
    LucideIcons.squareDashedBottom,
  ),
  _shape(
    'ellipse',
    CanvasKind.ellipse,
    'Ellipse',
    'State or highlight',
    LucideIcons.circle,
    tool: _Tool.ellipse,
  ),
  _shape(
    'diamond',
    CanvasKind.diamond,
    'Diamond',
    'Decision: yes or no',
    LucideIcons.diamond,
    size: const Size(140, 104),
    tool: _Tool.diamond,
  ),
  _shape(
    'pill',
    CanvasKind.pill,
    'Pill',
    'Start or end of a flow',
    LucideIcons.pill,
    size: const Size(150, 56),
  ),
  _shape(
    'parallelogram',
    CanvasKind.parallelogram,
    'Parallelogram',
    'Input or output',
    LucideIcons.rectangleHorizontal,
  ),
  _shape(
    'hexagon',
    CanvasKind.hexagon,
    'Hexagon',
    'Preparation step',
    LucideIcons.hexagon,
  ),
  _shape(
    'cylinder',
    CanvasKind.cylinder,
    'Cylinder',
    'Database or storage',
    LucideIcons.database,
    size: const Size(120, 100),
  ),
  _shape(
    'document',
    CanvasKind.document,
    'Document',
    'File or report',
    LucideIcons.fileText,
    size: const Size(140, 96),
  ),
  _shape(
    'cloud',
    CanvasKind.cloud,
    'Cloud',
    'External service or network',
    LucideIcons.cloud,
    size: const Size(170, 100),
  ),
  _shape(
    'subprocess',
    CanvasKind.subprocess,
    'Sub-process',
    'A step defined elsewhere',
    LucideIcons.columns3,
  ),

  // Cards: titled boxes for architecture and planning, each with its own
  // purpose so "Card" is never a guess.
  _card(
    'component',
    'Component card',
    'Icon, name and what it does',
    LucideIcons.box,
    (tr, r) => _cardNode(
      tr,
      r,
      title: 'Service',
      description: 'What this part does',
      icon: 'service',
    ),
  ),
  _card(
    'checklist',
    'Checklist card',
    'Steps you can tick off',
    LucideIcons.listChecks,
    (tr, r) => _cardNode(
      tr,
      r,
      title: 'Checklist',
      description: '- [x] First step\n- [ ] Second step\n- [ ] Third step',
      icon: 'checks',
    ),
    size: const Size(220, 128),
  ),
  _card(
    'status',
    'Status card',
    'Work item with a status line',
    LucideIcons.squareKanban,
    (tr, r) => _cardNode(
      tr,
      r,
      title: 'Task',
      description: 'Short description',
      icon: 'check',
      footer: 'In progress',
      footerIcon: 'worker',
    ),
    size: const Size(220, 122),
  ),
  _card(
    'actor',
    'Person card',
    'User, role or team',
    LucideIcons.user,
    (tr, r) => _cardNode(
      tr,
      r,
      title: 'User',
      description: 'Role or team',
      icon: 'user',
      fill: CanvasTone.violet,
    ),
  ),
  _card(
    'note',
    'Note card',
    'Title with a paragraph of text',
    LucideIcons.notebookText,
    (tr, r) => _cardNode(
      tr,
      r,
      title: 'Note',
      description: 'Write the details here. Cards wrap longer text.',
    ),
    size: const Size(240, 112),
  ),
  _card(
    'optional',
    'Optional step',
    'Dashed card for maybe-later work',
    LucideIcons.squareDashed,
    (tr, r) => _cardNode(
      tr,
      r,
      title: 'Optional step',
      description: 'Only when needed',
      icon: 'circle',
      pattern: CanvasStroke.dashed,
    ),
  ),

  _sticky('sticky-amber', 'Yellow', CanvasTone.amber),
  _sticky('sticky-green', 'Green', CanvasTone.green),
  _sticky('sticky-blue', 'Blue', CanvasTone.blue),
  _sticky('sticky-pink', 'Pink', CanvasTone.pink),
  _sticky('sticky-violet', 'Violet', CanvasTone.violet),

  _text(
    'heading',
    'Heading',
    'Large title for a board area',
    LucideIcons.heading1,
    24,
    'Heading',
  ),
  _text('body', 'Text', 'Plain paragraph text', LucideIcons.type, 14, 'Text'),
  _text(
    'label',
    'Small label',
    'Caption or annotation',
    LucideIcons.captions,
    12,
    'Label',
  ),

  _connector(
    'arrow',
    'Elbow arrow',
    'Right-angled, tidy for diagrams',
    LucideIcons.cornerDownRight,
  ),
  _connector(
    'straight',
    'Straight arrow',
    'Direct line between two items',
    LucideIcons.moveRight,
    route: CanvasRoute.straight,
  ),
  _connector(
    'curved',
    'Curved arrow',
    'Soft curve for loose flows',
    LucideIcons.redo,
    route: CanvasRoute.curved,
  ),
  _connector(
    'dashed',
    'Dashed arrow',
    'Optional or async flow',
    LucideIcons.ellipsis,
    dashed: true,
  ),
  _connector(
    'both',
    'Two-way arrow',
    'Data moves in both directions',
    LucideIcons.moveHorizontal,
    start: CanvasMarker.arrow,
  ),
  _connector(
    'link',
    'Plain line',
    'Connection without direction',
    LucideIcons.minus,
    end: CanvasMarker.none,
  ),
  _connector(
    'relation',
    'Relationship (1 to many)',
    'Crow’s foot notation for tables',
    LucideIcons.gitFork,
    start: CanvasMarker.one,
    end: CanvasMarker.many,
  ),
  const _Preset(
    id: 'free-line',
    family: _Family.connector,
    tool: _Tool.line,
    label: 'Free line',
    description: 'A line not attached to anything',
    icon: LucideIcons.slash,
  ),

  _section(
    'section',
    'Section',
    'Titled area that groups items',
    LucideIcons.frame,
  ),
  _section(
    'column',
    'Numbered column',
    'Step in a pipeline, like “01”',
    LucideIcons.columns2,
    prefix: '01',
    title: 'Stage',
  ),
  _section(
    'filled',
    'Highlighted area',
    'Tinted background to stand out',
    LucideIcons.squareDashedMousePointer,
    fill: CanvasTone.violet,
  ),
  _section(
    'optional-area',
    'Optional area',
    'Dashed border for optional parts',
    LucideIcons.squareDashed,
    pattern: CanvasStroke.dashed,
    title: 'Optional',
  ),

  _table(
    'table',
    'Table',
    'Empty table with an id column',
    LucideIcons.table2,
    (tr, r) => _tableNode(tr, r, tr('table_name'), [
      CanvasColumn(name: 'id', type: 'INTEGER', primary: true, nullable: false),
    ]),
  ),
  _table(
    'users',
    'Users table',
    'Common columns for accounts',
    LucideIcons.users,
    (tr, r) => _tableNode(tr, r, 'users', [
      CanvasColumn(name: 'id', type: 'INTEGER', primary: true, nullable: false),
      CanvasColumn(name: 'email', type: 'TEXT', unique: true, nullable: false),
      CanvasColumn(name: 'name', type: 'TEXT'),
      CanvasColumn(name: 'created_at', type: 'TIMESTAMP', nullable: false),
    ]),
  ),
  _table(
    'join',
    'Join table',
    'Links two tables (many to many)',
    LucideIcons.combine,
    (tr, r) => _tableNode(tr, r, 'a_b', [
      CanvasColumn(
        name: 'a_id',
        type: 'INTEGER',
        primary: true,
        foreign: true,
        nullable: false,
      ),
      CanvasColumn(
        name: 'b_id',
        type: 'INTEGER',
        primary: true,
        foreign: true,
        nullable: false,
      ),
    ], tone: CanvasTone.violet),
  ),
  _table(
    'enum',
    'Enum',
    'Fixed list of allowed values',
    LucideIcons.listTodo,
    (tr, r) => _tableNode(tr, r, 'status', [
      CanvasColumn(name: 'draft', type: 'VALUE'),
      CanvasColumn(name: 'active', type: 'VALUE'),
      CanvasColumn(name: 'archived', type: 'VALUE'),
    ], tone: CanvasTone.amber),
  ),
  _Preset(
    id: 'import-sql',
    family: _Family.database,
    tool: _Tool.table,
    label: 'Import SQL…',
    description: 'Paste CREATE TABLE statements',
    icon: LucideIcons.fileInput,
    run: (editor) => editor._importSql(),
  ),
  _Preset(
    id: 'export-sql',
    family: _Family.database,
    tool: _Tool.table,
    label: 'Export SQL…',
    description: 'PostgreSQL, MySQL or SQLite',
    icon: LucideIcons.fileOutput,
    run: (editor) => editor._exportSql(),
  ),
];

final _presetById = {for (final p in _presets) p.id: p};

List<_Preset> _family(_Family f) =>
    _presets.where((p) => p.family == f).toList();

/// The family a tool belongs to on the toolbar, if any.
_Family? _familyOf(_Tool tool) => switch (tool) {
  _Tool.rectangle || _Tool.ellipse || _Tool.diamond => _Family.shape,
  _Tool.card => _Family.card,
  _Tool.sticky => _Family.sticky,
  _Tool.text => _Family.text,
  _Tool.connector || _Tool.line => _Family.connector,
  _Tool.section => _Family.section,
  _Tool.table => _Family.database,
  _ => null,
};

const _defaultPresets = {
  _Family.shape: 'rectangle',
  _Family.card: 'component',
  _Family.sticky: 'sticky-amber',
  _Family.text: 'body',
  _Family.connector: 'arrow',
  _Family.section: 'section',
  _Family.database: 'table',
};
