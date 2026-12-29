import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  final style = TimelineStyle.fallback(ThemeData());
  Map<int, TimelineTick> linesAt(double pixelsPerFrame) => {
    for (final tick in style.gridAt(pixelsPerFrame).between(0, 400))
      tick.frame: tick,
  };

  test("small lines stand between the large ones at every zoom", () {
    for (var zoom = 0.6; zoom < style.maxPixelsPerFrame / 5; zoom *= 1.1) {
      final lines = linesAt(zoom);
      expect(lines[0]!.large, 1, reason: "$zoom");
      expect(
        lines.values.where((it) => it.shown > 0 && it.large == 0),
        isNotEmpty,
        reason: "$zoom",
      );
    }
  });

  test("a line comes, grows and goes gradually while a person zooms", () {
    for (var zoom = 0.3; zoom < 50; zoom *= 1.01) {
      final before = linesAt(zoom);
      final after = linesAt(zoom * 1.01);
      for (final frame in {...before.keys, ...after.keys}) {
        for (final part in <double Function(TimelineTick)>[
          (it) => it.shown,
          (it) => it.large,
        ]) {
          final was = switch (before[frame]) {
            final line? => part(line),
            null => 0,
          };
          final now = switch (after[frame]) {
            final line? => part(line),
            null => 0,
          };
          expect((now - was).abs(), lessThan(0.06), reason: "$frame at $zoom");
        }
      }
    }
  });
}
