/// Turns an assistant's diagram into canvas items: a `markbit-canvas` JSON
/// spec, a Mermaid flowchart or a mind map, laid out in tidy layers with
/// groups drawn as sections.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import '../../domain/ai/ai_visuals.dart';
import '../../domain/markdown_utils.dart';
import '../../domain/mermaid.dart';
import '../../domain/visual_block.dart';
import 'canvas_library.dart' show canvasIcons;
import 'canvas_model.dart';

const canvasAiFence = 'markbit-canvas';

/// Sent with every request made from a canvas.
const aiCanvasInstructions =
    '''The current note is a visual canvas (a whiteboard for system architecture, database, flow and planning diagrams), not a text document.
When the user asks to design, draw, diagram, map, model or add anything, reply with exactly ONE fenced ```markbit-canvas block containing JSON, followed by at most two short sentences. The app draws that block on the canvas. On this canvas do NOT use mermaid, markbit-visual, Markdown tables or long prose for diagrams, and never propose note edits.
JSON shape:
{"title":"E-commerce architecture","direction":"LR",
 "groups":[{"id":"clients","label":"Clients","tone":"blue"},{"id":"services","label":"Services","tone":"violet"}],
 "nodes":[{"id":"web","label":"Web app","detail":"Next.js storefront","icon":"browser","group":"clients"},
          {"id":"orders","label":"Order service","detail":"Creates and tracks orders","icon":"service","group":"services"}],
 "tables":[{"id":"users","name":"users","columns":[{"name":"id","type":"INTEGER","pk":true},{"name":"email","type":"TEXT","unique":true,"nullable":false}]}],
 "edges":[{"from":"web","to":"orders","label":"REST"},{"from":"orders.user_id","to":"users.id"}]}
Rules:
- ids are short ASCII slugs, unique across nodes and tables. Every edge endpoint must be an existing id (or table.column).
- direction: "LR" (left to right, default for architecture and pipelines) or "TB" (top to bottom, good for flowcharts and hierarchies).
- node "type": card (default; icon, label and detail), start, end, process, decision, cylinder, document, cloud, note (sticky note) or text.
- "icon": browser, mobile, user, server, api, service, balancer, database, cache, queue, storage, cloud, function, container, worker, auth, search, analytics, mail, webhook, thirdParty, branch, checks, terminal, rocket, key, link, or a brand such as brand:github, brand:stripe, brand:paypal, brand:aws, brand:cloudflare, brand:vercel, brand:supabase, brand:slack.
- "tone": neutral, blue, violet, green, amber, red or pink. Use colour sparingly: one tone per group or layer.
- Use groups for layers or bounded areas (clients, edge, services, data, infrastructure). A node belongs to at most one group.
- For database schemas use "tables" (SQL types, mark pk, unique, nullable) and relate foreign keys with "from":"orders.user_id","to":"users.id".
- Edges may set "label", "dashed": true (optional/async), "arrow": false (plain line) or "both": true.
- Labels are 1-4 words in the user's language; put explanations in "detail" (under 60 characters). 5-30 items work best.
- The diagram is added beside what is already on the canvas, so include only new items.''';

/// Markdown answer text as plain lines for a canvas text block: code
/// fences, heading marks, emphasis and callout markers removed.
String canvasPlainText(String markdown) {
  final out = <String>[];
  var fenced = false;
  for (var line in markdown.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      fenced = !fenced;
      continue;
    }
    if (fenced) continue;
    line = line
        .replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s+'), '')
        .replaceFirst(RegExp(r'^\s*>\s?(\[![^\]]*\]\s*)?'), '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!)
        .replaceAll(RegExp(r'\*\*|__|`'), '')
        .replaceFirstMapped(RegExp(r'^(\s*)[-*+]\s+'), (m) => '${m[1]}• ')
        .trimRight();
    if (line.isEmpty && (out.isEmpty || out.last.isEmpty)) continue;
    out.add(line);
  }
  while (out.isNotEmpty && out.last.isEmpty) {
    out.removeLast();
  }
  return out.join('\n');
}

