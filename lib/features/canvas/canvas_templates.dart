import 'dart:ui';

import 'canvas_model.dart';
import 'canvas_sql.dart';

enum CanvasTemplate {
  blank('Blank'),
  brainstorm('Brainstorm'),
  roadmap('Project roadmap'),
  system('System architecture'),
  database('Database (ER)'),
  flowchart('Flowchart'),
  pipeline('Pipeline');

  const CanvasTemplate(this.label);
  final String label;

  CanvasDocument build(String Function(String) tr) {
    if (this == blank) return CanvasDocument();
    if (this == database) {
      return importCanvasSql('''
CREATE TABLE customers (id INTEGER PRIMARY KEY, email TEXT NOT NULL UNIQUE);
CREATE TABLE orders (id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES customers(id), total DECIMAL(10, 2));
CREATE TABLE order_items (id INTEGER PRIMARY KEY, order_id INTEGER REFERENCES orders(id), quantity INTEGER NOT NULL);
''').document;
    }
    final nodes = <CanvasNode>[];
    final edges = <CanvasEdge>[];
    CanvasNode add(
      String title,
      double x,
      double y, {
      CanvasKind kind = CanvasKind.card,
      String detail = '',
      String icon = '',
      CanvasTone fill = CanvasTone.neutral,
      String prefix = '',
      String? parent,
      double width = 206,
      double height = 94,
      bool dashed = false,
      String footer = '',
    }) {
      final n = CanvasNode(
        kind: kind,
        rect: Rect.fromLTWH(x, y, width, height),
        title: tr(title),
        description: detail.isEmpty ? '' : tr(detail),
        icon: icon,
        prefix: prefix,
        parent: parent,
        footer: footer.isEmpty ? '' : tr(footer),
        style: CanvasStyle(
          fill: fill,
          pattern: dashed ? CanvasStroke.dashed : CanvasStroke.solid,
        ),
      );
      nodes.add(n);
      return n;
    }

    void link(
      CanvasNode a,
      CanvasNode b, [
      String label = '',
      bool dashed = false,
    ]) {
      final vertical = a.rect.center.dx == b.rect.center.dx;
      edges.add(
        CanvasEdge(
          from: CanvasAnchor(
            a.id,
            side: vertical ? CanvasSide.bottom : CanvasSide.right,
          ),
          to: CanvasAnchor(
            b.id,
            side: vertical ? CanvasSide.top : CanvasSide.left,
          ),
          route: vertical ? CanvasRoute.straight : CanvasRoute.curved,
          label: label.isEmpty ? '' : tr(label),
          dashed: dashed,
        ),
      );
    }

    if (this == brainstorm) {
      final topic = add(
        'Main idea',
        348,
        210,
        icon: 'branch',
        fill: CanvasTone.violet,
        detail: 'What problem are we solving?',
        width: 228,
        height: 112,
      );
      for (final (i, (label, tone)) in const [
        ('Questions', CanvasTone.blue),
        ('Ideas', CanvasTone.amber),
        ('Risks', CanvasTone.red),
        ('Next steps', CanvasTone.green),
      ].indexed) {
        final left = i.isEven;
        final child = add(
          label,
          left ? 54 : 696,
          i < 2 ? 52 : 332,
          kind: CanvasKind.sticky,
          fill: tone,
          width: 174,
          height: 148,
        );
        edges.add(
          CanvasEdge(
            from: CanvasAnchor(
              topic.id,
              side: left ? CanvasSide.left : CanvasSide.right,
            ),
            to: CanvasAnchor(
              child.id,
              side: left ? CanvasSide.right : CanvasSide.left,
            ),
            tone: tone,
            route: CanvasRoute.curved,
          ),
        );
      }
    } else if (this == roadmap) {
      CanvasNode? previous;
      for (final (i, (label, detail, tone, icon)) in const [
        ('Now', 'Research', CanvasTone.blue, 'search'),
        ('Up next', 'Design', CanvasTone.violet, 'service'),
        ('Later', 'Launch', CanvasTone.green, 'rocket'),
      ].indexed) {
        final x = 40.0 + i * 318;
        final section = add(
          label,
          x,
          70,
          kind: CanvasKind.section,
          prefix: '0${i + 1}',
          fill: tone,
          width: 266,
          height: 300,
        );
        final milestone = add(
          detail,
          x + 20,
          94,
          parent: section.id,
          icon: icon,
          fill: tone,
          width: 226,
          height: 82,
        );
        add(
          'Next steps',
          x + 20,
          205,
          kind: CanvasKind.sticky,
          fill: tone,
          width: 226,
          height: 142,
          parent: section.id,
        );
        if (previous != null) link(previous, milestone);
        previous = milestone;
      }
    } else if (this == pipeline) {
      CanvasNode section(
        String title,
        String prefix,
        double x, {
        bool filled = false,
      }) => add(
        title,
        x,
        100,
        kind: CanvasKind.section,
        prefix: prefix,
        width: 238,
        height: 320,
        fill: filled ? CanvasTone.violet : CanvasTone.none,
      );
      final signals = section('Signals', '01', 48);
      final triggers = section('Triggers', '02', 358);
      final delivery = section('Delivery', '03', 668, filled: true);
      final push = add(
        'Push event',
        64,
        120,
        icon: 'branch',
        detail: 'A change lands on the main branch',
        parent: signals.id,
      );
      final pr = add(
        'Pull request',
        64,
        272,
        icon: 'brand:github',
        detail: 'A teammate requests review',
        parent: signals.id,
        dashed: true,
      );
      final inspect = add(
        'Change detection',
        374,
        120,
        icon: 'search',
        detail: 'Scope work by the files that changed',
        parent: triggers.id,
      );
      final checks = add(
        'Review checks',
        374,
        272,
        icon: 'checks',
        detail: 'Run the review workflow',
        parent: triggers.id,
      );
      final build = add(
        'Build & test',
        684,
        120,
        icon: 'terminal',
        detail: '- [x] Compile\n- [ ] Run tests',
        parent: delivery.id,
        height: 108,
      );
      final deploy = add(
        'Deploy',
        684,
        284,
        icon: 'rocket',
        detail: 'Release to production',
        parent: delivery.id,
        footer: 'Production',
        height: 110,
      );
      link(push, inspect);
      link(pr, checks, 'Open PR', true);
      link(inspect, build, 'Small');
      link(checks, deploy, 'Merge');
      link(build, deploy);
    } else if (this == system) {
      final client = add(
        'Browser',
        60,
        158,
        icon: 'browser',
        detail: 'Web client',
        fill: CanvasTone.blue,
      );
      final api = add(
        'API gateway',
        360,
        158,
        icon: 'api',
        detail: 'Routing and authentication',
      );
      final service = add(
        'Application service',
        660,
        158,
        icon: 'service',
        detail: 'Business logic',
        fill: CanvasTone.violet,
      );
      final data = add(
        'Database',
        960,
        80,
        icon: 'database',
        detail: 'PostgreSQL',
        fill: CanvasTone.green,
      );
      final cache = add(
        'Cache',
        960,
        236,
        icon: 'cache',
        detail: 'Redis',
        dashed: true,
      );
      link(client, api, 'HTTPS');
      link(api, service);
      link(service, data, 'SQL');
      link(service, cache, '', true);
    } else {
      final start = add(
        'Start',
        48,
        152,
        kind: CanvasKind.pill,
        fill: CanvasTone.green,
        width: 124,
        height: 58,
      );
      final process = add(
        'Process request',
        258,
        145,
        width: 160,
        height: 72,
        kind: CanvasKind.rounded,
      );
      final decision = add(
        'Approved?',
        502,
        125,
        width: 160,
        height: 112,
        kind: CanvasKind.diamond,
        fill: CanvasTone.amber,
      );
      final end = add(
        'Done',
        750,
        152,
        width: 124,
        height: 58,
        kind: CanvasKind.pill,
        fill: CanvasTone.green,
      );
      final retry = add(
        'Request changes',
        502,
        314,
        width: 160,
        height: 72,
        kind: CanvasKind.rounded,
        dashed: true,
      );
      link(start, process);
      link(process, decision);
      link(decision, end, 'Yes');
      link(decision, retry, 'No', true);
    }
    return CanvasDocument(nodes: nodes, edges: edges);
  }
}
