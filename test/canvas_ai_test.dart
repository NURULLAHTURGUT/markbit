import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/features/canvas/canvas_ai.dart';
import 'package:markbit/features/canvas/canvas_model.dart';

const spec = '''
{"title":"E-ticaret mimarisi","direction":"LR",
 "groups":[{"id":"clients","label":"İstemciler","tone":"blue"},
           {"id":"services","label":"Servisler","tone":"violet"},
           {"id":"data","label":"Veri","tone":"green"}],
 "nodes":[{"id":"web","label":"Web","detail":"Next.js","icon":"browser","group":"clients"},
          {"id":"mobile","label":"Mobil","icon":"mobile","group":"clients"},
          {"id":"gw","label":"API Gateway","detail":"Auth + rate limit","icon":"api"},
          {"id":"orders","label":"Sipariş","group":"services"},
          {"id":"cart","label":"Sepet","group":"services"},
          {"id":"pg","label":"PostgreSQL","icon":"database","group":"data"},
          {"id":"redis","label":"Redis","group":"data"}],
 "tables":[{"id":"users","name":"users","columns":[{"name":"id","type":"INTEGER","pk":true}]},
           {"id":"order_rows","name":"orders","columns":[{"name":"id","type":"INTEGER","pk":true},{"name":"user_id","type":"INTEGER"}]}],
 "edges":[{"from":"web","to":"gw"},{"from":"mobile","to":"gw"},
          {"from":"gw","to":"orders","label":"REST"},{"from":"gw","to":"cart"},
          {"from":"orders","to":"pg"},{"from":"cart","to":"redis","dashed":true},
          {"from":"order_rows.user_id","to":"users.id"},{"from":"gw","to":"missing"}]}
''';

const mermaid = '''flowchart TD
    U["Kullanıcı<br/>Web / Mobil"] --> CDN["CDN"]
    CDN --> GW["API Gateway<br/>Auth + Rate Limit"]
    subgraph services [Servisler]
      CAT["Katalog Servisi"]
      ORDER["Sipariş Servisi"]
    end
    GW --> CAT
    GW --> ORDER
    CAT --> PG[("PostgreSQL")]
''';

void expectTidy(CanvasDocument doc) {
  final items = doc.nodes.where((n) => n.kind != CanvasKind.section).toList();
  for (var i = 0; i < items.length; i++) {
    for (var j = i + 1; j < items.length; j++) {
      expect(
        items[i].rect.overlaps(items[j].rect),
        isFalse,
        reason: '${items[i].title} overlaps ${items[j].title}',
      );
    }
  }
  for (final n in doc.nodes.where((n) => n.parent != null)) {
    expect(doc.byId[n.parent]!.rect.contains(n.rect.center), isTrue);
  }
  final sections = doc.nodes
      .where((n) => n.kind == CanvasKind.section)
      .toList();
  for (var i = 0; i < sections.length; i++) {
    for (var j = i + 1; j < sections.length; j++) {
      expect(sections[i].rect.overlaps(sections[j].rect), isFalse);
    }
  }
}

void main() {
  test('a canvas spec becomes grouped, connected items', () {
    final diagram = CanvasAiDiagram.fromMarkdown(
      'Hazır.\n\n```markbit-canvas\n$spec```\nTuvale ekledim.',
    )!;
    expect(diagram.itemCount, 9);
    expect(diagram.groupCount, 3);
    // The edge to a missing id is dropped.
    expect(diagram.linkCount, 7);
    final doc = diagram.build();
    expectTidy(doc);
    expect(doc.nodes.where((n) => n.kind == CanvasKind.section), hasLength(3));
    final title = doc.nodes.firstWhere((n) => n.kind == CanvasKind.text);
    expect(title.title, 'E-ticaret mimarisi');
    final web = doc.nodes.firstWhere((n) => n.title == 'Web');
    final gw = doc.nodes.firstWhere((n) => n.title == 'API Gateway');
    final pg = doc.nodes.firstWhere((n) => n.title == 'PostgreSQL');
    expect(web.rect.left, lessThan(gw.rect.left));
    expect(gw.rect.left, lessThan(pg.rect.left));
    expect(web.icon, 'browser');
    expect(pg.icon, 'database');
    // Relationships run from the referenced key to the foreign key.
    final relation = doc.edges.firstWhere((e) => e.from.column != null);
    final users = doc.nodes.firstWhere((n) => n.title == 'users');
    final orders = doc.nodes.firstWhere((n) => n.title == 'orders');
    expect(relation.from.node, users.id);
    expect(relation.to.node, orders.id);
    expect(relation.end, CanvasMarker.many);
    expect(orders.columns.last.foreign, isTrue);
  });

  test('a Mermaid flowchart with a subgraph becomes a diagram', () {
    final diagram = CanvasAiDiagram.fromMarkdown('```mermaid\n$mermaid```')!;
    expect(diagram.itemCount, 6);
    expect(diagram.groupCount, 1);
    final doc = diagram.build();
    expectTidy(doc);
    final gw = doc.nodes.firstWhere((n) => n.title == 'API Gateway');
    expect(gw.description, 'Auth + Rate Limit');
    expect(gw.icon, 'api');
    final user = doc.nodes.firstWhere((n) => n.title == 'Kullanıcı');
    // Top to bottom.
    expect(user.rect.top, lessThan(gw.rect.top));
    final pg = doc.nodes.firstWhere((n) => n.title == 'PostgreSQL');
    expect(pg.kind, CanvasKind.cylinder);
    final section = doc.nodes.firstWhere((n) => n.kind == CanvasKind.section);
    expect(section.title, 'Servisler');
  });

  test('a mind map becomes a left-to-right tree', () {
    final diagram = CanvasAiDiagram.fromMarkdown(
      '```markbit-visual\n{"version":1,"kind":"mindmap","style":"bar","title":"Plan","items":['
      '{"label":"Plan","depth":0},{"label":"A","depth":1},'
      '{"label":"A1","depth":2},{"label":"B","depth":1}]}\n```',
    )!;
    final doc = diagram.build();
    expectTidy(doc);
    expect(doc.edges, hasLength(3));
  });

  test('cycles and answers without diagrams', () {
    expect(CanvasAiDiagram.fromMarkdown('Just text'), isNull);
    final cyclic = CanvasAiDiagram.parse(
      '{"nodes":[{"id":"a","label":"A"},{"id":"b","label":"B"}],'
      '"edges":[{"from":"a","to":"b"},{"from":"b","to":"a"}]}',
    )!;
    expectTidy(cyclic.build());
    expect(
      canvasPlainText('## Başlık\n\n- **Bir**\n```js\nx\n```\n> [!tip] Not'),
      'Başlık\n\n• Bir\nNot',
    );
  });
}
