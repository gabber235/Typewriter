import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<ScrollController> show(
    WidgetTester tester, {
    required Axis scrolls,
    required Axis lies,
    required ValueChanged<double>? onChanged,
  }) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.showComponent(
      SizedBox.square(
        dimension: 300,
        child: ListView(
          controller: scroll,
          scrollDirection: scrolls,
          children: [
            SizedBox.square(
              dimension: 300,
              child: Center(
                child: Slider(
                  semanticLabel: "Volume",
                  value: 50,
                  range: const SliderRange(0, 100),
                  axis: lies,
                  onChanged: onChanged,
                ),
              ),
            ),
            const SizedBox.square(dimension: 900),
          ],
        ),
      ),
    );
    return scroll;
  }

  for (final lies in Axis.values) {
    final across = flipAxis(lies);
    final swipe = across == Axis.vertical
        ? const Offset(0, -120)
        : const Offset(-120, 0);
    for (final available in [true, false]) {
      testWidgets("a finger scrolls the list from a ${lies.name} slider that "
          "${available ? "works" : "is disabled"}", (tester) async {
        final scroll = await show(
          tester,
          scrolls: across,
          lies: lies,
          onChanged: available ? (_) {} : null,
        );
        await tester.drag(find.byType(Slider), swipe);
        await tester.pump();
        expect(scroll.offset, greaterThan(50));
      });
    }
  }

  testWidgets("a finger along the slider moves its value", (tester) async {
    final changes = <double>[];
    final scroll = await show(
      tester,
      scrolls: Axis.vertical,
      lies: Axis.horizontal,
      onChanged: changes.add,
    );
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await tester.pump();
    expect(changes.last, greaterThan(50));
    expect(scroll.offset, 0);
  });
}