class _Group {
  _Group(this.id, this.label, this.tone);
  final String id, label;
  final CanvasTone tone;
}

class _Item {
  _Item(this.id, this.node, this.group);
  final String id;
  CanvasNode node;
  final String? group;
}

class _Link {
  const _Link(
    this.from,
    this.to, {
    this.fromColumn,
    this.toColumn,
    this.label = '',
    this.dashed = false,
    this.arrow = true,
    this.both = false,
  });
  final String from, to;
  final String? fromColumn, toColumn;
  final String label;
  final bool dashed, arrow, both;
}

class CanvasAiDiagram {
  CanvasAiDiagram._(
    this.title,
    this._vertical,
    this._groups,
    this._items,
    this._links,
  );

  final String title;
  final bool _vertical;
  final List<_Group> _groups;
  final List<_Item> _items;
  final List<_Link> _links;

  int get itemCount => _items.length;
  int get linkCount => _links.length;
  int get groupCount => _groups.length;

  /// The first diagram in an answer: a canvas block, then a Mermaid
  /// flowchart, then a mind map.
  static CanvasAiDiagram? fromMarkdown(String text) {
    final blocks = splitSegments(text).whereType<CodeSegment>().toList();
    for (final b in blocks) {
      if (b.info.toLowerCase() == canvasAiFence) {
        if (parse(b.code) case final d?) return d;
      }
    }
    // Flowcharts carry structure, so they win over mind maps.
    for (final b in blocks) {
      if (b.info.toLowerCase() == 'mermaid') {
        if (fromMermaid(b.code) case final d?) return d;
      }
    }
    for (final b in blocks) {
      final info = b.info.toLowerCase();
      final visual = info == VisualBlock.fence
          ? VisualBlock.parse(b.code)
          : aiVisual(b.info, b.code);
      if (visual != null && visual.kind == VisualKind.mindmap) {
        return fromMindMap(visual);
      }
    }
    return null;
  }

  static String _s(Object? v) => v is String
      ? v.trim()
      : v is num
      ? '$v'
      : '';

  static List<Map<dynamic, dynamic>> _list(Object? v) =>
      v is List ? v.whereType<Map<dynamic, dynamic>>().toList() : const [];

  static CanvasTone? _tone(Object? v) =>
      CanvasTone.values.where((t) => t.name == _s(v).toLowerCase()).firstOrNull;

