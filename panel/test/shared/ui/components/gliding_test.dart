import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  const below = Key("below");
  const words = "A realm keeps your content and engines play it";

  Widget page(double width, Widget child) => Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(key: below, height: 10, width: 10),
        ],
      ),
    ),
  );
  double top(WidgetTester tester) => tester.getRect(find.byKey(below)).top;

  /// Changes the width a little in every frame, as an inspector that opens
  /// does, and returns where the thing below stood in each of them.
  Future<List<double>> resize(
    WidgetTester tester,
    Widget child, {
    required double from,
    required double to,
  }) async {
    final tops = <double>[];
    for (var step = 0; step <= 60; step++) {
      final width = from + (to - from) * min(1, step / 20);
      await tester.showComponent(page(width, child), settle: false);
      await tester.pump(_frame);
      tops.add(top(tester));
    }
    return tops;
  }

  void expectCalm(List<double> tops) {
    expect((tops.last - tops.first).abs(), greaterThan(8));
    for (final (index, now) in tops.indexed.skip(1)) {
      expect((now - tops[index - 1]).abs(), lessThan(4), reason: "$index");
    }
  }

  for (final (name, child) in <(String, Widget)>[
    ("text", const GlidingText(words)),
    (
      "row",
      GlidingWrap(
        children: [
          for (var i = 0; i < 6; i++) const SizedBox(width: 100, height: 28),
        ],
      ),
    ),
  ]) {
    testWidgets("what stands below a $name glides while the width moves", (
      tester,
    ) async {
      await tester.showComponent(page(760, child), motion: true);
      expectCalm(await resize(tester, child, from: 760, to: 420));
      expectCalm(await resize(tester, child, from: 420, to: 760));
    });

    testWidgets("a $name is there at once with reduced motion", (tester) async {
      tester.reduceMotion();
      await tester.showComponent(page(760, child));
      final before = top(tester);
      await tester.showComponent(page(420, child), settle: false);
      final after = top(tester);
      expect(after, greaterThan(before));
      await tester.pump(const Duration(seconds: 1));
      expect(top(tester), after);
    });
  }

  testWidgets("a way back halfway goes on from where it is", (tester) async {
    const child = GlidingText(words);
    await tester.showComponent(page(760, child), motion: true);
    await tester.showComponent(page(420, child), settle: false);
    for (var i = 0; i < 6; i++) {
      await tester.pump(_frame);
    }
    final halfway = top(tester);
    await tester.showComponent(page(760, child), settle: false);
    expect(top(tester), closeTo(halfway, 4));
    await tester.pumpAndSettle();
    expect(top(tester), lessThan(halfway));
  });

  testWidgets("a child is pressed where it is shown on its way", (
    tester,
  ) async {
    var pressed = 0;
    Widget row(double width) => page(
      width,
      GlidingWrap(
        children: [
          const SizedBox(width: 200, height: 40),
          GestureDetector(
            key: const Key("last"),
            behavior: HitTestBehavior.opaque,
            onTap: () => pressed++,
            child: const SizedBox(width: 100, height: 40),
          ),
        ],
      ),
    );
    await tester.showComponent(row(320), motion: true);
    final before = tester.getTopLeft(find.byKey(const Key("last")));
    await tester.showComponent(row(220), settle: false);
    expect(tester.getTopLeft(find.byKey(const Key("last"))), before);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const Key("last")));
    expect(pressed, 1);
  });
}
