import 'dart:ui';

import '../../core/util/ids.dart';
import 'canvas_layout.dart';
import 'canvas_model.dart';

enum CanvasSqlDialect {
  postgres('PostgreSQL'),
  mysql('MySQL'),
  sqlite('SQLite');

  const CanvasSqlDialect(this.label);
  final String label;
}

typedef CanvasSqlImport = ({CanvasDocument document, int skipped});

final _tokenPattern = RegExp(
  r'''\s+|--[^\r\n]*|/\*[\s\S]*?\*/|'(?:''|\\.|[^'])*'|"(?:[\x22]{2}|[^"])*"|\x60(?:[\x60]{2}|[^\x60])*\x60|\[[^\]]+\]|[\w$]+|[^\s]''',
);

class _SqlToken {
  const _SqlToken(this.raw);
  final String raw;
  String get keyword => raw.toUpperCase();
  bool get isName => RegExp(r'^[\w$"\x60\[]').hasMatch(raw);
  String get name {
    if (raw.length < 2 || !const [34, 96, 91].contains(raw.codeUnitAt(0))) {
      return raw;
    }
    return raw.substring(1, raw.length - 1).replaceAll(raw[0] * 2, raw[0]);
  }
}

List<List<_SqlToken>> _split(List<_SqlToken> tokens, String delimiter) {
  final out = <List<_SqlToken>>[];
  var depth = 0;
  var current = <_SqlToken>[];
  for (final t in tokens) {
    if (t.raw == delimiter && (delimiter == ';' || depth == 0)) {
      if (current.isNotEmpty) out.add(current);
      current = [];
      depth = 0;
    } else {
      current.add(t);
      if (t.raw == '(') depth++;
      if (t.raw == ')' && depth > 0) depth--;
    }
  }
  if (current.isNotEmpty) out.add(current);
  return out;
}

class _SqlReader {
  _SqlReader(this.tokens);
  final List<_SqlToken> tokens;
  int index = 0;
  String? get next => index < tokens.length ? tokens[index].keyword : null;

  bool take(String key) {
    if (next != key) return false;
    index++;
    return true;
  }

  String? name() {
    if (index >= tokens.length || !tokens[index].isName) return null;
    return tokens[index++].name;
  }

  String? qualified() {
    var value = name();
    if (value == null) return null;
    while (take('.')) {
      final part = name();
      if (part == null) return null;
      value = '$value.$part';
    }
    return value;
  }

  List<_SqlToken>? parens() {
    if (!take('(')) return null;
    final start = index;
    var level = 1;
    while (index < tokens.length) {
      final token = tokens[index++].raw;
      if (token == '(') level++;
      if (token == ')' && --level == 0) return tokens.sublist(start, index - 1);
    }
    return null;
  }

  List<String> names() => _split(
    parens() ?? [],
    ',',
  ).map((part) => _SqlReader(part).name()).nonNulls.toList();
}

typedef _Reference = ({List<String> local, String table, List<String> remote});

class _TableDefinition {
  _TableDefinition(this.name);
  final String name;
  final columns = <CanvasColumn>[];
  final primary = <String>{};
  final unique = <String>{};
  final uniqueGroups = <List<String>>[];
  final refs = <_Reference>[];
  int skipped = 0;

  void reference(_SqlReader r, List<String> local) {
    final target = r.qualified();
    if (target == null || local.isEmpty) {
      skipped++;
      return;
    }
    refs.add((local: local, table: target, remote: r.names()));
  }