  static CanvasAiDiagram? parse(String source) {
    Object? json;
    try {
      json = jsonDecode(source.trim());
    } catch (_) {
      return null;
    }
    if (json is! Map) return null;
    final groups = <String, _Group>{};
    for (final g in _list(json['groups'])) {
      final id = _s(g['id']);
      if (id.isEmpty || groups.containsKey(id)) continue;
      final label = _s(g['label']);
      groups[id] = _Group(
        id,
        label.isEmpty ? id : label,
        _tone(g['tone']) ?? CanvasTone.none,
      );
    }
    String? groupOf(Map<dynamic, dynamic> m) {
      final g = _s(m['group']);
      return groups.containsKey(g) ? g : null;
    }

    final items = <String, _Item>{};
    for (final n in _list(json['nodes'])) {
      final id = _s(n['id']);
      if (id.isEmpty || items.containsKey(id)) continue;
      final label = _s(n['label']);
      items[id] = _Item(
        id,
        _node(
          label.isEmpty ? id : label,
          _s(n['detail'] ?? n['description']),
          type: _s(n['type']),
          icon: _s(n['icon']),
          tone: _tone(n['tone']),
          dashed: n['dashed'] == true,
        ),
        groupOf(n),
      );
    }
    for (final t in _list(json['tables'])) {
      final name = _s(t['name']);
      final id = _s(t['id']).isEmpty ? name : _s(t['id']);
      if (id.isEmpty || items.containsKey(id)) continue;
      final columns = [
        for (final c in _list(t['columns']))
          if (_s(c['name']).isNotEmpty)
            CanvasColumn(
              name: _s(c['name']),
              type: _s(c['type']).isEmpty ? 'TEXT' : _s(c['type']),
              primary: c['pk'] == true || c['primary'] == true,
              foreign: c['fk'] == true || c['foreign'] == true,
              unique: c['unique'] == true,
              nullable:
                  c['nullable'] != false &&
                  c['pk'] != true &&
                  c['primary'] != true,
            ),
      ];
      items[id] = _Item(
        id,
        CanvasNode(
          kind: CanvasKind.table,
          rect: Rect.zero,
          title: name.isEmpty ? id : name,
          columns: columns.isEmpty
              ? [
                  CanvasColumn(
                    name: 'id',
                    type: 'INTEGER',
                    primary: true,
                    nullable: false,
                  ),
                ]
              : columns,
          style: CanvasStyle(fill: _tone(t['tone']) ?? CanvasTone.blue),
        ).fitTable(),
        groupOf(t),
      );
    }

    (String, String?)? endpoint(String raw) {
      if (items.containsKey(raw)) return (raw, null);
      final dot = raw.lastIndexOf('.');
      if (dot <= 0) return null;
      final item = items[raw.substring(0, dot)];
      final name = raw.substring(dot + 1).toLowerCase();
      final column = item?.node.columns
          .where((c) => c.name.toLowerCase() == name)
          .firstOrNull;
      if (item == null) return null;
      return (item.id, column?.id);
    }

    bool primary(String item, String column) =>
        items[item]!.node.columns.any((c) => c.id == column && c.primary);

    final links = <_Link>[];
    for (final e in _list(json['edges'])) {
      var a = endpoint(_s(e['from']));
      var b = endpoint(_s(e['to']));
      if (a == null || b == null || (a.$1 == b.$1 && a.$2 == b.$2)) continue;
      // Relationships run from the referenced key to the foreign key, the
      // same way SQL import and manual connections draw them.
      if (a.$2 != null &&
          b.$2 != null &&
          !primary(a.$1, a.$2!) &&
          primary(b.$1, b.$2!)) {
        (a, b) = (b, a);
      }
      links.add(
        _Link(
          a.$1,
          b.$1,
          fromColumn: a.$2,
          toColumn: b.$2,
          label: _s(e['label']),
          dashed: e['dashed'] == true || _s(e['style']) == 'dashed',
          arrow: e['arrow'] != false,
          both: e['both'] == true,
        ),
      );
    }
    if (items.isEmpty) return null;
    final direction = _s(json['direction']).toUpperCase();
    return CanvasAiDiagram._(
      _s(json['title']),
      direction == 'TB' || direction == 'TD' || direction == 'BT',
      [
        for (final g in groups.values)
          if (items.values.any((i) => i.group == g.id)) g,
      ],
      items.values.toList(),
      links,
    );
  }

