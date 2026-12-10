// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markbit/app/app.dart';

void main() {
  for (final scale in [.9, 1.15, 1.5]) {
    testWidgets('UiScale $scale fills the window under loose constraints', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      late Size logical;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          // A Stack gives its plain children loose constraints, like the
          // window caption overlay around the app.
          child: Stack(
            children: [
              UiScale(
                scale: scale,
                child: Builder(
                  builder: (context) {
                    logical = MediaQuery.sizeOf(context);
                    return SizedBox.expand(key: key);
                  },
                ),
              ),
            ],
          ),
        ),
      );
      final box = tester.renderObject<RenderBox>(find.byKey(key));
      final bottomRight = box.localToGlobal(box.size.bottomRight(Offset.zero));
      expect(bottomRight.dx, moreOrLessEquals(1200, epsilon: .5));
      expect(bottomRight.dy, moreOrLessEquals(800, epsilon: .5));
      expect(logical.width, moreOrLessEquals(1200 / scale, epsilon: .5));
    });
  }
}
