import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the time runs from days into its end, and says so once", (
    tester,
  ) async {
    var expired = 0;
    Future<PanelDriver> show(Duration left) => tester.showComponent(
      CountdownBadge(
        start: clock.now().subtract(const Duration(days: 2)),
        end: clock.now().add(left),
        onExpired: () => expired++,
      ),
    );

    var panel = await show(const Duration(days: 1, seconds: 1));
    expect(panel.shows("1d left"), isTrue);
    await tester.pump(const Duration(seconds: 2));
    await panel.settle();
    expect(panel.shows("23h 59m left"), isTrue);

    panel = await show(const Duration(seconds: 3));
    expect(panel.shows("Expired"), isFalse);
    await tester.pump(const Duration(seconds: 4));
    await panel.settle();
    expect(panel.shows("Expired"), isTrue);
    await tester.pump(const Duration(seconds: 3));
    expect(expired, 1);
  });

  testWidgets("a time without an end never expires", (tester) async {
    final panel = await tester.showComponent(
      CountdownBadge(start: clock.now(), end: null),
    );
    expect(panel.shows("Never expires"), isTrue);
  });
}
