import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Matches a color that a person sees as a shade of [color].
///
/// Moving a strong color to another tone turns its hue slightly, because a
/// screen cannot show every hue at every tone.
Matcher hasHueOf(Color color) {
  final hue = Hct.fromInt(color.toARGB32()).hue;
  return isA<Color>().having(
    (shade) => (Hct.fromInt(shade.toARGB32()).hue - hue).abs(),
    "hue distance to $color",
    lessThan(10),
  );
}