  /// A Mermaid flowchart, with `subgraph` blocks as groups.
  static CanvasAiDiagram? fromMermaid(String source) {
    final chart = MermaidDiagram.parse(source);
    if (chart is! Flowchart) return null;
    final ids = {for (final n in chart.nodes) n.id};
    final groupOf = <String, String>{};
    final groups = <String, _Group>{};
    final stack = <String>[];
    final strip = RegExp(r'"[^"]*"|\[[^\]]*\]|\([^)]*\)|\{[^}]*\}|\|[^|]*\|');
    for (final raw in source.split('\n')) {
      final line = raw.trim();
      final sub = RegExp(
        r'^subgraph\s+([^\s\[]+)?\s*(?:\[(.*)\])?',
      ).firstMatch(line);
      if (sub != null) {
        var id = (sub[1] ?? '').replaceAll('"', '');
        var label = (sub[2] ?? '').replaceAll('"', '').trim();
        if (id.isEmpty) id = 'group${groups.length + 1}';
        if (label.isEmpty) {
          label = line.substring('subgraph'.length).replaceAll('"', '').trim();
        }
        groups[id] = _Group(
          id,
          label.isEmpty ? id : label,
          _groupTones[groups.length % _groupTones.length],
        );
        stack.add(id);
        continue;
      }
      if (line == 'end') {
        if (stack.isNotEmpty) stack.removeLast();
        continue;
      }
      if (stack.isEmpty) continue;
      for (final m in RegExp(
        r'[A-Za-z0-9_À-ɏЀ-ӿ.]+',
      ).allMatches(line.replaceAll(strip, ' '))) {
        if (ids.contains(m[0]) && !ids.contains(stack.last)) {
          groupOf.putIfAbsent(m[0]!, () => stack.last);
        }
      }
    }
    final items = [
      for (final n in chart.nodes)
        if (!groups.containsKey(n.id)) _Item(n.id, _flowNode(n), groupOf[n.id]),
    ];
    final present = {for (final i in items) i.id};
    return CanvasAiDiagram._(
      '',
      !chart.horizontal,
      [
        for (final g in groups.values)
          if (items.any((i) => i.group == g.id)) g,
      ],
      items,
      [
        for (final e in chart.edges)
          if (e.line != FlowLine.invisible &&
              present.contains(e.from) &&
              present.contains(e.to) &&
              e.from != e.to)
            _Link(
              e.from,
              e.to,
              label: e.label,
              dashed: e.line == FlowLine.dotted,
              arrow: e.arrow,
              both: e.arrowBack,
            ),
      ],
    );
  }

  static CanvasNode _flowNode(FlowNode n) {
    final lines = n.label.split('\n').map((l) => l.trim()).toList();
    final title = lines.first;
    final detail = lines.skip(1).where((l) => l.isNotEmpty).join(' · ');
    return switch (n.shape) {
      FlowShape.rect || FlowShape.flag => _node(title, detail),
      FlowShape.round => _node(n.label, '', type: 'process'),
      FlowShape.stadium => _node(n.label, '', type: 'start'),
      FlowShape.circle => _node(n.label, '', type: 'circle'),
      FlowShape.diamond => _node(n.label, '', type: 'decision'),
      FlowShape.hexagon => _node(n.label, '', type: 'hexagon'),
      FlowShape.database => _node(n.label, '', type: 'cylinder'),
      FlowShape.subroutine => _node(n.label, '', type: 'subprocess'),
      FlowShape.parallelogram => _node(n.label, '', type: 'io'),
    };
  }

  /// A mind map as a left-to-right tree.
  static CanvasAiDiagram? fromMindMap(VisualBlock block) {
    if (block.items.isEmpty) return null;
    final items = <_Item>[];
    final links = <_Link>[];
    final parents = <int, String>{};
    for (final (i, v) in block.items.indexed) {
      final id = 'm$i';
      final root = v.depth == 0;
      items.add(
        _Item(
          id,
          _node(
            v.label,
            '',
            tone: root
                ? CanvasTone.violet
                : _groupTones[(i + v.depth) % _groupTones.length],
            icon: '-',
          ),
          null,
        ),
      );
      parents[v.depth] = id;
      final parent = v.depth > 0 ? parents[v.depth - 1] : null;
      if (parent != null) {
        links.add(_Link(parent, id, arrow: false));
      }
    }
    return CanvasAiDiagram._(block.title, false, const [], items, links);
  }

  static const _groupTones = [
    CanvasTone.blue,
    CanvasTone.violet,
    CanvasTone.green,
    CanvasTone.amber,
    CanvasTone.pink,
  ];

