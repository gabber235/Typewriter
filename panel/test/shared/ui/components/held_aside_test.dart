import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const room = Rect.fromLTWH(0, 0, 1000, 800);
  const list = Rect.fromLTWH(0, 100, 240, 600);

  test("goes the shortest way that leaves the names free", () {
    const held = Rect.fromLTWH(200, 300, 200, 50);
    final there = held.shift(wayAside(held, list, room: room)!);
    expect(there, const Rect.fromLTWH(248, 300, 200, 50));
  });

  test("stays on the side it went to while there is room", () {
    const names = Rect.fromLTWH(300, 300, 300, 40);
    const held = Rect.fromLTWH(400, 325, 200, 50);
    expect(wayAside(held, names, room: room)!.dy, isPositive);
    expect(
      wayAside(held, names, room: room, along: AxisDirection.up)!.dy,
      isNegative,
    );
  });

  test("does not go where it does not fit", () {
    const narrow = Rect.fromLTWH(0, 0, 400, 800);
    const held = Rect.fromLTWH(180, 300, 200, 50);
    expect(
      wayAside(held, const Rect.fromLTWH(0, 0, 300, 800), room: narrow),
      isNull,
    );
  });

  for (final x in [30.0, 385.0]) {
    testWidgets("what a drop does stays on the screen at $x", (tester) async {
      final pointer = Offset(x, 60);
      const anchor = Offset(20, 20);
      await tester.pumpPanel(
        [window(const Size(420, 880))],
        at: PanelLocation.component(
          Stack(
            children: [
              const Positioned(
                left: 0,
                top: 0,
                right: 0,
                height: 100,
                child: ReadWhileHolding(
                  says: "Replace pin 3, The harbour at night",
                  child: ColoredBox(color: Colors.black),
                ),
              ),
              Positioned(
                left: x - anchor.dx,
                top: 40,
                child: IgnorePointer(
                  child: HeldAside(
                    at: ValueNotifier(pointer),
                    anchor: anchor,
                    child: const SizedBox(width: 160, height: 40),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      final note = tester.getRect(find.byType(DropHintChip));
      expect(note.top, greaterThan(100));
      expect(note.left, greaterThanOrEqualTo(8));
      expect(note.right, lessThanOrEqualTo(412));
    });
  }
}
