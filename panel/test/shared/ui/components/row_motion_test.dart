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
}
