import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  for (final frame in const [8, 16, 60, 100, 400]) {
    test("a spring comes to rest at its target with frames of $frame ms", () {
      final spring = SpringValue(value: 1)..target = 2;

      var highest = spring.value;
      for (var time = 0; time < 2000; time += frame) {
        final value = spring.tick(Duration(milliseconds: frame));
        if (value > highest) highest = value;
      }

      expect(spring.value, closeTo(2, 0.01));
      expect(spring.isAnimating, isFalse);
      expect(highest, lessThan(2.2), reason: "it may overshoot only a little");
    });
  }
}
