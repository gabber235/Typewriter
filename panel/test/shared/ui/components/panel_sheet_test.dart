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

  testWidgets("pulling down a list from its top pulls the sheet away", (
    tester,
  ) async {
    final panel = await openSheet(tester, height: 5000);
    final list = tester.getCenter(find.byType(SingleChildScrollView));
    await tester.dragFrom(list, const Offset(0, -300));
    await tester.pumpAndSettle();
    final scrolled = tester.getTopLeft(find.text("Inside")).dy;

    // Back to the top first, and only then the sheet follows.
    final finger = await tester.startGesture(list);
    await finger.moveBy(const Offset(0, 20));
    await finger.moveBy(const Offset(0, 100));
    await tester.pump();
    final handle = find.bySemanticsLabel("Close");
    final top = tester.getTopLeft(handle).dy;
    expect(tester.getTopLeft(find.text("Inside")).dy, greaterThan(scrolled));

    await finger.moveBy(const Offset(0, 400));
    await tester.pump();
    final pulled = tester.getTopLeft(handle).dy;
    expect(pulled, greaterThan(top + 100));

    // Pushing up brings the sheet back before the list scrolls.
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(tester.getTopLeft(handle).dy, closeTo(pulled - 60, 1));

    await finger.moveBy(const Offset(0, 400));
    await finger.up();
    await tester.pumpAndSettle();
    expect(panel.shows("Inside"), isFalse);
  });

  testWidgets("a sheet pulled down a little comes back", (tester) async {
    final panel = await openSheet(tester, height: 5000);
    final handle = find.bySemanticsLabel("Close");
    final top = tester.getTopLeft(handle).dy;
    await tester.timedDrag(
      find.byType(SingleChildScrollView),
      const Offset(0, 90),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(panel.shows("Inside"), isTrue);
    expect(tester.getTopLeft(handle).dy, closeTo(top, 1));
  });

  testWidgets("a mouse keeps working on a sheet whose list moves by itself", (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    late StateSetter refill;
    var rows = 4;
    var pressed = 0;
    final panel = await tester.pumpPanel(
      const [compact],
      at: PanelLocation.component(
        Builder(
          builder: (context) => Button(
            label: "Open",
            onPressed: () => showPanelSheet<void>(
              context: context,
              builder: (_) => StatefulBuilder(
                builder: (context, setState) {
                  refill = setState;
                  return ListView(
                    shrinkWrap: true,
                    controller: scroll,
                    children: [
                      for (var row = 0; row < rows; row++)
                        Button(label: "Row $row", onPressed: () => pressed++),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await panel.tapOn(find.text("Open"));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text("Row 1")));
    addTearDown(mouse.removePointer);

    // The menu shows its chosen entry like this once more entries arrive.
    refill(() {
      rows = 60;
      WidgetsBinding.instance.addPostFrameCallback((_) => scroll.jumpTo(200));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await mouse.down(tester.getCenter(find.text("Row 10")));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(pressed, 1);
  });
}
