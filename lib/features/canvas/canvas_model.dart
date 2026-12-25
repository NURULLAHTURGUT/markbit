import 'dart:convert';
import 'dart:ui';

import '../../core/util/ids.dart';

enum CanvasKind {
  rectangle('Rectangle'),
  ellipse('Ellipse'),
  diamond('Diamond'),
  card('Card'),
  sticky('Sticky note'),
  text('Text'),
  line('Line'),
  pen('Pen'),
  section('Section'),
  table('Table'),
  image('Image'),
  rounded('Rounded rectangle'),
  pill('Pill'),
  cylinder('Cylinder'),
  document('Document'),
  cloud('Cloud'),
  hexagon('Hexagon'),
  parallelogram('Parallelogram'),
  subprocess('Sub-process'),
  noteCard('Note card');

  const CanvasKind(this.label);
  final String label;

  bool get isCard => this == card || this == noteCard;
  bool get isLine => this == line || this == pen;

  /// Writes its title inside its outline, with its own size and alignment.
  bool get isLabelled =>
      !isCard && !isLine && this != section && this != table && this != image;

  /// Has corners that can be round or sharp.
  bool get hasCorners =>
      isCard ||
      const {
        rectangle,
        rounded,
        subprocess,
        text,
        section,
        table,
        image,
      }.contains(this);
}

typedef CanvasNoteCardContent = ({String title, String snippet});

enum CanvasTone { none, neutral, blue, violet, green, amber, red, pink }

enum CanvasStroke { solid, dashed, dotted }

enum CanvasRoute { straight, elbow, curved }

enum CanvasSide { left, top, right, bottom }

enum CanvasMarker {
  none('None'),
  arrow('Arrow'),
  openArrow('Open arrow'),
  dot('Dot'),
  one('One'),
  many('Many'),
  zeroOrOne('Zero or one'),
  zeroOrMany('Zero or many'),
  oneOrMany('One or many');

  const CanvasMarker(this.label);
  final String label;
}

const _omit = Object();

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((v) => v.name == name).firstOrNull ?? fallback;
String _string(Object? v) => v is String ? v : '';
double _number(Object? v, double fallback) =>
    v is num && v.isFinite ? v.toDouble() : fallback;