  void readPart(List<_SqlToken> tokens) {
    final r = _SqlReader(tokens);
    if (r.take('CONSTRAINT')) r.name();
    if (r.take('PRIMARY') && r.take('KEY')) {
      primary.addAll(r.names().map((s) => s.toLowerCase()));
      return;
    }
    if (r.take('UNIQUE')) {
      if (!r.take('KEY')) r.take('INDEX');
      if (r.next != '(') r.name();
      final fields = r.names();
      if (fields.length == 1) unique.add(fields.single.toLowerCase());
      if (fields.length > 1) uniqueGroups.add(fields);
      if (fields.isEmpty) skipped++;
      return;
    }
    if (r.take('FOREIGN') && r.take('KEY')) {
      if (r.next != '(') r.name();
      final fields = r.names();
      if (r.take('REFERENCES')) {
        reference(r, fields);
      } else {
        skipped++;
      }
      return;
    }
    if (const {
      'CHECK',
      'KEY',
      'INDEX',
      'EXCLUDE',
      'FULLTEXT',
      'SPATIAL',
    }.contains(r.next)) {
      skipped++;
      return;
    }
    final name = r.name();
    if (name == null) {
      skipped++;
      return;
    }
    const constraints = {
      'CONSTRAINT',
      'PRIMARY',
      'NOT',
      'NULL',
      'UNIQUE',
      'REFERENCES',
      'DEFAULT',
      'CHECK',
      'COLLATE',
      'GENERATED',
      'AUTO_INCREMENT',
      'AUTOINCREMENT',
      'COMMENT',
    };
    final type = <String>[];
    while (r.next != null && !constraints.contains(r.next)) {
      if (r.next == '(') {
        final options = r.parens();
        if (options == null) break;
        type.add(
          '(${options.map((t) => t.raw).join(' ').replaceAll(' ,', ',')})',
        );
      } else {
        type.add(tokens[r.index++].raw);
      }
    }
    var pk = false, isUnique = false, nullable = true, fk = false;
    while (r.next != null) {
      if (r.take('PRIMARY')) {
        pk = r.take('KEY');
      } else if (r.take('UNIQUE')) {
        isUnique = true;
      } else if (r.take('NOT')) {
        if (r.take('NULL')) nullable = false;
      } else if (r.take('REFERENCES')) {
        reference(r, [name]);
        fk = true;
      } else if (r.next == '(') {
        r.parens();
      } else {
        r.index++;
      }
    }
    if (columns.any((c) => c.name.toLowerCase() == name.toLowerCase())) {
      skipped++;
      return;
    }
    columns.add(
      CanvasColumn(
        name: name,
        type: type.isEmpty ? 'TEXT' : type.join(' ').replaceAll(' (', '('),
        primary: pk,
        foreign: fk,
        unique: isUnique,
        nullable: nullable && !pk,
      ),
    );
  }

  CanvasNode node() => CanvasNode(
    kind: CanvasKind.table,
    title: name,
    rect: const Rect.fromLTWH(72, 72, 210, 120),
    style: const CanvasStyle(fill: CanvasTone.blue),
    primaryOrder: _ids(primary),
    uniqueGroups: [
      for (final group in uniqueGroups)
        if (_ids(group) case final ids when ids.length == group.length) ids,
    ],
    columns: columns.map((c) {
      final key = c.name.toLowerCase();
      final pk = c.primary || primary.contains(key);
      return c.copyWith(
        primary: pk,
        unique: c.unique || unique.contains(key),
        nullable: !pk && c.nullable,
        foreign:
            c.foreign ||
            refs.any((r) => r.local.any((l) => l.toLowerCase() == key)),
      );
    }).toList(),
  ).fitTable();

  List<String> _ids(Iterable<String> names) => [
    for (final name in names)
      if (columns
              .where((c) => c.name.toLowerCase() == name.toLowerCase())
              .firstOrNull
          case final column?)
        column.id,
  ];
}

