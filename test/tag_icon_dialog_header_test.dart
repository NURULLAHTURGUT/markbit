// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markbit/core/theme/app_palette.dart';
import 'package:markbit/core/theme/app_theme.dart';
import 'package:markbit/core/theme/tokens.dart';
import 'package:markbit/core/widgets/app_dialog.dart';
import 'package:markbit/core/widgets/kit/modal.dart';
import 'package:markbit/core/widgets/color_picker_panel.dart';
import 'package:markbit/core/widgets/tag_chip.dart';
import 'package:markbit/core/widgets/tag_glyph.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/features/sidebar/tag_edit_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.build(
    Palettes.dark,
  ).copyWith(platform: TargetPlatform.windows),
  home: Scaffold(body: Center(child: child)),
);

const _long =
    '"research/why" tagged notes will be moved to "research/how" and the '
    'old tag will be deleted. This cannot be undone.';

void main() {
  group('dialog header', () {
    testWidgets('a long description moves behind an info button', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const AppDialog(
            width: 400,
            title: 'Merge tags?',
            subtitle: _long,
            icon: LucideIcons.info,
            showClose: false,
          ),
        ),
      );
      final title = tester.renderObject<RenderParagraph>(
        find.text('Merge tags?'),
      );
      expect(title.didExceedMaxLines, isFalse);
      expect(find.text(_long), findsNothing);
      // The left info glyph gives way to the button on the right.
      expect(find.byIcon(LucideIcons.info), findsOneWidget);
      expect(
        tester.getCenter(find.byIcon(LucideIcons.info)).dx,
        greaterThan(tester.getCenter(find.text('Merge tags?')).dx),
      );

      await tester.tap(find.byTooltip('Details'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dialog-info-card')), findsOneWidget);
      expect(find.text(_long), findsOneWidget);

      await tester.tap(find.byTooltip('Details'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dialog-info-card')), findsNothing);
    });

    testWidgets('footer actions sit at the right edge beside a leading item', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          AppDialog(
            width: 1120,
            title: 'Version history',
            content: const SizedBox(height: 50),
            footerLeading: TextButton(
              onPressed: () {},
              child: const Text('Save current version'),
            ),
            actions: [
              TextButton(onPressed: () {}, child: const Text('Close')),
              FilledButton(onPressed: () {}, child: const Text('Restore')),
            ],
          ),
        ),
      );
      final surface = tester.getRect(
        find
            .descendant(
              of: find.byType(AppDialogSurface),
              matching: find.byType(Material),
            )
            .first,
      );
      final restore = tester.getRect(
        find.ancestor(
          of: find.text('Restore'),
          matching: find.byType(FilledButton),
        ),
      );
      // Only the footer padding separates the last action from the edge.
      expect(surface.right - restore.right, lessThanOrEqualTo(Sp.lg + 1));
      expect(
        tester.getRect(find.text('Save current version')).left - surface.left,
        lessThan(60),
      );
    });

    testWidgets('a short description stays beside the title', (tester) async {
      await tester.pumpWidget(
        _app(
          const AppDialog(
            width: 400,
            title: 'Rename',
            subtitle: 'Pick a new name',
          ),
        ),
      );
      expect(find.text('Pick a new name'), findsOneWidget);
      expect(find.byTooltip('Details'), findsNothing);
    });
  });

  group('tag marks', () {
    test('a tag keeps its mark through JSON and can drop it', () {
      final tag = Tag(
        id: 't',
        name: 'work',
        colorValue: 0xFF4C8DF6,
        icon: TagIconSpec.icon('rocket'),
      );
      final back = Tag.fromJson(tag.toJson());
      expect(back.icon, 'icon:rocket');
      expect(back.copyWith(name: 'x').icon, 'icon:rocket');
      expect(back.copyWith(clearIcon: true).icon, isNull);
      expect(
        Tag.fromJson(const {'id': 'a', 'name': 'b', 'color': 1}).icon,
        isNull,
      );
    });

    testWidgets('glyphs draw icons, emoji, monograms and the dot', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TagGlyph(spec: TagIconSpec.icon('rocket'), color: Colors.red),
              TagGlyph(spec: TagIconSpec.emoji('🔥'), color: Colors.red),
              TagGlyph(spec: TagIconSpec.monogram('AB'), color: Colors.red),
              const TagGlyph(spec: null, color: Colors.red),
              TagChip(
                label: 'chip',
                color: Colors.blue,
                icon: TagIconSpec.icon('star'),
              ),
            ],
          ),
        ),
      );
      expect(find.byIcon(LucideIcons.rocket), findsOneWidget);
      expect(find.text('🔥'), findsOneWidget);
      expect(find.text('AB'), findsOneWidget);
      expect(find.byIcon(LucideIcons.star), findsOneWidget);
    });
  });

  group('tag dialog', () {
    Future<TagDraft? Function()> open(WidgetTester tester, {Tag? tag}) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TagDraft? result;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showAppDialog<TagDraft>(
                context: context,
                builder: (_) => TagEditDialog(tag: tag),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('picks an icon and a colour', (tester) async {
      final result = await open(tester);
      await tester.enterText(find.byType(TextField).first, 'launch');
      await tester.tap(find.text('Icon'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'rock');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tag-icon-star')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('tag-icon-rocket')));
      await tester.pump();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(result()?.name, 'launch');
      expect(result()?.icon, 'icon:rocket');
    });

    testWidgets('an emoji or a monogram replaces the dot', (tester) async {
      var result = await open(tester);
      await tester.enterText(find.byType(TextField).first, 'ideas');
      await tester.tap(find.text('Emoji'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tag-emoji-💡')));
      await tester.pump();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(result()?.icon, 'emoji:💡');

      result = await open(tester);
      await tester.enterText(find.byType(TextField).first, 'work/client');
      await tester.tap(find.text('Monogram'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(result()?.icon, 'text:C');
    });

    testWidgets('switching tabs closes the open spectrum', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('tag-custom-colour')));
      await tester.pumpAndSettle();
      expect(find.byType(ColorPickerPanel), findsOneWidget);
      await tester.tap(find.text('Icon'));
      await tester.pumpAndSettle();
      expect(find.byType(ColorPickerPanel), findsNothing);
      expect(find.byKey(const ValueKey('tag-icon-tag')), findsOneWidget);
    });

    testWidgets('recent custom colours show their colour', (tester) async {
      SharedPreferences.setMockInitialValues({
        RecentColors.key: ['ff9333ea', 'ff16a34a'],
      });
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 360,
            child: ColorPickerPanel(
              color: const Color(0xFF4C8DF6),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Color? fill(int i) =>
          (tester
                      .widget<DecoratedBox>(
                        find
                            .descendant(
                              of: find.byKey(ValueKey('recent-color-$i')),
                              matching: find.byType(DecoratedBox),
                            )
                            .first,
                      )
                      .decoration
                  as BoxDecoration)
              .color;
      expect(fill(0), const Color(0xFF9333EA));
      expect(fill(1), const Color(0xFF16A34A));
      expect(find.byKey(const ValueKey('recent-color-2')), findsNothing);
    });

    testWidgets('editing keeps the current mark; Dot clears it', (
      tester,
    ) async {
      final tag = Tag(
        id: 't',
        name: 'travel',
        colorValue: 0xFF4CAF7A,
        icon: TagIconSpec.icon('plane'),
      );
      var result = await open(tester, tag: tag);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tag-preview')),
          matching: find.byIcon(LucideIcons.plane),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result()?.icon, 'icon:plane');
      expect(result()?.color, 0xFF4CAF7A);

      result = await open(tester, tag: tag);
      await tester.tap(find.text('Dot'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result()?.icon, isNull);
    });
  });
}
