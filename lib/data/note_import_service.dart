import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../application/library_notifier.dart';
import '../core/util/ids.dart';
import '../domain/languages.dart';
import 'models/note.dart';
import 'note_images.dart';

class ImportCandidate {
  ImportCandidate({
    required this.path,
    required this.note,
    required this.tags,
    required this.folders,
    this.duplicate = false,
    this.warnings = const [],
  });
  final String path;
  final Note note;
  final List<String> tags;
  final List<String> folders;
  final bool duplicate;
  final List<String> warnings;

  ImportCandidate copyWith({List<String>? folders, bool? duplicate}) =>
      ImportCandidate(
        path: path,
        note: note,
        tags: tags,
        folders: folders ?? this.folders,
        duplicate: duplicate ?? this.duplicate,
        warnings: warnings,
      );
}

class ImportPlan {
  const ImportPlan(this.files, this.skipped, {this.unreadable = const []});
  final List<ImportCandidate> files;
  final List<String> skipped;

  /// The part of [skipped] with a supported type: too large, not UTF-8 text
  /// or not accessible.
  final List<String> unreadable;
}

/// Rewrites a Markdown body during import (e.g. Obsidian `![[embeds]]`) and
/// may add tags. Runs before local images are embedded.
typedef ImportTransform =
    Future<String> Function(String body, String path, List<String> tags);

/// The most cells (rows times columns) one CSV table may hold.
const _csvMaxCells = 500000;

/// Comma-separated text as a Markdown table, the first record as its header.
/// Cell text stays literal, line breaks become `<br>` and uneven records are
/// padded so no value is lost. Throws [FormatException] for an empty file, a
/// broken quoted value or a table too large for one note.
String csvToMarkdownTable(String csv) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false, closed = false;
  var width = 0;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
    closed = false;
  }

  void endRow() {
    endCell();
    // A blank line is not a record, except in a one-column table.
    if (width > 1 && row.length == 1 && row.first.isEmpty) {
      row = [];
      return;
    }
    if (row.length > width) width = row.length;
    rows.add(row);
    row = [];
    if (rows.length * width > _csvMaxCells) {
      throw const FormatException('CSV table is too large');
    }
  }

  for (var i = csv.startsWith('\uFEFF') ? 1 : 0; i < csv.length; i++) {
    final c = csv[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < csv.length && csv[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
        closed = true;
      }
    } else if (c == ',') {
      endCell();
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < csv.length && csv[i + 1] == '\n') i++;
      endRow();
    } else if (closed) {
      throw const FormatException('Text after a closing quote');
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else {
      cell.write(c);
    }
  }
  if (quoted) throw const FormatException('Unclosed quoted value');
  if (closed || cell.isNotEmpty || row.isNotEmpty) endRow();
  if (rows.isEmpty) throw const FormatException('Empty CSV file');

  String line(List<String> cells) =>
      '| ${[for (var i = 0; i < width; i++) i < cells.length ? _csvCell(cells[i]) : ''].join(' | ')} |';
  return [
    line(rows.first),
    '|${' --- |' * width}',
    for (final r in rows.skip(1)) line(r),
  ].join('\n');
}

// Web addresses are left alone so they still link.
final _csvUrlOrMarkup = RegExp(
  r'(https?://[^\s|<>"\\\x60]+)|[\\\x60*_{}\[\]<>~|$]|=(?==)|(?<==)=|&(?=#?\w+;)',
);

String _csvCell(String value) => value
    .replaceAllMapped(_csvUrlOrMarkup, (m) => m[1] ?? '\\${m[0]}')
    .replaceAll(RegExp(r'\r\n?|\n'), '<br>');

/// Scans without changing the library. Images are embedded for portable notes.
abstract final class NoteImportService {
  /// Equal for notes with the same kind, title and text. Pictures count by
  /// their data: an import has them in the text, a saved note beside it.
  static String fingerprint(Note note) {
    final text = NoteImages.expand(note).replaceAll('\r\n', '\n').trimRight();
    return '${note.kind.name}\u0000${note.title}\u0000$text';
  }