  static const _iconHints = <(String, String)>[
    ('postgres', 'database'),
    ('mysql', 'database'),
    ('mongo', 'database'),
    ('database', 'database'),
    ('veritaban', 'database'),
    (' db', 'database'),
    ('sql', 'database'),
    ('redis', 'cache'),
    ('cache', 'cache'),
    ('önbellek', 'cache'),
    ('kafka', 'queue'),
    ('rabbit', 'queue'),
    ('queue', 'queue'),
    ('kuyruk', 'queue'),
    ('sqs', 'queue'),
    ('gateway', 'api'),
    ('api', 'api'),
    ('load balancer', 'balancer'),
    ('balancer', 'balancer'),
    ('nginx', 'balancer'),
    ('cdn', 'cloud'),
    ('cloud', 'cloud'),
    ('bulut', 'cloud'),
    ('auth', 'auth'),
    ('kimlik', 'auth'),
    ('login', 'auth'),
    ('elastic', 'search'),
    ('search', 'search'),
    ('arama', 'search'),
    ('mail', 'mail'),
    ('notif', 'mail'),
    ('bildirim', 'mail'),
    ('sms', 'mail'),
    ('s3', 'storage'),
    ('storage', 'storage'),
    ('depolama', 'storage'),
    ('blob', 'storage'),
    ('mobile', 'mobile'),
    ('mobil', 'mobile'),
    ('ios', 'mobile'),
    ('android', 'mobile'),
    ('web', 'browser'),
    ('browser', 'browser'),
    ('tarayıcı', 'browser'),
    ('frontend', 'browser'),
    ('next.js', 'browser'),
    ('admin', 'browser'),
    ('user', 'user'),
    ('kullanıcı', 'user'),
    ('müşteri', 'user'),
    ('customer', 'user'),
    ('client', 'user'),
    ('stripe', 'brand:stripe'),
    ('paypal', 'brand:paypal'),
    ('github', 'brand:github'),
    ('slack', 'brand:slack'),
    ('payment', 'key'),
    ('ödeme', 'key'),
    ('webhook', 'webhook'),
    ('analytic', 'analytics'),
    ('analiz', 'analytics'),
    ('metric', 'analytics'),
    ('worker', 'worker'),
    ('cron', 'worker'),
    ('job', 'worker'),
    ('lambda', 'function'),
    ('function', 'function'),
    ('docker', 'container'),
    ('kubernetes', 'container'),
    ('k8s', 'container'),
    ('container', 'container'),
    ('server', 'server'),
    ('sunucu', 'server'),
    ('service', 'service'),
    ('servis', 'service'),
    ('hizmet', 'service'),
    ('kargo', 'thirdParty'),
    ('shipping', 'thirdParty'),
    ('third', 'thirdParty'),
    ('external', 'thirdParty'),
  ];

  static String _guessIcon(String label) {
    final text = ' ${label.toLowerCase()} ';
    for (final (hint, icon) in _iconHints) {
      if (text.contains(hint)) return icon;
    }
    return '';
  }

