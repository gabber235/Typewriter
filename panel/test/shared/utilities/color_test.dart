import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("any color becomes readable on any background", () {
    final generator = Generator(4711);
    Color color() => Color(0xFF000000 | generator.integer(0x1000000));
    for (var index = 0; index < 500; index++) {
      final background = color();
      final text = color();
      expect(
        wcagContrast(text.readableOn(background), background),
        greaterThanOrEqualTo(4.5),
        reason: "$text on $background (seed ${generator.seed})",
      );
    }
  });

  test("a color that already reads well is left alone", () {
    const navy = Color(0xFF101060);
    expect(navy.readableOn(Colors.white), navy);
  });

  test("an adjusted color keeps its hue and stops at the asked contrast", () {
    const teal = Color(0xFF009688);
    for (final background in [Colors.white, const Color(0xFF111318)]) {
      final adjusted = teal.readableOn(background, contrast: 6);
      expect(wcagContrast(adjusted, background), closeTo(6, 0.15));
      expect(
        HSLColor.fromColor(adjusted).hue,
        closeTo(HSLColor.fromColor(teal).hue, 6),
      );
    }
  });
}