List<Map<String, dynamic>> _objects(Object? v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList() : [];
Offset _point(Object? v) => v is List && v.length == 2
    ? Offset(_number(v[0], 0), _number(v[1], 0))
    : Offset.zero;
List<double> _xy(Offset p) => [p.dx, p.dy];

class CanvasColumn {
  CanvasColumn({
    String? id,
    this.name = '',
    this.type = 'TEXT',
    this.primary = false,
    this.foreign = false,
    this.unique = false,
    this.nullable = true,
  }) : id = id ?? newId();

  final String id, name, type;
  final bool primary, foreign, unique, nullable;

  CanvasColumn copyWith({
    String? name,
    String? type,
    bool? primary,
    bool? foreign,
    bool? unique,
    bool? nullable,
  }) => CanvasColumn(
    id: id,
    name: name ?? this.name,
    type: type ?? this.type,
    primary: primary ?? this.primary,
    foreign: foreign ?? this.foreign,
    unique: unique ?? this.unique,
    nullable: nullable ?? this.nullable,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'primary': primary,
    'foreign': foreign,
    'unique': unique,
    'nullable': nullable,
  };

  factory CanvasColumn.fromJson(Map<String, dynamic> j) => CanvasColumn(
    id: _string(j['id']),
    name: _string(j['name']),
    type: _string(j['type']),
    primary: j['primary'] == true,
    foreign: j['foreign'] == true,
    unique: j['unique'] == true,
    nullable: j['nullable'] != false,
  );
}

class CanvasStyle {
  const CanvasStyle({
    this.fill = CanvasTone.neutral,
    this.stroke = CanvasTone.neutral,
    this.pattern = CanvasStroke.solid,
    this.width = 1,
    this.rounded = true,
    this.solid = false,
    this.textSize = 13,
    this.align = TextAlign.center,
    this.opacity = 1,
    this.ink = CanvasTone.neutral,
    this.bold,
  });

  final CanvasTone fill, stroke;

  /// Colour of the text; neutral follows the theme.
  final CanvasTone ink;

  /// Null leaves the weight to the kind of node, see [CanvasNode.bold].
  final bool? bold;

  Object get _values => (
    (fill, stroke, pattern, width, rounded, solid),
    (textSize, align, opacity, ink, bold),
  );

  @override
  bool operator ==(Object other) =>
      other is CanvasStyle && other._values == _values;

  @override
  int get hashCode => _values.hashCode;
  final CanvasStroke pattern;
  final double width, textSize, opacity;
  final bool rounded, solid;
  final TextAlign align;

  CanvasStyle copyWith({
    CanvasTone? fill,
    CanvasTone? stroke,
    CanvasStroke? pattern,
    double? width,
    bool? rounded,
    bool? solid,
    double? textSize,
    TextAlign? align,
    double? opacity,
    CanvasTone? ink,
    bool? bold,
  }) => CanvasStyle(
    fill: fill ?? this.fill,
    stroke: stroke ?? this.stroke,
    pattern: pattern ?? this.pattern,
    width: width ?? this.width,
    rounded: rounded ?? this.rounded,
    solid: solid ?? this.solid,
    textSize: textSize ?? this.textSize,
    align: align ?? this.align,
    opacity: opacity ?? this.opacity,
    ink: ink ?? this.ink,
    bold: bold ?? this.bold,
  );

  Map<String, dynamic> toJson() => {
    'fill': fill.name,
    'stroke': stroke.name,
    'pattern': pattern.name,
    'width': width,
    'rounded': rounded,
    'solid': solid,
    'textSize': textSize,
    'align': align.name,
    'opacity': opacity,
    if (ink != CanvasTone.neutral) 'ink': ink.name,
    if (bold != null) 'bold': bold,
  };

  factory CanvasStyle.fromJson(Map<String, dynamic> j) => CanvasStyle(
    fill: _enum(CanvasTone.values, j['fill'], CanvasTone.neutral),
    stroke: _enum(CanvasTone.values, j['stroke'], CanvasTone.neutral),
    pattern: _enum(CanvasStroke.values, j['pattern'], CanvasStroke.solid),
    width: _number(j['width'], 1).clamp(0.5, 8),
    rounded: j['rounded'] != false,
    solid: j['solid'] == true,
    textSize: _number(j['textSize'], 13).clamp(8, 100),
    align: _enum(TextAlign.values, j['align'], TextAlign.center),
    opacity: _number(j['opacity'], 1).clamp(0.05, 1),
    ink: _enum(CanvasTone.values, j['ink'], CanvasTone.neutral),
    bold: j['bold'] is bool ? j['bold'] as bool : null,
  );
}

class CanvasNode {
  CanvasNode({
    String? id,
    required this.kind,
    required this.rect,
    this.title = '',
    this.description = '',
    this.icon = '',
    this.footer = '',
    this.footerIcon = '',
    this.prefix = '',
    this.parent,
    this.group,
    this.locked = false,
    this.style = const CanvasStyle(),
    List<CanvasColumn> columns = const [],
    List<String> primaryOrder = const [],
    List<List<String>> uniqueGroups = const [],
    List<Offset> points = const [],
    this.image = '',
    this.noteId = '',
    this.heading = '',
  }) : id = id ?? newId(),
       columns = List.unmodifiable(columns),
       primaryOrder = List.unmodifiable(primaryOrder),
       uniqueGroups = List.unmodifiable(
         uniqueGroups.map((group) => List<String>.unmodifiable(group)),
       ),
       points = List.unmodifiable(points);

  static const tableHeader = 38.0;
  static const rowHeight = 27.0;

  /// Where a card draws its icon, relative to its top left corner.
  static const cardIcon = Rect.fromLTWH(12, 16.5, 18, 18);

  /// Where a card's title starts, next to the icon when it has one.
  double get cardTitleX => icon.isEmpty ? 12 : cardIcon.right + 8;

  final String id, title, description, icon, footer, footerIcon, prefix, image;
  final String noteId;

  /// Opaque reference to a heading in a linked note, never its content.
  final String heading;
  final String? parent, group;
  final CanvasKind kind;
  final Rect rect;
  final bool locked;
  final CanvasStyle style;
  final List<CanvasColumn> columns;
  final List<String> primaryOrder;
  final List<List<String>> uniqueGroups;

  Iterable<CanvasColumn> get primaryColumns sync* {
    final ordered = primaryOrder.toSet();
    final keys = {
      for (final c in columns)
        if (c.primary) c.id: c,
    };
    for (final id in ordered) {
      if (keys[id] case final column?) yield column;
    }
    yield* keys.values.where((c) => !ordered.contains(c.id));
  }

  /// Whether a text has a background or a border; every other shape does.
  bool get hasBox =>
      kind != CanvasKind.text ||
      style.fill != CanvasTone.none ||
      style.stroke != CanvasTone.none;

  /// Shapes are bold and text boxes are not, until the user says otherwise.
  bool get bold => style.bold ?? kind != CanvasKind.text;

  /// Points for a line or a freehand stroke in normalized node coordinates.
  final List<Offset> points;

  Offset absolutePoint(Offset p) =>
      rect.topLeft + Offset(p.dx * rect.width, p.dy * rect.height);

  // Rough glyph widths for the 12px name face and the 11px monospace types.
  static const _nameGlyph = 6.9, _typeGlyph = 6.9, _flagWidth = 14.0;

  int get _longestName =>
      columns.fold(0, (m, c) => c.name.length > m ? c.name.length : m);

  /// Where the type column starts, relative to the table's left edge. It
  /// follows the longest column name so names are not cut short.
  double get tableTypeX => (12 + _longestName * _nameGlyph + 20).clamp(
    rect.width * .3,
    rect.width * .62,
  );

  /// Room the key/unique/nullable icons take at the right edge.
  double get tableFlagsWidth {
    var most = 0;
    for (final c in columns) {
      final n = [
        c.primary,
        c.foreign,
        c.unique,
        c.nullable && !c.primary,
      ].where((f) => f).length;
      if (n > most) most = n;
    }
    return 10 + most * _flagWidth;
  }

  CanvasNode fitTable() {
    final longestType = columns.fold(
      0,
      (m, c) => c.type.length > m ? c.type.length : m,
    );
    final body =
        12 +
        _longestName * _nameGlyph +
        20 +
        longestType * _typeGlyph +
        12 +
        tableFlagsWidth;
    final header = 34 + title.length * 7.6 + 16;
    return copyWith(
      rect: Rect.fromLTWH(
        rect.left,
        rect.top,
        (body > header ? body : header).clamp(210, 720).ceilToDouble(),
        // A slim band under the rows doubles as the "+ Add column" target.
        tableHeader + rowHeight * (columns.length + .6),
      ),
    );
  }

  CanvasNode copyWith({
    String? id,
    Rect? rect,
    String? title,
    String? description,
    String? icon,
    String? footer,
    String? footerIcon,
    String? prefix,
    Object? parent = _omit,
    Object? group = _omit,
    bool? locked,
    CanvasStyle? style,
    List<CanvasColumn>? columns,
    List<Offset>? points,
    String? image,
    String? noteId,
    String? heading,
  }) => CanvasNode(
    id: id ?? this.id,
    kind: kind,
    rect: rect ?? this.rect,
    title: title ?? this.title,
    description: description ?? this.description,
    icon: icon ?? this.icon,
    footer: footer ?? this.footer,
    footerIcon: footerIcon ?? this.footerIcon,
    prefix: prefix ?? this.prefix,
    parent: identical(parent, _omit) ? this.parent : parent as String?,
    group: identical(group, _omit) ? this.group : group as String?,
    locked: locked ?? this.locked,
    style: style ?? this.style,
    columns: columns ?? this.columns,
    primaryOrder: columns == null
        ? primaryOrder
        : primaryOrder
              .where((id) => columns.any((c) => c.id == id && c.primary))
              .toList(),
    uniqueGroups: columns == null
        ? uniqueGroups
        : uniqueGroups
              .where(
                (group) => group.every((id) => columns.any((c) => c.id == id)),
              )
              .toList(),
    points: points ?? this.points,
    image: image ?? this.image,
    noteId: noteId ?? this.noteId,
    heading: heading ?? this.heading,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'rect': [rect.left, rect.top, rect.width, rect.height],
    if (title.isNotEmpty) 'title': title,
    if (description.isNotEmpty) 'description': description,
    if (icon.isNotEmpty) 'icon': icon,
    if (footer.isNotEmpty) 'footer': footer,
    if (footerIcon.isNotEmpty) 'footerIcon': footerIcon,
    if (prefix.isNotEmpty) 'prefix': prefix,
    if (parent != null) 'parent': parent,
    if (group != null) 'group': group,
    if (locked) 'locked': locked,
    'style': style.toJson(),
    if (kind == CanvasKind.text && hasBox) 'box': true,
    if (columns.isNotEmpty) 'columns': columns.map((c) => c.toJson()).toList(),
    if (primaryOrder.isNotEmpty) 'primaryOrder': primaryOrder,
    if (uniqueGroups.isNotEmpty) 'uniqueGroups': uniqueGroups,
    if (points.isNotEmpty) 'points': points.map(_xy).toList(),
    if (image.isNotEmpty) 'image': image,
    if (noteId.isNotEmpty) 'noteId': noteId,
    if (heading.isNotEmpty) 'heading': heading,
  };

  factory CanvasNode.fromJson(Map<String, dynamic> j) {
    final r = j['rect'];
    if (r is! List || r.length != 4 || _string(j['id']).isEmpty) {
      throw const FormatException('Invalid canvas node');
    }
    final kind = _enum(CanvasKind.values, j['kind'], CanvasKind.rectangle);
    var style = j['style'] is Map<String, dynamic>
        ? CanvasStyle.fromJson(j['style'])
        : const CanvasStyle();
    // Text had no box at first, whatever colours were saved with it.
    if (kind == CanvasKind.text && j['box'] != true) {
      style = style.copyWith(fill: CanvasTone.none, stroke: CanvasTone.none);
    }
    return CanvasNode(
      id: _string(j['id']),
      kind: kind,
      rect: Rect.fromLTWH(
        _number(r[0], 0).clamp(-1e7, 1e7),
        _number(r[1], 0).clamp(-1e7, 1e7),
        _number(r[2], 160).clamp(1, 1e5),
        _number(r[3], 90).clamp(1, 1e5),
      ),
      title: _string(j['title']),
      description: _string(j['description']),
      icon: _string(j['icon']),
      footer: _string(j['footer']),
      footerIcon: _string(j['footerIcon']),
      prefix: _string(j['prefix']),
      image: _string(j['image']),
      noteId: _string(j['noteId']),
      heading: _string(j['heading']),
      parent: j['parent'] as String?,
      group: j['group'] as String?,
      locked: j['locked'] == true,
      style: style,
      columns: _objects(j['columns']).map(CanvasColumn.fromJson).toList(),
      primaryOrder: (j['primaryOrder'] as List? ?? [])
          .whereType<String>()
          .toList(),
      uniqueGroups: (j['uniqueGroups'] as List? ?? [])
          .whereType<List>()
          .map((group) => group.whereType<String>().toList())
          .toList(),
      points: j['points'] is List
          ? (j['points'] as List).map(_point).toList()
          : [],
    );
  }
}

class CanvasAnchor {
  const CanvasAnchor(this.node, {this.side, this.column});
  final String node;
  final CanvasSide? side;
  final String? column;

  Map<String, dynamic> toJson() => {
    'node': node,
    if (side != null) 'side': side!.name,
    if (column != null) 'column': column,
  };

  factory CanvasAnchor.fromJson(Map<String, dynamic> j) => CanvasAnchor(
    _string(j['node']),
    side: CanvasSide.values.where((v) => v.name == j['side']).firstOrNull,
    column: j['column'] as String?,
  );
}

class CanvasEdge {
  CanvasEdge({
    String? id,
    required this.from,
    required this.to,
    this.route = CanvasRoute.elbow,
    this.start = CanvasMarker.none,
    this.end = CanvasMarker.arrow,
    this.label = '',
    this.dashed = false,
    this.tone = CanvasTone.neutral,
    this.bend = 0,
    this.relationship,
  }) : id = id ?? newId();

  final String id, label;
  final String? relationship;
  final CanvasAnchor from, to;
  final CanvasRoute route;
  final CanvasMarker start, end;
  final bool dashed;
  final CanvasTone tone;
  final double bend;

  CanvasEdge copyWith({
    String? id,
    CanvasAnchor? from,
    CanvasAnchor? to,
    CanvasRoute? route,
    CanvasMarker? start,
    CanvasMarker? end,
    String? label,
    bool? dashed,
    CanvasTone? tone,
    double? bend,
    Object? relationship = _omit,
  }) => CanvasEdge(
    id: id ?? this.id,
    from: from ?? this.from,
    to: to ?? this.to,
    route: route ?? this.route,
    start: start ?? this.start,
    end: end ?? this.end,
    label: label ?? this.label,
    dashed: dashed ?? this.dashed,
    tone: tone ?? this.tone,
    bend: bend ?? this.bend,
    relationship: identical(relationship, _omit)
        ? this.relationship
        : relationship as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from.toJson(),
    'to': to.toJson(),
    'route': route.name,
    'label': label,
    'start': start.name,
    'end': end.name,
    'dashed': dashed,
    'tone': tone.name,
    if (bend != 0) 'bend': bend,
    if (relationship != null) 'relationship': relationship,
  };

  factory CanvasEdge.fromJson(Map<String, dynamic> j) => CanvasEdge(
    id: _string(j['id']),
    from: CanvasAnchor.fromJson(j['from']),
    to: CanvasAnchor.fromJson(j['to']),
    label: _string(j['label']),
    route: _enum(CanvasRoute.values, j['route'], CanvasRoute.elbow),
    start: _enum(CanvasMarker.values, j['start'], CanvasMarker.none),
    end: _enum(CanvasMarker.values, j['end'], CanvasMarker.arrow),
    dashed: j['dashed'] == true,
    tone: _enum(CanvasTone.values, j['tone'], CanvasTone.neutral),
    bend: _number(j['bend'], 0),
    relationship: j['relationship'] as String?,
  );
}

class CanvasViewport {
  const CanvasViewport({this.offset = Offset.zero, this.zoom = 1});
  final Offset offset;
  final double zoom;

  Offset toWorld(Offset screen) => (screen - offset) / zoom;
  Offset toScreen(Offset world) => world * zoom + offset;

  Map<String, dynamic> toJson() => {'offset': _xy(offset), 'zoom': zoom};
  factory CanvasViewport.fromJson(Map<String, dynamic> j) => CanvasViewport(
    offset: _point(j['offset']),
    zoom: _number(j['zoom'], 1).clamp(.1, 4),
  );
}

class CanvasDocument {
  CanvasDocument({
    Iterable<CanvasNode> nodes = const [],
    Iterable<CanvasEdge> edges = const [],
    this.viewport = const CanvasViewport(),
    this.snapToGrid = false,
  }) : nodes = List.unmodifiable(nodes),
       edges = List.unmodifiable(edges);

  CanvasDocument._(this.nodes, this.edges, this.viewport, this.snapToGrid);

  static const version = 1;
  final List<CanvasNode> nodes;
  final List<CanvasEdge> edges;
  final CanvasViewport viewport;
  final bool snapToGrid;

  static final _nodeIndexes = Expando<Map<String, CanvasNode>>();
  static final _nodeBounds = Expando<Rect>();
  static final _linkedNotes = Expando<Set<String>>();

  Set<String> get linkedNoteIds => _linkedNotes[nodes] ??= Set.unmodifiable({
    for (final n in nodes)
      if (n.kind == CanvasKind.noteCard && n.noteId.isNotEmpty) n.noteId,
  });

  Map<String, CanvasNode> get byId =>
      _nodeIndexes[nodes] ??= {for (final node in nodes) node.id: node};

  CanvasDocument copyWith({
    Iterable<CanvasNode>? nodes,
    Iterable<CanvasEdge>? edges,
    CanvasViewport? viewport,
    bool? snapToGrid,
  }) => CanvasDocument._(
    nodes == null || identical(nodes, this.nodes)
        ? this.nodes
        : List.unmodifiable(nodes),
    edges == null || identical(edges, this.edges)
        ? this.edges
        : List.unmodifiable(edges),
    viewport ?? this.viewport,
    snapToGrid ?? this.snapToGrid,
  );

  String encode() => jsonEncode({
    'version': version,
    'nodes': nodes.map((n) => n.toJson()).toList(),
    'edges': edges.map((e) => e.toJson()).toList(),
    'viewport': viewport.toJson(),
    if (snapToGrid) 'snapToGrid': true,
  });

  factory CanvasDocument.decode(String raw) {
    if (raw.isEmpty) return CanvasDocument();
    final j = jsonDecode(raw);
    if (j is! Map<String, dynamic> || j['version'] != version) {
      throw const FormatException('Unsupported canvas version');
    }
    try {
      final nodes = _objects(j['nodes']).map(CanvasNode.fromJson).toList();
      final ids = nodes.map((n) => n.id).toSet();
      if (ids.length != nodes.length) {
        throw const FormatException('Duplicate node');
      }
      final edges = _objects(j['edges'])
          .map(CanvasEdge.fromJson)
          .where((e) => ids.contains(e.from.node) && ids.contains(e.to.node));
      return CanvasDocument(
        nodes: nodes,
        edges: edges,
        viewport: CanvasViewport.fromJson(
          j['viewport'] is Map<String, dynamic>
              ? j['viewport']
              : <String, dynamic>{},
        ),
        snapToGrid: j['snapToGrid'] == true,
      );
    } on TypeError {
      throw const FormatException('Invalid canvas document');
    }
  }

  static CanvasDocument? tryDecode(String raw) {
    try {
      return CanvasDocument.decode(raw);
    } on FormatException {
      return null;
    }
  }

  Rect get bounds {
    if (nodes.isEmpty) return Rect.zero;
    return _nodeBounds[nodes] ??= nodes.fold<Rect>(
      nodes.first.rect,
      (bounds, node) => bounds.expandToInclude(
        node.kind == CanvasKind.section
            ? Rect.fromLTRB(
                node.rect.left,
                node.rect.top - 26,
                node.rect.right,
                node.rect.bottom,
              )
            : node.rect,
      ),
    );
  }

  CanvasDocument subset(Set<String> ids) => CanvasDocument(
    nodes: nodes.where((n) => ids.contains(n.id)),
    edges: edges.where(
      (e) => ids.contains(e.from.node) && ids.contains(e.to.node),
    ),
  );

  /// Projects linked note content for display and export without changing
  /// the stored title or persisting any of the linked note's body.
  CanvasDocument resolveNoteCards(
    CanvasNoteCardContent? Function(String) resolve,
    String missing, {
    CanvasNoteCardContent? Function(String id, String heading)? resolveSection,
  }) {
    if (!nodes.any((n) => n.kind == CanvasKind.noteCard)) return this;
    final content = <(String, String), CanvasNoteCardContent?>{};
    return copyWith(
      nodes: nodes.map((n) {
        if (n.kind != CanvasKind.noteCard) return n;
        final note = content.putIfAbsent(
          (n.noteId, n.heading),
          () => n.heading.isEmpty
              ? resolve(n.noteId)
              : resolveSection?.call(n.noteId, n.heading),
        );
        final source = n.heading.isEmpty || note == null
            ? null
            : content.putIfAbsent((n.noteId, ''), () => resolve(n.noteId));
        final showOrigin =
            source != null && source.title != note?.title && n.footer.isEmpty;
        return n.copyWith(
          title: note?.title,
          description: note?.snippet ?? missing,
          footer: showOrigin ? source.title : null,
          footerIcon: showOrigin ? 'note' : null,
        );
      }),
    );
  }

  String outline(String Function(String) translate) {
    String label(CanvasNode n) =>
        n.title.trim().isEmpty ? translate(n.kind.label) : n.title.trim();
    String anchor(CanvasAnchor a) {
      final node = byId[a.node]!;
      final column = node.columns.where((c) => c.id == a.column).firstOrNull;
      return column == null ? label(node) : '${label(node)}.${column.name}';
    }

    final lines = <String>[];
    for (final n in nodes) {
      final parent = byId[n.parent];
      lines.add(
        '- ${n.prefix.isEmpty ? '' : '${n.prefix} '}${label(n)}'
        ' (${translate(n.kind.label)})'
        '${parent == null ? '' : ' · ${label(parent)}'}'
        '${n.description.isEmpty ? '' : ' — ${n.description}'}'
        '${n.footer.isEmpty ? '' : ' · ${n.footer}'}',
      );
      for (final c in n.columns) {
        lines.add(
          '  - ${c.name} ${c.type}'
          '${c.primary ? ' PK' : ''}${c.foreign ? ' FK' : ''}'
          '${c.unique ? ' UNIQUE' : ''}${c.nullable ? ' ?' : ''}',
        );
      }
    }
    for (final edge in edges) {
      if (!byId.containsKey(edge.from.node) ||
          !byId.containsKey(edge.to.node)) {
        continue;
      }
      lines.add(
        '- ${anchor(edge.from)} → ${anchor(edge.to)}'
        '${edge.label.isEmpty ? '' : ' — ${edge.label}'}',
      );
    }
    return lines.join('\n');
  }
}