  static Future<ImportPlan> prepare(
    List<String> paths,
    Library library, {
    String? root,
    ImportTransform? transform,
    String Function(String name)? cleanName,
    bool csv = false,
  }) async {
    final files = <ImportCandidate>[];
    final skipped = <String>[];
    final unreadable = <String>[];
    final seen = {
      for (final n in library.notes.values)
        // The text of a locked note is not known.
        if (!n.isLocked) fingerprint(n),
    };
    for (final path in paths) {
      final ext = p.extension(path).replaceFirst('.', '').toLowerCase();
      final markdown = ['md', 'markdown', 'txt'].contains(ext);
      final language = Languages.all
          .where((l) => l.extension == ext)
          .firstOrNull;
      // Imported as a Markdown table note; [transform] does not apply.
      final table = csv && ext == 'csv';
      if (!markdown && !table && language == null) {
        skipped.add(path);
        continue;
      }
      try {
        final file = File(path);
        if (await file.length() > 32 * 1024 * 1024) {
          skipped.add(path);
          unreadable.add(path);
          continue;
        }
        final content = (await file.readAsString()).replaceFirst(
          RegExp(r'^\uFEFF'),
          '',
        );
        var title = markdown || table
            ? p.basenameWithoutExtension(path)
            : p.basename(path);
        if (cleanName != null) title = cleanName(title);
        var body = table ? csvToMarkdownTable(content) : content;
        final tags = <String>[];
        var status = NoteStatus.none;
        final stat = await file.stat();
        var created = stat.changed;
        var updated = stat.modified;
        if (markdown && content.startsWith('---')) {
          final close = RegExp(
            r'^---\s*\r?$',
            multiLine: true,
          ).allMatches(content).skip(1).firstOrNull;
          if (close != null) {
            body = content
                .substring(close.end)
                .replaceFirst(RegExp(r'^\r?\n+'), '');
            String? listKey;
            for (final line in const LineSplitter().convert(
              content.substring(3, close.start),
            )) {
              // YAML block lists ("tags:" followed by "  - a" lines).
              final item = RegExp(r'^\s*-\s+(.+)$').firstMatch(line);
              if (item != null && listKey == 'tags') {
                tags.add(_unquote(item[1]!).replaceFirst('#', ''));
                continue;
              }
              final colon = line.indexOf(':');
              if (colon < 0) continue;
              final key = line.substring(0, colon).trim();
              final value = line.substring(colon + 1).trim();
              listKey = value.isEmpty ? key : null;
              switch (key) {
                case 'title':
                  title = _unquote(value);
                case 'status':
                  status = NoteStatus.parse(value);
                case 'created':
                  created = DateTime.tryParse(_unquote(value)) ?? created;
                case 'updated':
                  updated = DateTime.tryParse(_unquote(value)) ?? updated;
                case 'tags':
                  try {
                    tags.addAll(
                      (jsonDecode(value) as List).whereType<String>(),
                    );
                  } catch (_) {
                    tags.addAll(
                      value
                          .replaceAll(RegExp(r'^\[|\]$'), '')
                          .split(',')
                          .map((t) => _unquote(t).replaceFirst('#', ''))
                          .where((s) => s.isNotEmpty),
                    );
                  }
              }
            }
          }
        }
        final warnings = <String>[];
        if (markdown && transform != null) {
          body = await transform(body, path, tags);
        }
        if (markdown) {
          // A single file only embeds images from its own folder.
          body = await embedImages(
            body,
            p.dirname(path),
            warnings,
            root: root ?? p.dirname(path),
          );
        }
        final note = Note(
          id: newId(),
          title: title,
          body: body,
          kind: markdown || table ? NoteKind.markdown : NoteKind.code,
          language: language?.id,
          status: status,
          createdAt: created,
          updatedAt: updated,
        );
        final folders = root == null
            ? <String>[]
            : p
                  .split(p.relative(p.dirname(path), from: root))
                  .where((s) => s != '.')
                  .toList();
        files.add(
          ImportCandidate(
            path: path,
            note: note,
            tags: tags,
            folders: folders,
            duplicate: !seen.add(fingerprint(note)),
            warnings: warnings,
          ),
        );
      } catch (_) {
        skipped.add(path);
        unreadable.add(path);
      }
    }
    return ImportPlan(files, skipped, unreadable: unreadable);
  }

  /// Files and folders together; the notes of a folder go to a notebook with
  /// its name.
  static Future<ImportPlan> mixed(List<String> paths, Library library) async {
    final loose = <String>[];
    final plans = <ImportPlan>[];
    for (final path in paths) {
      if (!await FileSystemEntity.isDirectory(path)) {
        loose.add(path);
        continue;
      }
      final plan = await folder(path, library);
      plans.add(
        ImportPlan([
          for (final file in plan.files)
            file.copyWith(folders: [p.basename(path), ...file.folders]),
        ], plan.skipped),
      );
    }
    if (loose.isNotEmpty) plans.insert(0, await prepare(loose, library));
    final seen = <String>{};
    return ImportPlan(
      [
        for (final plan in plans)
          for (final file in plan.files)
            file.copyWith(
              duplicate: !seen.add(fingerprint(file.note)) || file.duplicate,
            ),
      ],
      [for (final plan in plans) ...plan.skipped],
    );
  }

  static Future<ImportPlan> folder(
    String path,
    Library library, {
    ImportTransform? transform,
    String Function(String name)? cleanName,
    bool markdownOnly = false,
    bool csv = false,
  }) async {
    final paths = <String>[];
    await for (final entity in Directory(
      path,
    ).list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      // Skip app folders such as .obsidian, .trash and .git.
      final parts = p.split(p.relative(entity.path, from: path));
      if (parts.any((s) => s.startsWith('.'))) continue;
      if (markdownOnly &&
          ![
            '.md',
            '.markdown',
            if (csv) '.csv',
          ].contains(p.extension(entity.path).toLowerCase())) {
        continue;
      }
      paths.add(entity.path);
    }
    paths.sort();
    final plan = await prepare(
      paths,
      library,
      root: path,
      transform: transform,
      cleanName: cleanName,
      csv: csv,
    );
    if (cleanName == null) return plan;
    return ImportPlan([
      for (final f in plan.files)
        f.copyWith(
          folders: [for (final folder in f.folders) cleanName(folder)],
        ),
    ], plan.skipped);
  }

