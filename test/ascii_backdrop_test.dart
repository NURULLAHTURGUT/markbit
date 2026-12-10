import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';
import 'package:markbit/application/ai_notifier.dart';
import 'package:markbit/application/persistence_coordinator.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/core/l10n/app_strings.dart';
import 'package:markbit/data/models/app_settings.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/data/repository/chat_store.dart';
import 'package:markbit/data/repository/library_repository.dart';
import 'package:markbit/features/backdrop/ascii_backdrop.dart';
import 'package:markbit/features/backdrop/ascii_scenes.dart';
import 'package:markbit/features/backdrop/dot_scenes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('scenes', () {
    for (final kind in AsciiSceneKind.values.where((k) => !k.dots)) {
      test('${kind.name} stays inside its grid and draws something', () {
        for (final (cols, rows) in const [(1, 1), (3, 2), (96, 40)]) {
          final scene = (kind.create() as AsciiScene)..resize(cols, rows, 2);
          var t = 0.0;
          var visible = 0;
          for (var i = 0; i < 90; i++) {
            t += 1 / 24;
            scene.step(t, 1 / 24);
            for (var c = 0; c < cols * rows; c++) {
              expect(scene.glyph[c], lessThan(kAsciiGlyphs.length));
              expect(scene.alpha[c], inInclusiveRange(0, 1));
              if (scene.glyph[c] != 0 && scene.alpha[c] > .01) visible++;
            }
          }
          if (cols > 10) expect(visible, greaterThan(0), reason: kind.name);
        }
        // A resize mid-animation rebuilds the state for the new grid.
        final scene = (kind.create() as AsciiScene)..resize(20, 10, 2);
        scene.step(1, .1);
        scene.resize(50, 25, 1.8);
        scene.step(1.1, .1);
        expect(scene.glyph.length, 50 * 25);
      });
    }

    // A soft blob stands in for the bundled pictures.
    final picture = Luma(
      64,
      36,
      Uint8List.fromList([
        for (var y = 0; y < 36; y++)
          for (var x = 0; x < 64; x++)
            (255 * math.exp(-((x - 30) * (x - 30) + (y - 18) * (y - 18)) / 200))
                .round(),
      ]),
    );
    for (final kind in AsciiSceneKind.values.where((k) => k.dots)) {
      test('${kind.name} dots stay in range and light up', () {
        for (final (cols, rows) in const [(1, 1), (3, 2), (160, 90)]) {
          final scene = kind.create() as DotScene;
          if (scene.asset != null) scene.source = picture;
          scene.resize(cols, rows);
          var t = 0.0, lit = 0;
          for (var i = 0; i < 60; i++) {
            t += 1 / 24;
            scene.step(t, 1 / 24);
            for (final v in scene.value) {
              expect(v, inInclusiveRange(0, 1), reason: kind.name);
              if (v > .1) lit++;
            }
          }
          if (cols > 10) expect(lit, greaterThan(0), reason: kind.name);
        }
        final scene = kind.create() as DotScene;
        if (scene.asset != null) scene.source = picture;
        scene
          ..resize(40, 20)
          ..step(1, .1)
          ..resize(80, 30)
          ..step(1.1, .1);
        expect(scene.value.length, 80 * 30);
      });
    }

    test('bundled backdrop pictures decode', () async {
      for (final kind in AsciiSceneKind.values.where((k) => k.dots)) {
        final asset = (kind.create() as DotScene).asset;
        if (asset == null) continue;
        final luma = await Luma.load(asset);
        expect(luma, isNotNull, reason: asset);
        expect(luma!.data, hasLength(luma.width * luma.height));
      }
    });
  });

  test('backdrop settings survive a JSON round trip and are clamped', () {
    const s = AppSettings(
      backdrop: 'torus',
      backdropBehindNotes: true,
      backdropIntensity: .6,
      backdropSpeed: 1.5,
      backdropAccent: true,
    );
    final back = AppSettings.fromJson(s.toJson());
    expect(back.backdrop, 'torus');
    expect(back.backdropBehindNotes, isTrue);
    expect(back.backdropIntensity, .6);
    expect(back.backdropSpeed, 1.5);
    expect(back.backdropAccent, isTrue);
    final wild = AppSettings.fromJson({
      'backdropIntensity': 9,
      'backdropSpeed': 0,
    });
    expect(wild.backdropIntensity, 1);
    expect(wild.backdropSpeed, .25);
    expect(const AppSettings().backdrop, 'none');
  });

  group('workspace', () {
    late Directory root;
    late ProviderContainer c;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('markbit_backdrop_');
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = await FileLibraryRepository.open(root: root);
      c = ProviderContainer(
        overrides: [
          aiModelsProvider.overrideWith((ref) async => []),
          sharedPrefsProvider.overrideWithValue(prefs),
          libraryRepositoryProvider.overrideWithValue(repo),
          initialLibraryProvider.overrideWithValue(
            LibrarySnapshot(
              notes: [
                Note(
                  id: 'one',
                  title: 'One',
                  body: 'Text',
                  notebookId: 'general',
                  createdAt: DateTime(2026),
                  updatedAt: DateTime(2026),
                ),
              ],
              notebooks: [
                const Notebook(id: 'general', name: 'General', isInbox: true),
              ],
              tags: [],
              templates: [],
              isFresh: false,
            ),
          ),
          chatStoreProvider.overrideWithValue(PreferenceChatStore(prefs)),
        ],
      );
      AppStrings.current = AppStrings(const Locale('en'));
    });

    tearDown(() async {
      await c.read(persistenceProvider).flush();
      c.dispose();
      await root.delete(recursive: true);
    });

    testWidgets('plays on the empty screen, behind notes only when asked', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1300, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      c.read(notesOverviewProvider.notifier).set(false);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const MarkbitApp()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AsciiBackdrop), findsNothing);

      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(backdrop: 'waves'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AsciiBackdrop), findsOneWidget);
      expect(tester.takeException(), isNull);

      c.read(openNoteProvider.notifier).open('one');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AsciiBackdrop), findsNothing);

      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(backdropBehindNotes: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AsciiBackdrop), findsOneWidget);

      // Card views (All notes, Starred, …) show it too.
      c.read(notesOverviewProvider.notifier).set(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AsciiBackdrop), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
