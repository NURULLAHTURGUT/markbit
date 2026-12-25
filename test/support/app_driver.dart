import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';
import 'package:markbit/application/providers.dart';
import 'package:markbit/application/ui_providers.dart';
import 'package:markbit/data/models/library_models.dart';
import 'package:markbit/data/models/note.dart';
import 'package:markbit/features/editor/note_editor.dart';

import 'feature_library.dart';

const _templates = [
  NoteTemplate(id: 'x', name: 'Meeting', title: 'M', body: '# Agenda\n\ntext'),
];

Note textNote(String id, String title, {String body = 'Some text'}) => Note(
  id: id,
  title: title,
  body: body,
  notebookId: 'inbox',
  createdAt: DateTime(2026, 9),
  updatedAt: DateTime(2026, 9),
);

/// The whole app, driven with a mouse: hover feedback is off in tests
/// otherwise, and with it every bug that hovering causes.
Future<ProviderContainer> pumpApp(
  WidgetTester t, {
  List<Note> notes = const [],
  Size size = const Size(1280, 800),
  double pixelRatio = 1,
  double zoom = 1,
  String? noteWindow,
  AppPage? page,
}) async {
  t.view.physicalSize = size * pixelRatio;
  t.view.devicePixelRatio = pixelRatio;
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(() {
    t.view.reset();
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });
  final c = await featureLibrary(
    notes,
    templates: _templates,
    noteWindow: noteWindow,
  );
  addTearDown(c.dispose);
  if (zoom != 1) {
    c.read(settingsProvider.notifier).update((s) => s.copyWith(uiScale: zoom));
  }
  if (page != null) c.read(appPageProvider.notifier).show(page);
  await t.pumpWidget(
    UncontrolledProviderScope(container: c, child: const MarkbitApp()),
  );
  await t.pumpAndSettle();
  return c;
}

/// Lets the timers of toasts and reminders run out.
Future<void> closeApp(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 40));
}

Future<TestGesture> addMouse(WidgetTester t) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(640, 799));
  addTearDown(mouse.removePointer);
  return mouse;
}

Future<void> hover(WidgetTester t, TestGesture mouse, Finder target) async {
  await mouse.moveTo(t.getCenter(target));
  await t.pumpAndSettle();
}

Future<void> click(WidgetTester t, TestGesture mouse, Finder target) async {
  await hover(t, mouse, target);
  await mouse.down(t.getCenter(target));
  await t.pump(const Duration(milliseconds: 60));
  await mouse.up();
  await t.pumpAndSettle();
}

/// The field of the open note that holds [text].
Finder editorField(String text) => find.descendant(
  of: find.byType(NoteEditor),
  matching: find.byWidgetPredicate(
    (w) => w is EditableText && w.controller.text == text,
  ),
);
