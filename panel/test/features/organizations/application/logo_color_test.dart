import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

Uint8List _picture(Map<Color, int> pixels) => Uint8List.fromList([
  for (final MapEntry(key: color, value: count) in pixels.entries)
    for (var pixel = 0; pixel < count; pixel++)
      for (final part in [color.r, color.g, color.b, color.a])
        (part * 255).round(),
]);

double _hueOf(Color color) => HSVColor.fromColor(color).hue;

void main() {
  const blue = Color(0xFF1668E3);
  const orange = Color(0xFFE07018);

  test("a little color stands out among a lot of black and white", () {
    final color = standoutColor(
      _picture({Colors.black: 300, Colors.white: 200, blue: 60}),
    );

    expect(_hueOf(color!), closeTo(_hueOf(blue), 4));
  });

  test("the color there is most of wins, and is not mixed with another", () {
    final color = standoutColor(_picture({blue: 120, orange: 300}));

    expect(_hueOf(color!), closeTo(_hueOf(orange), 4));
  });

  test("a black and white picture gives a gray", () {
    final color = standoutColor(
      _picture({Colors.black: 300, Colors.white: 200}),
    );

    expect(HSVColor.fromColor(color!).saturation, lessThan(0.05));
  });

  test("a picture with nothing in it has no color", () {
    expect(standoutColor(_picture({Colors.transparent: 400})), isNull);
  });

  test("a band can be told from its card in both themes", () {
    double contrast(Color a, Color b) {
      final (one, other) = (a.computeLuminance(), b.computeLuminance());
      return (max(one, other) + 0.05) / (min(one, other) + 0.05);
    }

    for (final brightness in Brightness.values) {
      final card = buildTheme(brightness)
          .extension<TypewriterColors>()!
          .surfaceRaised;
      for (final logo in [Colors.black, Colors.white, Colors.yellow, blue]) {
        expect(
          contrast(logo.bandIn(brightness), card),
          greaterThan(1.7),
          reason: "$logo in $brightness",
        );
      }
    }
  });
}
