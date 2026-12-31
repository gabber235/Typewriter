import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  /// Six cards of 100 by 100 in rows of three, 10 apart.
  Future<List<int>> show(WidgetTester tester) async {
    final order = [0, 1, 2, 3, 4, 5];
    final cards = [for (final card in order) _Held(card)];
    await tester.showComponent(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 320,
          height: 400,
          child: StatefulBuilder(
            builder: (context, setState) => SortableGrid<_Held>(
              keys: [for (final card in order) ValueKey(card)],
              extent: 100,
              aspectRatio: 1,
              spacing: 10,
              dragged: (held) =>
                  (from: order.indexOf(held.card), pointer: held.pointer),
              onMove: (from, to) =>
                  setState(() => order.insert(to, order.removeAt(from))),
              builder: (context, index) {
                final held = cards[order[index]];
                return Draggable<_Held>(
                  data: held,
                  onDragUpdate: (details) =>
                      held.pointer = details.globalPosition,
                  feedback: const SizedBox.square(dimension: 100),
                  childWhenDragging: ColoredBox(
                    key: ValueKey("card ${order[index]}"),
                    color: Colors.grey,
                  ),
                  child: ColoredBox(
                    key: ValueKey("card ${order[index]}"),
                    color: Colors.blue,
                  ),
                );
              },
            ),
          ),
        ),
      ),
      motion: true,
    );
    return order;
  }

  Offset at(WidgetTester tester, int card) =>
      tester.getTopLeft(find.byKey(ValueKey("card $card")));

  testWidgets("the others open a gap, and the place of the card stays", (
    tester,
  ) async {
    final order = await show(tester);
    final before = [for (final card in order) at(tester, card)];
    final drag = await tester.startGesture(before[0] + const Offset(50, 50));
    await drag.moveBy(const Offset(30, 0));
    await tester.pump();

    // Over the left half of the fifth card.
    await drag.moveTo(before[4] + const Offset(20, 50));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(at(tester, 4).dx, greaterThan(before[4].dx), reason: "on its way");
    expect(
      at(tester, 4).dx,
      lessThan(before[5].dx),
      reason: "it does not jump",
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(at(tester, 0), before[0]);
    expect(at(tester, 3), before[3]);
    expect(at(tester, 4), before[5]);

    await drag.up();
    await tester.pumpAndSettle();
    expect(order, [1, 2, 3, 0, 4, 5]);
    expect(at(tester, 0), before[3]);
  });

  testWidgets("a card that goes to another row does not cross the page", (
    tester,
  ) async {
    await show(tester);
    final before = [for (var card = 0; card < 6; card++) at(tester, card)];
    final drag = await tester.startGesture(before[5] + const Offset(50, 50));
    await drag.moveBy(const Offset(-30, 0));
    await tester.pump();
    await drag.moveTo(before[0] + const Offset(20, 50));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    expect(at(tester, 0).dx, greaterThan(before[0].dx));
    expect(at(tester, 0).dx, lessThan(before[1].dx));
    expect(at(tester, 2), before[3]);
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.byKey(const ValueKey("card 2")),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets("letting go where it was changes nothing", (tester) async {
    final order = await show(tester);
    final from = at(tester, 1) + const Offset(50, 50);
    final drag = await tester.startGesture(from);
    await drag.moveBy(const Offset(25, 25));
    await tester.pump();
    await drag.moveTo(from + const Offset(5, 0));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();

    expect(order, [0, 1, 2, 3, 4, 5]);
  });
}

class _Held {
  _Held(this.card);

  final int card;
  Offset pointer = Offset.zero;
}
