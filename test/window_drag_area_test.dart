// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/core/widgets/window_frame.dart';

void main() {
  const channel = MethodChannel('markbit/window_frame');
  late List<String> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
    WindowFrame.custom.value = true;
  });

  tearDown(() {
    WindowFrame.custom.value = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> pumpHeader(WidgetTester tester, {required bool border}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: WindowDragArea(
                // A header like the notes overview's: its own background
                // and divider line, a title and a button.
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: border ? null : Colors.black12,
                    border: border
                        ? const Border(bottom: BorderSide(color: Colors.grey))
                        : null,
                  ),
                  child: Row(
                    children: [
                      const Text('All notes'),
                      const Spacer(),
                      IconButton(
                        key: const ValueKey('button'),
                        onPressed: () {},
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  for (final border in [true, false]) {
    testWidgets(
      'a ${border ? 'bordered' : 'coloured'} header moves the window',
      (tester) async {
        await pumpHeader(tester, border: border);
        // Empty space and the title both move the window.
        final header = tester.getRect(find.byType(WindowDragArea));
        await tester.dragFrom(header.center, const Offset(60, 20));
        await tester.dragFrom(
          tester.getCenter(find.text('All notes')),
          const Offset(60, 20),
        );
        await tester.pumpAndSettle();
        expect(calls.where((c) => c == 'startDrag'), hasLength(2));

        // A button keeps its press.
        calls.clear();
        await tester.dragFrom(
          tester.getCenter(find.byKey(const ValueKey('button'))),
          const Offset(60, 20),
        );
        await tester.pumpAndSettle();
        expect(calls, isNot(contains('startDrag')));
      },
    );
  }
}
