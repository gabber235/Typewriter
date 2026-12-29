import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("a line ends where its arrowhead begins, which points along its last "
      "part", () {
    final (:way, :head) = arrowedLine(const [
      Offset.zero,
      Offset(100, 0),
      Offset(100, 80),
    ], pixel: 1);

    final shape = head!.getBounds();
    expect(way.last, Offset(100, shape.top));
    expect(shape.center.dx, 100);
    expect(shape.bottom, 77);
  });

  test("a line without a length points nowhere", () {
    final corners = [Offset.zero, Offset.zero];
    expect(arrowedLine(corners, pixel: 1).head, isNull);
  });
}
