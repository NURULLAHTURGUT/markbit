import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/domain/visual_block.dart';
import 'package:markbit/features/editor/blocks/block_editor.dart';
import 'package:markbit/features/editor/preview/markdown_render.dart';
import 'package:markbit/features/editor/syntax_controller.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _menuKey = ValueKey('block-context-menu');
const _submenuKey = ValueKey('block-context-submenu');

Future<void> _openMenu(WidgetTester tester, Finder field) async {
  await tester.tapAt(
    tester.getTopLeft(field) + const Offset(20, 10),
    buttons: kSecondaryMouseButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpEditor(
  WidgetTester tester,
  SyntaxController controller, {
  GlobalKey? repaintKey,
  BlockMenuActions? menuActions,
  Size? bottomRightEditorSize,
}) async {
  tester.view.physicalSize = const Size(900, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final editor = BlockEditor(
    controller: controller,
    handle: BlockEditorHandle(),
    scrollController: AutoScrollController(),
    renderer: MarkdownRenderer(
      resolveNoteId: (_) => null,
      onOpenNote: (_) {},
      onCreateNote: (_) {},
      onRun: (_, _) {},
    ),
    readOnly: false,
    fontSize: 15,
    onChanged: () {},
    menuActions: menuActions,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.build(
          Palettes.dark,
        ).copyWith(platform: TargetPlatform.windows),
        builder: (context, child) =>
            RepaintBoundary(key: repaintKey, child: child),
        home: Scaffold(
          body: bottomRightEditorSize == null
              ? editor
              : Align(
                  alignment: Alignment.bottomRight,
                  child: SizedBox.fromSize(
                    size: bottomRightEditorSize,
                    child: editor,
                  ),
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('right-click opens the block menu with cascading submenus', (
    tester,
  ) async {
    final shots = Platform.environment['SHOTS_DIR'];
    if (shots != null) {
      final manifest =
          jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
      for (final f in manifest) {
        final loader = FontLoader(f['family'] as String);
        for (final a in f['fonts'] as List) {
          loader.addFont(rootBundle.load(a['asset'] as String));
        }
        await loader.load();
      }
    }
    final body = SyntaxController(
      text: 'merhaba dünya',
      palette: Palettes.dark,
    );
    final key = GlobalKey();
    await _pumpEditor(tester, body, repaintKey: key);
    final text = find.byType(TextField).first;
    await tester.tap(text);
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(text).controller!;
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
    await tester.pump();

    await _openMenu(tester, text);
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Table'), findsNothing);
    expect(find.text('Formatting'), findsOneWidget);

    await tester.tap(find.text('Formatting'));
    await tester.pumpAndSettle();
    expect(find.byKey(_submenuKey), findsOneWidget);

    if (shots != null) {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      });
      File('$shots/context_menu.png').writeAsBytesSync(bytes!);
    }

    await tester.tap(find.text('Bold'));
    await tester.pumpAndSettle();
    expect(find.byKey(_menuKey), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, startsWith('**merhaba**'));

    await _openMenu(tester, text);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, startsWith('merhaba'));
  });

  testWidgets('Insert opens Chart through the note callback', (tester) async {
    final body = SyntaxController(text: 'Paragraph', palette: Palettes.dark);
    final inserted = <VisualKind>[];
    await _pumpEditor(
      tester,
      body,
      menuActions: BlockMenuActions(onInsertVisual: inserted.add),
    );
    await _openMenu(tester, find.byType(TextField).first);
    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    expect(find.text('Attach file'), findsNothing);
    await tester.tap(find.text('Diagram'));
    await tester.pumpAndSettle();
    expect(find.text('Chart'), findsOneWidget);
    expect(find.text('Flowchart'), findsOneWidget);

    await tester.tap(find.text('Chart'));
    await tester.pumpAndSettle();
    expect(find.byKey(_menuKey), findsNothing);
    expect(inserted, [VisualKind.chart]);
  });

  testWidgets('Paragraph groups block types into nested submenus', (
    tester,
  ) async {
    final body = SyntaxController(text: 'Paragraph', palette: Palettes.dark);
    await _pumpEditor(tester, body);
    await _openMenu(tester, find.byType(TextField).first);
    await tester.tap(
      find.descendant(
        of: find.byKey(_menuKey),
        matching: find.text('Paragraph'),
      ),
    );
    await tester.pumpAndSettle();
    final submenu = find.byKey(_submenuKey);
    for (final label in ['Text', 'Heading', 'List', 'Quote', 'Code']) {
      expect(
        find.descendant(of: submenu, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(find.text('Heading 1'), findsNothing);
    expect(find.text('Image'), findsNothing);

    await tester.tap(find.descendant(of: submenu, matching: find.text('List')));
    await tester.pumpAndSettle();
    expect(find.text('Numbered list'), findsOneWidget);
    await tester.tap(
      find.descendant(of: submenu, matching: find.text('Heading')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Numbered list'), findsNothing);
    final third = find.byKey(const ValueKey('block-context-submenu-2'));
    expect(third, findsOneWidget);
    // The third level sits beside the second one, never on top of it.
    final second = tester.getRect(submenu);
    final nested = tester.getRect(third);
    expect(
      nested.left >= second.right - 8 || nested.right <= second.left + 8,
      isTrue,
    );

    await tester.tap(find.text('Heading 2'));
    await tester.pumpAndSettle();
    expect(find.byKey(_menuKey), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, '## Paragraph');
  });

  testWidgets('Table commands apply only from a table cell', (tester) async {
    final body = SyntaxController(
      text: 'Paragraph\n\n| A | B |\n| --- | --- |\n| C | D |',
      palette: Palettes.dark,
    );
    await _pumpEditor(tester, body);

    await _openMenu(tester, find.byType(TextField).first);
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.text('Table'), findsNothing);
    await tester.tapAt(const Offset(880, 680));
    await tester.pumpAndSettle();

    final cell = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.controller?.text == 'C',
    );
    await _openMenu(tester, cell);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(find.text('Align column left'), findsOneWidget);

    await tester.tap(find.text('Add row below'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(body.text, endsWith('| C   | D   |\n|     |     |'));
  });

  testWidgets('submenu flips left and shifts up near the window edge', (
    tester,
  ) async {
    final body = SyntaxController(text: 'Paragraph', palette: Palettes.dark);
    await _pumpEditor(
      tester,
      body,
      bottomRightEditorSize: const Size(340, 120),
    );
    await _openMenu(tester, find.byType(TextField).first);
    final insert = find.descendant(
      of: find.byKey(_menuKey),
      matching: find.text('Insert'),
    );
    final row = tester.getRect(insert);
    await tester.tap(insert);
    await tester.pumpAndSettle();

    final main = tester.getRect(find.byKey(_menuKey));
    final submenu = tester.getRect(find.byKey(_submenuKey));
    expect(submenu.left, lessThan(main.left));
    expect(submenu.top, lessThan(row.top - 8));
    expect(
      (Offset.zero & const Size(900, 700)).contains(submenu.topLeft),
      isTrue,
    );
    expect(
      (Offset.zero & const Size(900, 700)).contains(submenu.bottomRight),
      isTrue,
    );
  });
}
