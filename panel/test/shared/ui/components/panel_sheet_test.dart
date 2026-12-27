import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<PanelDriver> openSheet(
    WidgetTester tester, {
    required double height,
  }) async {
    final panel = await tester.pumpPanel(
      const [compact],
      at: PanelLocation.component(
        Builder(
          builder: (context) => Button(
            label: "Open",
            strength: ButtonStrength.plain,
            onPressed: () => showPanelSheet<void>(
              context: context,
              builder: (_) => SingleChildScrollView(
                child: SizedBox(height: height, child: const Text("Inside")),
              ),
            ),
          ),
        ),
      ),
    );
    await panel.tapOn(find.text("Open"));
    expect(panel.shows("Inside"), isTrue);
    return panel;
  }

  double sheetHeight(WidgetTester tester) => tester
      .getSize(
        find
            .ancestor(of: find.text("Inside"), matching: find.byType(Material))
            .first,
      )
      .height;

  testWidgets("a sheet is only as high as its content", (tester) async {
    await openSheet(tester, height: 120);
    expect(sheetHeight(tester), lessThan(180));
  });

  testWidgets("a sheet with much content leaves some of the page visible", (
    tester,
  ) async {
    await openSheet(tester, height: 5000);
    final window = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(sheetHeight(tester), lessThanOrEqualTo(window.height * 0.8));
  });

  for (final way in ["tapping the handle", "dragging", "tapping outside"]) {
    testWidgets("$way closes the sheet", (tester) async {
      final panel = await openSheet(tester, height: 120);
      final handle = find.bySemanticsLabel("Close");
      switch (way) {
        case "tapping the handle":
          await tester.tap(handle);
        case "dragging":
          await tester.fling(handle, const Offset(0, 300), 1500);
        default:
          await tester.tapAt(const Offset(20, 20));
      }
      await tester.pumpAndSettle();
      expect(panel.shows("Inside"), isFalse);
    });
  }
}
