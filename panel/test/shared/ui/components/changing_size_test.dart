import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Widget box(double height) => Align(
    alignment: Alignment.topLeft,
    child: ChangingSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topLeft,
      child: SizedBox(width: 100, height: height),
    ),
  );

  double height(WidgetTester tester) =>
      tester.getSize(find.byType(ChangingSize)).height;

  testWidgets("a new size is reached on the way there", (tester) async {
    await tester.showComponent(box(40), motion: true);
    await tester.showComponent(box(80), settle: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(height(tester), inExclusiveRange(40, 80));

    await tester.pump(const Duration(milliseconds: 200));
    expect(height(tester), 80);
  });

  testWidgets("a new size is there at once with reduced motion", (
    tester,
  ) async {
    tester.reduceMotion();
    await tester.showComponent(box(40));
    await tester.showComponent(box(80), settle: false);
    expect(height(tester), 80);
  });
}