  static int apply(
    LibraryNotifier notifier,
    Library library,
    Iterable<ImportCandidate> files, {
    String? notebookId,
  }) {
    final notebooks = {
      for (final n in library.notebooks)
        library.notebookPath(n.id).toLowerCase(): n.id,
    };
    final tags = {for (final t in library.tags) t.name.toLowerCase(): t.id};
    final notes = <Note>[];
    for (final file in files) {
      var target = notebookId ?? library.inbox.id;
      if (notebookId == null && file.folders.isNotEmpty) {
        String? parent;
        final names = <String>[];
        for (final name in file.folders) {
          names.add(name);
          final key = names.join(' / ').toLowerCase();
          parent =
              names.length == 1 &&
                  ['general', 'genel', 'inbox', 'gelen kutusu'].contains(key)
              ? library.inbox.id
              : (notebooks[key] ??= notifier
                    .createNotebook(name, parentId: parent)
                    .id);
        }
        target = parent!;
      }
      notes.add(
        file.note.copyWith(
          notebookId: target,
          tagIds: [
            for (final tag in file.tags)
              tags[tag.toLowerCase()] ??= notifier.createTag(tag).id,
          ],
        ),
      );
    }
    notifier.importNotes(notes);
    return notes.length;
  }

  static Future<String> embedImages(
    String body,
    String directory,
    List<String> warnings, {
    String? root,
  }) async {
    final cache = <String, String>{};
    var total = 0;
    // A folder, vault or archive import only embeds images from inside the
    // imported folder, so a crafted note can not pull in other local files.
    final boundary = root == null
        ? null
        : await Directory(root).resolveSymbolicLinks();
    Future<String> resolve(String source) async {
      if (source.startsWith('data:') ||
          source.startsWith('http:') ||
          source.startsWith('https:')) {
        return source;
      }
      if (cache.containsKey(source)) return cache[source]!;
      try {
        final uri = Uri.tryParse(source);
        final path = uri?.scheme == 'file'
            ? File.fromUri(uri!).path
            : p.normalize(p.join(directory, Uri.decodeComponent(source)));
        final mime = switch (p.extension(path).toLowerCase()) {
          '.png' => 'image/png',
          '.jpg' || '.jpeg' => 'image/jpeg',
          '.gif' => 'image/gif',
          '.webp' => 'image/webp',
          _ => throw const FormatException('Unsupported image'),
        };
        // Network paths are refused before the disk is touched: opening one
        // would make Windows contact that server with the user's sign-in.
        if (path.startsWith(r'\\') || path.startsWith('//')) {
          throw const FormatException('Network path');
        }
        final image = File(path);
        if (boundary != null &&
            !p.isWithin(boundary, await image.resolveSymbolicLinks())) {
          throw const FormatException('Image outside the imported folder');
        }
        final length = await image.length();
        if (length > 20 * 1024 * 1024 || total + length > 40 * 1024 * 1024) {
          throw const FormatException('Image size limit');
        }
        final bytes = await image.readAsBytes();
        total += length;
        return cache[source] = 'data:$mime;base64,${base64Encode(bytes)}';
      } catch (_) {
        warnings.add(source);
        return source;
      }
    }

    // Inline links, including balanced parentheses in local file names.
    final inline = RegExp(
      r'!\[([^\]]*)\]\(\s*(?:<([^>]+)>|((?:[^\s()]|\([^()]*\))+))(?:\s+"[^"]*")?\s*\)',
    );
    var result = '';
    var end = 0;
    for (final match in inline.allMatches(body)) {
      result += body.substring(end, match.start);
      result += '![${match[1]}](${await resolve(match[2] ?? match[3]!)})';
      end = match.end;
    }
    result += body.substring(end);
    // Reference-style images resolve through their definition, not file links.
    final references = RegExp(r'!\[([^\]]*)\](?:\[([^\]]*)\])?')
        .allMatches(result)
        .map((m) => (m[2]?.isNotEmpty == true ? m[2]! : m[1]!).toLowerCase())
        .toSet();
    final definitions = RegExp(
      r'^([ \t]*\[([^\]]+)\]:[ \t]*)(?:<([^>]+)>|(\S+))(.*)$',
      multiLine: true,
    );
    body = result;
    result = '';
    end = 0;
    for (final match in definitions.allMatches(body)) {
      result += body.substring(end, match.start);
      result += references.contains(match[2]!.toLowerCase())
          ? '${match[1]}${await resolve(match[3] ?? match[4]!)}${match[5]}'
          : match[0]!;
      end = match.end;
    }
    return result + body.substring(end);
  }

  static String _unquote(String value) {
    final t = value.trim();
    try {
      if (t.startsWith('"')) return jsonDecode(t) as String;
    } catch (_) {}
    return t.length >= 2 && t.startsWith("'") && t.endsWith("'")
        ? t.substring(1, t.length - 1)
        : t;
  }
}
