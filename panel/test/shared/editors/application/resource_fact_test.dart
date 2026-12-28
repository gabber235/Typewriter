import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("a kind made for another type reads as that type", () {
    expect(resourceKind("Event<On player join>"), "On player join");
    expect(resourceKind("Random gate"), "Random gate");
  });
}
