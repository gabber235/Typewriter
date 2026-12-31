import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const root = ValueKey("root");
  Widget card(double width, double height, {double corners = 0}) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xff884422),
          borderRadius: BorderRadius.circular(corners),
        ),
        child: SizedBox(width: width, height: height),
      );

  Future<Path> shapeOf(WidgetTester tester, Widget child) async {
    await tester.showComponent(
      Center(
        child: SizedBox(key: root, width: 200, height: 200, child: child),
      ),
    );
    return paintedShapeOf(tester.renderObject(find.byKey(root)));
  }

  testWidgets("a tilted card keeps its tilt", (tester) async {
    final shape = await shapeOf(
      tester,
      Center(
        child: Transform.rotate(angle: pi / 4, child: card(100, 100)),
      ),
    );

    expect(shape.getBounds().width, moreOrLessEquals(100 * sqrt2, epsilon: 1));
    expect(shape.contains(const Offset(100, 35)), isTrue);
    expect(shape.contains(const Offset(50, 50)), isFalse);
  });

  testWidgets("a thing cut into a shape has that shape, whatever is in it", (
    tester,
  ) async {
    final shape = await shapeOf(
      tester,
      ClipPath(
        clipper: const ShapeBorderClipper(
          shape: PaperSheetShape(corner: Radius.circular(4)),
        ),
        child: card(200, 200),
      ),
    );

    expect(shape.contains(const Offset(196, 196)), isFalse);
    expect(shape.contains(const Offset(4, 196)), isTrue);
  });

  testWidgets("a side that is further away is shorter", (tester) async {
    final shape = await shapeOf(
      tester,
      Center(
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.004)
            ..rotateY(0.8),
          child: card(120, 120),
        ),
      ),
    );

    final Rect(:left, :right, :top) = shape.getBounds();
    final near = shape.contains(Offset(left + 3, top + 8));
    final far = shape.contains(Offset(right - 3, top + 8));
    expect(near, isNot(far));
  });

  testWidgets("what reaches out belongs to it, and a corner between two parts "
      "stays free", (tester) async {
    final shape = await shapeOf(
      tester,
      Stack(
        children: [
          Positioned(left: 0, top: 0, child: card(100, 200, corners: 12)),
          Positioned(left: 80, top: 50, child: card(100, 100)),
        ],
      ),
    );

    expect(shape.computeMetrics(), hasLength(1));
    expect(shape.contains(const Offset(150, 100)), isTrue);
    expect(shape.contains(const Offset(150, 20)), isFalse);
    expect(shape.contains(const Offset(1, 1)), isFalse, reason: "it is round");
  });

  testWidgets("parts close beside each other are one", (tester) async {
    final shape = await shapeOf(
      tester,
      Stack(
        children: [
          Positioned(left: 0, top: 0, child: card(100, 100)),
          for (final left in [10.0, 24.0, 60.0])
            Positioned(left: left, top: 90, child: card(10, 30)),
        ],
      ),
    );

    expect(shape.contains(const Offset(22, 110)), isTrue);
    expect(shape.contains(const Offset(45, 110)), isFalse);
  });

  testWidgets("a mark stands on the corner of the shape, not of the box", (
    tester,
  ) async {
    const mark = ValueKey("mark");
    var pressed = 0;
    await tester.showComponent(
      Center(
        child: SizedBox(
          key: root,
          width: 200,
          height: 200,
          child: ShapeMark(
            mark: GestureDetector(
              key: mark,
              onTap: () => pressed++,
              child: card(20, 20),
            ),
            child: Center(child: card(100, 100)),
          ),
        ),
      ),
    );

    final corner = tester.getTopLeft(find.byKey(root)) + const Offset(149, 149);
    expect(tester.getRect(find.byKey(mark)).contains(corner), isTrue);
    await tester.tapAt(corner);
    expect(pressed, 1);
  });

  testWidgets("what is cut off is not part of it", (tester) async {
    final shape = await shapeOf(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox.square(
          dimension: 80,
          child: ClipRect(
            child: OverflowBox(
              maxWidth: 180,
              alignment: Alignment.topLeft,
              child: card(180, 80),
            ),
          ),
        ),
      ),
    );

    expect(shape.getBounds().width, moreOrLessEquals(80, epsilon: 1));
  });

  testWidgets("words below a card, or nothing but words, get the whole box", (
    tester,
  ) async {
    for (final child in [
      const Text("Words"),
      Column(children: [card(100, 100), const Text("Words")]),
    ]) {
      final shape = await shapeOf(tester, child);
      expect(shape.getBounds(), const Rect.fromLTWH(0, 0, 200, 200));
    }
  });
}