CanvasSqlImport importCanvasSql(String source) {
  final tokens = _tokenPattern
      .allMatches(source)
      .map((m) => m[0]!)
      .where(
        (s) =>
            s.trim().isNotEmpty && !s.startsWith('--') && !s.startsWith('/*'),
      )
      .map(_SqlToken.new)
      .toList();
  final definitions = <String, _TableDefinition>{};
  final alterations = <(String, List<_SqlToken>)>[];
  var skipped = 0;
  for (final statement in _split(tokens, ';')) {
    final r = _SqlReader(statement);
    if (r.take('ALTER') && r.take('TABLE')) {
      final name = r.qualified();
      if (name != null &&
          r.take('ADD') &&
          (r.next == 'FOREIGN' || r.next == 'CONSTRAINT')) {
        alterations.add((name.toLowerCase(), statement.sublist(r.index)));
      } else {
        skipped++;
      }
      continue;
    }
    if (!r.take('CREATE')) {
      skipped++;
      continue;
    }
    if (!r.take('TEMP') && !r.take('TEMPORARY')) r.take('UNLOGGED');
    if (!r.take('TABLE')) {
      skipped++;
      continue;
    }
    if (r.take('IF')) {
      r.take('NOT');
      r.take('EXISTS');
    }
    final name = r.qualified(), body = r.parens();
    if (name == null ||
        body == null ||
        definitions.containsKey(name.toLowerCase())) {
      skipped++;
      continue;
    }
    final table = _TableDefinition(name);
    for (final part in _split(body, ',')) {
      table.readPart(part);
    }
    skipped += table.skipped;
    if (table.columns.isEmpty) {
      skipped++;
      continue;
    }
    definitions[name.toLowerCase()] = table;
  }
  for (final (name, constraint) in alterations) {
    final definition = definitions[name];
    if (definition == null) {
      skipped++;
    } else {
      final previous = definition.skipped;
      definition.readPart(constraint);
      skipped += definition.skipped - previous;
    }
  }
  final tables = definitions.map((id, def) => MapEntry(id, def.node()));
  final edges = <CanvasEdge>[];
  CanvasColumn? field(CanvasNode n, String name) => n.columns
      .where((c) => c.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;
  for (final entry in definitions.entries) {
    final local = tables[entry.key]!;
    for (final ref in entry.value.refs) {
      final schema = entry.key.split('.')..removeLast();
      final target = ref.table.toLowerCase();
      final remote = tables[[...schema, target].join('.')] ?? tables[target];
      if (remote == null) {
        skipped++;
        continue;
      }
      final remoteFields = ref.remote.isEmpty
          ? remote.primaryColumns.map((c) => c.name).toList()
          : ref.remote;
      if (remoteFields.length != ref.local.length) {
        skipped++;
        continue;
      }
      final keys = [
        for (final (i, name) in ref.local.indexed)
          (field(local, name), field(remote, remoteFields[i])),
      ];
      if (keys.any((key) => key.$1 == null || key.$2 == null)) {
        skipped++;
        continue;
      }
      final relationship = keys.length > 1 ? newId() : null;
      final localIds = keys.map((key) => key.$1!.id).toSet();
      final unique =
          keys.length == 1 && keys.single.$1!.unique ||
          [
            ...local.uniqueGroups,
            local.primaryColumns.map((c) => c.id).toList(),
          ].any(
            (group) =>
                group.length == localIds.length && localIds.containsAll(group),
          );
      for (final (localColumn, remoteColumn) in keys) {
        final fk = localColumn!, pk = remoteColumn!;
        edges.add(
          CanvasEdge(
            from: CanvasAnchor(remote.id, column: pk.id),
            to: CanvasAnchor(local.id, column: fk.id),
            start: CanvasMarker.one,
            end: unique ? CanvasMarker.one : CanvasMarker.many,
            relationship: relationship,
          ),
        );
      }
    }
  }
  return (
    document: layoutCanvas(
      CanvasDocument(nodes: tables.values, edges: edges),
      {},
    ),
    skipped: skipped,
  );
}

String exportCanvasSql(CanvasDocument doc, CanvasSqlDialect dialect) {
  final quote = dialect == CanvasSqlDialect.mysql
      ? String.fromCharCode(96)
      : '"';
  String identifier(String name) =>
      '$quote${name.replaceAll(quote, quote * 2)}$quote';
  String name(CanvasNode n) =>
      (n.title.trim().isEmpty ? 'table_${n.id}' : n.title)
          .split('.')
          .map(identifier)
          .join('.');
  String type(String input) {
    final value = input.trim().replaceAll(RegExp(r'[;\r\n]'), '');
    if (value.isEmpty) return 'TEXT';
    final normalized = value.toUpperCase();
    if (dialect == CanvasSqlDialect.sqlite) {
      if (normalized.contains('INT') || normalized == 'SERIAL') {
        return 'INTEGER';
      }
      if (normalized.contains('CHAR') ||
          normalized.contains('TEXT') ||
          normalized == 'JSONB' ||
          normalized == 'UUID') {
        return 'TEXT';
      }
      if (normalized == 'BYTEA' || normalized.contains('BLOB')) return 'BLOB';
    }
    if (dialect == CanvasSqlDialect.mysql) {
      if (normalized == 'BYTEA') return 'BLOB';
      if (normalized == 'JSONB') return 'JSON';
      if (normalized == 'UUID') return 'CHAR(36)';
    }
    if (dialect == CanvasSqlDialect.postgres &&
        const {'BLOB', 'LONGBLOB', 'MEDIUMBLOB'}.contains(normalized)) {
      return 'BYTEA';
    }
    return value;
  }

  final tables = doc.nodes
      .where((n) => n.kind == CanvasKind.table && n.columns.isNotEmpty)
      .toList();
  final links = <(String, String, String), List<(String, String)>>{};
  final tableIds = tables.map((n) => n.id).toSet();
  for (final edge in doc.edges) {
    var target = doc.byId[edge.from.node], source = doc.byId[edge.to.node];
    var pk = target?.columns.where((c) => c.id == edge.from.column).firstOrNull;
    var fk = source?.columns.where((c) => c.id == edge.to.column).firstOrNull;
    if (pk == null ||
        fk == null ||
        source == null ||
        target == null ||
        !tableIds.contains(source.id) ||
        !tableIds.contains(target.id)) {
      continue;
    }
    if (edge.relationship == null && !pk.primary && !pk.unique && fk.primary) {
      (pk, fk) = (fk, pk);
      (target, source) = (source, target);
    }
    final key = (source.id, target.id, edge.relationship ?? edge.id);
    (links[key] ??= []).add((identifier(fk.name), identifier(pk.name)));
  }

  final ordered = <CanvasNode>[];
  final pending = {for (final table in tables) table.id: table};
  final dependencies = <String, Set<String>>{};
  for (final (source, target, _) in links.keys) {
    if (source != target) (dependencies[source] ??= {}).add(target);
  }
  while (pending.isNotEmpty) {
    final next =
        pending.values
            .where(
              (table) =>
                  dependencies[table.id]?.every(
                    (id) => !pending.containsKey(id),
                  ) ??
                  true,
            )
            .firstOrNull ??
        pending.values.first;
    pending.remove(next.id);
    ordered.add(next);
  }

  final created = <String>{};
  final statements = <String>[];
  final lateConstraints = <String>{};
  for (final node in ordered) {
    final primary = node.primaryColumns.toList();
    final fieldNames = {for (final c in node.columns) c.id: identifier(c.name)};
    final fields = [
      for (final c in node.columns)
        '${identifier(c.name)} ${type(c.type)}${!c.nullable || c.primary ? ' NOT NULL' : ''}'
            '${c.unique && !c.primary ? ' UNIQUE' : ''}',
      if (primary.isNotEmpty)
        'PRIMARY KEY (${primary.map((c) => identifier(c.name)).join(', ')})',
      for (final group in node.uniqueGroups)
        if (group.isNotEmpty && group.every(fieldNames.containsKey))
          'UNIQUE (${group.map((id) => fieldNames[id]).join(', ')})',
    ];
    final inline = <String>{};
    created.add(node.id);
    for (final entry in links.entries.where((link) => link.key.$1 == node.id)) {
      final target = doc.byId[entry.key.$2]!;
      final columns = entry.value.map((pair) => pair.$1).join(', ');
      final references = entry.value.map((pair) => pair.$2).join(', ');
      final constraint =
          'FOREIGN KEY ($columns) REFERENCES ${name(target)} ($references)';
      if (dialect == CanvasSqlDialect.sqlite || created.contains(target.id)) {
        inline.add(constraint);
      } else {
        lateConstraints.add('ALTER TABLE ${name(node)} ADD $constraint;');
      }
    }
    fields.addAll(inline);
    statements.add(
      'CREATE TABLE ${name(node)} (\n  ${fields.join(',\n  ')}\n);',
    );
  }
  return [...statements, ...lateConstraints].join('\n\n');
}
