import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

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
}
