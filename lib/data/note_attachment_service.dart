import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'export_service.dart' show ExportService;
import 'models/note.dart';

abstract final class NoteAttachmentService {
  static const maxSize = 20 * 1024 * 1024;
  static Future<NoteAttachment> read(String path) async {
    final file = File(path);
    final size = await file.length();
    if (size > maxSize) {
      throw const FormatException('Choose a file smaller than 20 MB.');
    }
    final bytes = await file.readAsBytes();
    return NoteAttachment(
      name: p.basename(path),
      data: base64Encode(bytes),
      size: bytes.length,
    );
  }

  /// Types the Windows shell runs, installs, mounts or hands to a script
  /// host when opened. Such attachments are only ever exported.
  static const _blocked = {
    '.ade', '.adp', '.app', '.application', '.appref-ms', '.appx', //
    '.appxbundle', '.bas', '.bat', '.bgi', '.chm', '.cmd', '.cnt', '.com',
    '.cpl', '.csh', '.diagcab', '.diagcfg', '.diagpkg', '.dll', '.exe',
    '.fxp', '.gadget', '.grp', '.hlp', '.hpj', '.hta', '.htc', '.img',
    '.inf', '.ins', '.iso', '.isp', '.its', '.jar', '.jnlp', '.js', '.jse',
    '.ksh', '.library-ms', '.lnk', '.mad', '.maf', '.mag', '.mam', '.maq',
    '.mar', '.mas', '.mat', '.mau', '.mav', '.maw', '.mcf', '.mda', '.mdb',
    '.mde', '.mdt', '.mdw', '.mdz', '.msc', '.msh', '.msh1', '.msh2',
    '.mshxml', '.msh1xml', '.msh2xml', '.msi', '.msix', '.msixbundle',
    '.msp', '.mst', '.msu', '.ocx', '.ops', '.osd', '.pcd', '.pif', '.pl',
    '.plg', '.prf', '.prg', '.printerexport', '.ps1', '.ps1xml', '.ps2',
    '.ps2xml', '.psc1', '.psc2', '.psd1', '.psdm1', '.psm1', '.pssc', '.py',
    '.pyc', '.pyo', '.pyw', '.pyz', '.pyzw', '.reg', '.scf', '.scr', '.sct',
    '.searchconnector-ms', '.settingcontent-ms', '.shb', '.shs', '.sys',
    '.theme', '.themepack', '.url', '.vb', '.vbe', '.vbp', '.vbs', '.vhd',
    '.vhdx', '.vsmacros', '.vsw', '.webpnp', '.website', '.ws', '.wsb',
    '.wsc', '.wsf', '.wsh', '.xbap', '.xll', '.xnk',
    // Saved searches and remote desktop files reach out to other machines;
    // the rest run as programs on macOS and Linux.
    '.appimage', '.command', '.desktop', '.dmg', '.pkg', '.rdp',
    '.search-ms', '.sh', '.tool',
    // Active documents the browser would run scripts in.
    '.htm', '.html', '.mht', '.mhtml', '.shtml', '.svg', '.svgz', '.xht',
    '.xhtml', '.xml', '.xsl', '.xslt',
  };

  /// A file name that is safe to write on every platform, keeping its
  /// extension even when the name itself is shortened.
  static String safeFileName(String name) {
    final base = p.basename(name.replaceAll('\\', '/'));
    final ext = p
        .extension(base.replaceAll(RegExp(r'[. ]+$'), ''))
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F ]'), '');
    final stem = ExportService.safeName(
      base.substring(0, base.length - ext.length),
    );
    return ext.length > 1 && ext.length <= 24 ? '$stem$ext' : stem;
  }

  /// Whether [name] would be run rather than viewed by the shell.
  static bool isBlocked(String name) =>
      _blocked.contains(p.extension(safeFileName(name)).toLowerCase());

  static Future<void> open(NoteAttachment attachment) async {
    // Private per-attachment directory prevents collisions. Never execute an embedded file.
    final safe = safeFileName(attachment.name);
    if (isBlocked(safe)) {
      throw const FormatException(
        'Executable attachments cannot be opened. Export the file to inspect it.',
      );
    }
    final root = await getTemporaryDirectory();
    final dir = await Directory(
      p.join(root.path, 'markbit-attachment'),
    ).create(recursive: true);
    final file = File(
      p.join(dir.path, '${DateTime.now().microsecondsSinceEpoch}-$safe'),
    );
    await file.writeAsBytes(base64Decode(attachment.data), flush: true);
    if (Platform.isWindows) {
      // Mark the copy as coming from elsewhere so Office, SmartScreen and
      // other viewers open it in their protected mode.
      try {
        await File(
          '${file.path}:Zone.Identifier',
        ).writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n', flush: true);
      } on FileSystemException {
        // Not NTFS; the type check above still applies.
      }
    }
    if (!await launchUrl(file.uri)) {
      throw const FormatException('Could not open this attachment.');
    }
  }

  static Future<String> exportBody(Note note, File target) async {
    var body = note.body;
    if (note.attachments.isEmpty) return body;
    final dir = Directory(
      p.join(
        target.parent.path,
        '${p.basenameWithoutExtension(target.path)}-files',
      ),
    );
    await dir.create(recursive: true);
    final resolvedParent = await target.parent.resolveSymbolicLinks(),
        resolvedDir = await dir.resolveSymbolicLinks();
    if (!p.isWithin(resolvedParent, resolvedDir)) {
      throw const FormatException(
        'Attachment folder points outside the export directory.',
      );
    }
    for (final entry in note.attachments.entries) {
      final safe = safeFileName(entry.value.name);
      if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(entry.key)) {
        throw const FormatException('Invalid attachment identifier.');
      }
      final file = File(p.join(dir.path, '${entry.key}-$safe'));
      // Never write through a link left at the destination.
      if (await FileSystemEntity.isLink(file.path)) {
        await Link(file.path).delete();
      }
      await file.writeAsBytes(base64Decode(entry.value.data));
      body = body.replaceAll(
        'markbit://attachment/${entry.key}',
        Uri(
          path: p.posix.join(p.basename(dir.path), p.basename(file.path)),
        ).toString(),
      );
    }
    return body;
  }
}