  static CanvasNode _node(
    String label,
    String detail, {
    String type = '',
    String icon = '',
    CanvasTone? tone,
    bool dashed = false,
  }) {
    final t = type.toLowerCase();
    final (kind, size, fallback) = switch (t) {
      'start' ||
      'end' ||
      'terminal' ||
      'pill' ||
      'state' => (CanvasKind.pill, const Size(156, 56), CanvasTone.green),
      'process' || 'step' || 'rounded' => (
        CanvasKind.rounded,
        const Size(176, 72),
        CanvasTone.neutral,
      ),
      'decision' ||
      'condition' ||
      'diamond' => (CanvasKind.diamond, const Size(176, 112), CanvasTone.amber),
      'cylinder' => (
        CanvasKind.cylinder,
        const Size(150, 100),
        CanvasTone.green,
      ),
      'document' || 'file' || 'report' => (
        CanvasKind.document,
        const Size(170, 90),
        CanvasTone.neutral,
      ),
      'cloud' => (CanvasKind.cloud, const Size(190, 110), CanvasTone.blue),
      'hexagon' => (
        CanvasKind.hexagon,
        const Size(170, 90),
        CanvasTone.neutral,
      ),
      'subprocess' => (
        CanvasKind.subprocess,
        const Size(176, 72),
        CanvasTone.neutral,
      ),
      'io' || 'input' || 'output' => (
        CanvasKind.parallelogram,
        const Size(180, 72),
        CanvasTone.neutral,
      ),
      'circle' || 'ellipse' => (
        CanvasKind.ellipse,
        const Size(150, 90),
        CanvasTone.neutral,
      ),
      'note' ||
      'sticky' => (CanvasKind.sticky, const Size.square(170), CanvasTone.amber),
      'text' || 'label' => (
        CanvasKind.text,
        Size(math.max(160, label.length * 8.0 + 24), 40),
        CanvasTone.none,
      ),
      _ => (CanvasKind.card, Size.zero, CanvasTone.neutral),
    };
    if (kind == CanvasKind.card) {
      // Type names such as "database" or "queue" double as icons.
      var glyph = icon == '-'
          ? ''
          : canvasIcons.containsKey(icon) || icon.startsWith('brand:')
          ? icon
          : canvasIcons.containsKey(t)
          ? t
          : _guessIcon('$label $detail');
      final lines = detail.isEmpty ? 0 : (detail.length / 30).ceil();
      return CanvasNode(
        kind: CanvasKind.card,
        rect: Rect.fromLTWH(
          0,
          0,
          220,
          detail.isEmpty ? 62 : 74 + 18.0 * lines.clamp(1, 3),
        ),
        title: label,
        description: detail,
        icon: glyph,
        style: CanvasStyle(
          fill: tone ?? fallback,
          pattern: dashed ? CanvasStroke.dashed : CanvasStroke.solid,
        ),
      );
    }
    final text = kind == CanvasKind.sticky && detail.isNotEmpty
        ? '$label\n$detail'
        : label;
    return CanvasNode(
      kind: kind,
      rect: Offset.zero & size,
      title: text,
      style: kind == CanvasKind.text
          ? const CanvasStyle(
              fill: CanvasTone.none,
              stroke: CanvasTone.none,
              textSize: 15,
            )
          : CanvasStyle(
              fill: tone ?? fallback,
              pattern: dashed ? CanvasStroke.dashed : CanvasStroke.solid,
            ),
    );
  }

  // ------------------------------------------------------------------ layout

  static const _pad = 22.0, _band = 50.0, _gap = 26.0;

  /// Longest-path layers; edges that close a cycle are ignored.
  static Map<String, int> _layers(
    List<String> keys,
    Iterable<(String, String)> edges,
  ) {
    final out = {for (final k in keys) k: <String>[]};
    for (final (a, b) in edges) {
      if (a != b && out.containsKey(a) && out.containsKey(b)) {
        if (!out[a]!.contains(b)) out[a]!.add(b);
      }
    }
    final state = <String, int>{};
    final order = <String>[];
    final dag = {for (final k in keys) k: <String>[]};
    void visit(String k) {
      state[k] = 1;
      for (final n in out[k]!) {
        if (state[n] == 1) continue; // back edge
        dag[k]!.add(n);
        if (state[n] == null) visit(n);
      }
      state[k] = 2;
      order.add(k);
    }

    for (final k in keys) {
      if (state[k] == null) visit(k);
    }
    final rank = {for (final k in keys) k: 0};
    for (final k in order.reversed) {
      for (final n in dag[k]!) {
        rank[n] = math.max(rank[n]!, rank[k]! + 1);
      }
    }
    return rank;
  }

