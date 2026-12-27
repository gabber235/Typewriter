import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<ValueNotifier<List<String>>> showList(WidgetTester tester) async {
    final items = ValueNotifier(["a", "b", "c"]);
    addTearDown(items.dispose);
    await tester.showComponent(
      SizedBox(
        width: 300,
        height: 400,
        child: ValueListenableBuilder(
          valueListenable: items,
          builder: (context, items, _) => CustomScrollView(
            slivers: [
              SliverStaggerScope(
                sliver: AnimatedSliverList<String>(
                  items: items,
                  identity: (item) => item,
                  itemBuilder: (_, item) =>
                      SizedBox(height: 50, child: Text(item)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return items;
  }

  double top(WidgetTester tester, String item) =>
      tester.getTopLeft(find.text(item)).dy;

  testWidgets("a row glides to its new place", (tester) async {
    final items = await showList(tester);
    final (first, last) = (top(tester, "a"), top(tester, "c"));

    items.value = ["c", "b", "a"];
    await tester.pump();
    await tester.pump();
    expect(top(tester, "a"), closeTo(first, 1));
    expect(top(tester, "c"), closeTo(last, 1));

    await tester.pump(const Duration(milliseconds: 170));
    expect(top(tester, "a"), inExclusiveRange(first, last));

    await tester.pumpAndSettle();
    expect(top(tester, "a"), last);
    expect(top(tester, "c"), first);
  });

  testWidgets("rows start from where they are after a row came in above them", (
    tester,
  ) async {
    final items = await showList(tester);
    items.value = ["new", ...items.value];
    await tester.pumpAndSettle();
    final before = {for (final item in items.value) item: top(tester, item)};

    items.value = ["c", "b", "a", "new"];
    await tester.pump();
    await tester.pump();
    for (final MapEntry(key: item, value: place) in before.entries) {
      expect(top(tester, item), closeTo(place, 1), reason: item);
    }
  });

  testWidgets("a new order on the way takes over without a jerk", (
    tester,
  ) async {
    const frame = Duration(milliseconds: 16);
    final items = await showList(tester);
    items.value = ["c", "b", "a"];
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(frame);
    }
    final before = top(tester, "a");
    await tester.pump(frame);
    final speed = top(tester, "a") - before;

    items.value = ["b", "c", "a"];
    await tester.pump(frame);
    var last = top(tester, "a");
    await tester.pump(frame);
    expect(top(tester, "a") - last, closeTo(speed, speed / 2));
    expect(last, inInclusiveRange(before, before + 4 * speed));

    // One that turns around slows down first.
    items.value = ["a", "c", "b"];
    await tester.pump();
    last = top(tester, "a");
    await tester.pump(frame);
    expect((top(tester, "a") - last).abs(), lessThan(3 * speed));
    await tester.pumpAndSettle();
    expect(top(tester, "a"), lessThan(top(tester, "c")));
  });

  testWidgets("a new row pushes the others down and never past their place", (
    tester,
  ) async {
    final items = await showList(tester);
    var before = top(tester, "a");
    final end = before + 50;

    items.value = ["new", ...items.value];
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = top(tester, "a");
      expect(now, inInclusiveRange(before, end));
      before = now;
    }
    expect(before, end);
  });

  testWidgets("a list whose rows come one by one knows how long it is", (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.showComponent(
      SizedBox(
        width: 300,
        height: 400,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverAnimatedRows(
              initialItemCount: 100,
              initialArrival: const Duration(milliseconds: 200),
              itemBuilder: (_, index, _) =>
                  SizedBox(height: 50, child: Text("$index")),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(scroll.position.maxScrollExtent, 100 * 50 - 400);
  });
}
