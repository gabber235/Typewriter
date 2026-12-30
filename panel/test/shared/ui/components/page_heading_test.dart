import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("what stands beside the title never takes a line of its own", (
    tester,
  ) async {
    const trailing = Key("trailing");
    double height(WidgetTester tester) =>
        tester.getSize(find.byType(PageHeading)).height;
    Widget heading({required bool full}) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 520,
        child: PageHeading(
          title: "Services",
          trailing: full
              ? const SizedBox(key: trailing, width: 150, height: 28)
              : null,
        ),
      ),
    );
    await tester.showComponent(heading(full: false));
    final alone = height(tester);
    await tester.showComponent(heading(full: true));

    expect(height(tester), alone);
    expect(
      tester.getCenter(find.byKey(trailing)).dy,
      closeTo(tester.getCenter(find.text("Services")).dy, 1),
    );
  });
}