  /// Builds the diagram at the origin; [CanvasController.paste] moves it.
  CanvasDocument build() {
    final vertical = _vertical;
    double main(Size s) => vertical ? s.height : s.width;
    double cross(Size s) => vertical ? s.width : s.height;
    Offset at(double m, double c) => vertical ? Offset(c, m) : Offset(m, c);

    final byId = {for (final i in _items) i.id: i};
    final unitOf = <String, String>{};
    final members = <String, List<_Item>>{};
    for (final i in _items) {
      final key = i.group == null ? 'n:${i.id}' : 'g:${i.group}';
      unitOf[i.id] = key;
      (members[key] ??= []).add(i);
    }
    final groups = {for (final g in _groups) 'g:${g.id}': g};

    // Lay out each unit on its own: a lone item, or a group's items in
    // layers of their own inside a section.
    final local = <String, Offset>{};
    final sizes = <String, Size>{};
    for (final entry in members.entries) {
      final key = entry.key;
      final list = entry.value;
      if (!groups.containsKey(key)) {
        final item = list.single;
        local[item.id] = Offset.zero;
        sizes[key] = item.node.rect.size;
        continue;
      }
      final ids = [for (final i in list) i.id];
      final rank = _layers(ids, [
        for (final l in _links)
          if (unitOf[l.from] == key && unitOf[l.to] == key) (l.from, l.to),
      ]);
      final layers = <int, List<_Item>>{};
      for (final i in list) {
        (layers[rank[i.id]!] ??= []).add(i);
      }
      final keys = layers.keys.toList()..sort();
      var m = _pad;
      var widest = 0.0;
      final placed = <(List<_Item>, double, double)>[];
      for (final k in keys) {
        final row = layers[k]!;
        final depth = row.fold(
          0.0,
          (v, i) => math.max(v, main(i.node.rect.size)),
        );
        final span =
            row.fold(0.0, (v, i) => v + cross(i.node.rect.size)) +
            _gap * (row.length - 1);
        widest = math.max(widest, span);
        placed.add((row, m, span));
        m += depth + _gap * 1.6;
      }
      final mainSize = m - _gap * 1.6 + _pad;
      for (final (row, m, span) in placed) {
        var c = _pad + (widest - span) / 2;
        for (final i in row) {
          final s = i.node.rect.size;
          // Centre each item on its layer's line.
          final depth = row.fold(
            0.0,
            (v, x) => math.max(v, main(x.node.rect.size)),
          );
          local[i.id] = at(m + (depth - main(s)) / 2, c);
          c += cross(s) + _gap;
        }
      }
      final crossSize = widest + _pad * 2;
      final size = vertical
          ? Size(crossSize, mainSize)
          : Size(mainSize, crossSize);
      // Room for the section title above the items.
      sizes[key] = Size(size.width, size.height + _band - _pad);
      for (final i in list) {
        local[i.id] = local[i.id]! + Offset(0, _band - _pad);
      }
      final minWidth = groups[key]!.label.length * 8.5 + 60;
      if (sizes[key]!.width < minWidth) {
        final extra = minWidth - sizes[key]!.width;
        sizes[key] = Size(minWidth, sizes[key]!.height);
        for (final i in list) {
          local[i.id] = local[i.id]! + Offset(extra / 2, 0);
        }
      }
    }

    // Place the units in layers along the main axis.
    final units = members.keys.toList();
    final unitLinks = [
      for (final l in _links)
        if (unitOf[l.from] != unitOf[l.to]) (unitOf[l.from]!, unitOf[l.to]!),
    ];
    final rank = _layers(units, unitLinks);
    final layers = <int, List<String>>{};
    for (final u in units) {
      (layers[rank[u]!] ??= []).add(u);
    }
    final order = layers.keys.toList()..sort();
    final origin = <String, Offset>{};
    final center = <String, double>{};
    final unitGap = vertical ? 56.0 : 44.0;
    final layerGap = vertical ? 96.0 : 128.0;
    var m = 0.0;
    for (final k in order) {
      final row = layers[k]!;
      // Order by where each unit's predecessors sit to keep lines short.
      double wish(String u) {
        final from = [
          for (final (a, b) in unitLinks)
            if (b == u && center.containsKey(a)) center[a]!,
        ];
        return from.isEmpty
            ? double.infinity
            : from.reduce((x, y) => x + y) / from.length;
      }

      final wishes = {for (final u in row) u: wish(u)};
      final indexed = row.indexed.toList()
        ..sort((x, y) {
          final c = wishes[x.$2]!.compareTo(wishes[y.$2]!);
          return c != 0 ? c : x.$1.compareTo(y.$1);
        });
      final sorted = [for (final (_, u) in indexed) u];
      final span =
          sorted.fold(0.0, (v, u) => v + cross(sizes[u]!)) +
          unitGap * (sorted.length - 1);
      final depth = sorted.fold(0.0, (v, u) => math.max(v, main(sizes[u]!)));
      var c = -span / 2;
      for (final u in sorted) {
        final s = sizes[u]!;
        origin[u] = at(m + (depth - main(s)) / 2, c);
        center[u] = c + cross(s) / 2;
        c += cross(s) + unitGap;
      }
      m += depth + layerGap;
    }

    final nodes = <CanvasNode>[];
    final titleOffset = title.isEmpty ? Offset.zero : const Offset(0, 64);
    final sectionIds = <String, String>{};
    for (final u in units) {
      final g = groups[u];
      if (g == null) continue;
      final section = CanvasNode(
        kind: CanvasKind.section,
        rect: (origin[u]! + titleOffset) & sizes[u]!,
        title: g.label,
        style: CanvasStyle(fill: g.tone),
      );
      sectionIds[u] = section.id;
      nodes.add(section);
    }
    final ids = <String, String>{};
    final foreign = <String, Set<String>>{};
    for (final l in _links) {
      if (l.fromColumn != null && l.toColumn != null) {
        (foreign[l.to] ??= {}).add(l.toColumn!);
      }
    }
    for (final i in _items) {
      final u = unitOf[i.id]!;
      var node = i.node.copyWith(
        rect: (origin[u]! + local[i.id]! + titleOffset) & i.node.rect.size,
        parent: sectionIds[u],
      );
      if (foreign[i.id] case final cols?) {
        node = node.copyWith(
          columns: [
            for (final c in node.columns)
              cols.contains(c.id) ? c.copyWith(foreign: true) : c,
          ],
        );
      }
      ids[i.id] = node.id;
      nodes.add(node);
    }
    if (title.isNotEmpty) {
      final bounds = nodes
          .map((n) => n.rect)
          .reduce((a, b) => a.expandToInclude(b));
      nodes.insert(
        0,
        CanvasNode(
          kind: CanvasKind.text,
          rect: Rect.fromLTWH(
            bounds.left,
            bounds.top - 64,
            math.max(240, title.length * 13.0 + 24),
            44,
          ),
          title: title,
          style: const CanvasStyle(
            fill: CanvasTone.none,
            stroke: CanvasTone.none,
            textSize: 24,
            align: TextAlign.left,
          ),
        ),
      );
    }
    final rects = {for (final n in nodes) n.id: n.rect};
    final edges = [
      for (final l in _links)
        if (ids[l.from] != null && ids[l.to] != null && byId[l.from] != null)
          _edge(
            l,
            ids[l.from]!,
            ids[l.to]!,
            _sides(rects[ids[l.from]]!, rects[ids[l.to]]!, vertical),
          ),
    ];
    return CanvasDocument(nodes: nodes, edges: edges);
  }

