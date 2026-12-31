import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const shape = ValueKey("shape");
  const markInk = Color(0xffff00ff);

  /// Where the shape is now, as it is laid out and turned.
  Rect shapeNow(WidgetTester tester) {
    final box = tester.renderObject<RenderBox>(find.byKey(shape));
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      paintedShapeOf(box).getBounds(),
    );
  }

  Matcher near(double place) => moreOrLessEquals(place, epsilon: 2);

  final follows =
      <
        String,
        (
          Widget Function(Widget child),
          Future<void> Function(WidgetTester tester, String when),
        )
      >{
        "the ring": (
          (child) => ShapeRing(shown: true, child: child),
          (tester, when) async {
            final color = tester.element(find.byKey(shape)).colors.focusRing;
            final ring = await tester.inkOf(color);
            final around = shapeNow(tester).inflate(ShapeRing.reach);
            expect(ring.left, near(around.left), reason: when);
            expect(ring.top, near(around.top), reason: when);
            expect(ring.right, near(around.right), reason: when);
            expect(ring.bottom, near(around.bottom), reason: when);
          },
        ),
        "the mark": (
          (child) => ShapeMark(
            mark: const ColoredBox(
              color: markInk,
              child: SizedBox.square(dimension: 20),
            ),
            child: child,
          ),
          (tester, when) async {
            final mark = await tester.inkOf(markInk);
            final around = shapeNow(tester);
            expect(mark.right, near(around.right + 6), reason: when);
            expect(mark.bottom, near(around.bottom), reason: when);
          },
        ),
      };

  Widget moving({required bool raised, required bool apart}) {
    final card = AnimatedRotation(
      turns: raised ? 0.02 : 0,
      duration: const Duration(milliseconds: 300),
      child: AnimatedScale(
        scale: raised ? 1.3 : 1,
        duration: const Duration(milliseconds: 300),
        child: const DecoratedBox(
          decoration: BoxDecoration(color: Color(0xff884422)),
          child: SizedBox.square(dimension: 120),
        ),
      ),
    );
    return KeyedSubtree(
      key: shape,
      child: apart ? RepaintBoundary(child: card) : card,
    );
  }

  for (final MapEntry(key: name, value: (around, check)) in follows.entries) {
    for (final apart in [false, true]) {
      testWidgets("$name follows what moves"
          "${apart ? " and is painted on its own" : ""}", (tester) async {
        Future<void> show({required bool raised, bool settle = false}) =>
            tester.showComponent(
              Center(
                child: around(moving(raised: raised, apart: apart)),
              ),
              settle: settle,
              motion: true,
            );

        await show(raised: false, settle: true);
        await check(tester, "at rest");

        await show(raised: true);
        for (var step = 1; step <= 4; step++) {
          await tester.pump(const Duration(milliseconds: 40));
          await check(tester, "on the way there, step $step");
        }
        // It turns back half way.
        await show(raised: false);
        for (var step = 1; step <= 8; step++) {
          await tester.pump(const Duration(milliseconds: 50));
          await check(tester, "on the way back, step $step");
        }
      });
    }
  }
}