  /// Lines leave along the flow (bottom to top, or right to left) when the
  /// target lies ahead; otherwise the nearest sides are picked when drawn.
  static (CanvasSide?, CanvasSide?) _sides(Rect a, Rect b, bool vertical) {
    if (vertical) {
      if (b.top >= a.bottom - 1) return (CanvasSide.bottom, CanvasSide.top);
      if (b.bottom <= a.top + 1) return (CanvasSide.top, CanvasSide.bottom);
    } else {
      if (b.left >= a.right - 1) return (CanvasSide.right, CanvasSide.left);
      if (b.right <= a.left + 1) return (CanvasSide.left, CanvasSide.right);
    }
    return (null, null);
  }

  static CanvasEdge _edge(
    _Link l,
    String from,
    String to,
    (CanvasSide?, CanvasSide?) sides,
  ) {
    final relation = l.fromColumn != null && l.toColumn != null;
    return CanvasEdge(
      from: CanvasAnchor(
        from,
        column: l.fromColumn,
        side: relation ? null : sides.$1,
      ),
      to: CanvasAnchor(
        to,
        column: l.toColumn,
        side: relation ? null : sides.$2,
      ),
      label: l.label,
      dashed: l.dashed,
      start: relation
          ? CanvasMarker.one
          : l.both
          ? CanvasMarker.arrow
          : CanvasMarker.none,
      end: relation
          ? CanvasMarker.many
          : l.arrow
          ? CanvasMarker.arrow
          : CanvasMarker.none,
    );
  }
}
