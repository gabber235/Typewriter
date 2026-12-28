part of "../story.dart";

/// Still water, a little lower than a whole block, over a part of the grid.
class Water {
  Water(
    this.cells, {
    required this.level,
    this.clear = 0.25,
    this.shade = StoryColors.words,
  });

  /// Which places of the grid it fills.
  final List<(int, int)> cells;

  /// How high its surface is.
  final double level;

  /// How much there is to see of what is under it.
  final double clear;

  /// What the light on it is colored with, such as that of the evening sky.
  final Color shade;
}

/// A square ring that goes out over the water from one place.
class Ring {
  const Ring({required this.at, required this.wide, required this.seen});

  final Spot at;
  final double wide;
  final double seen;
}

extension WaterOnEasel on Easel {
  /// Draws it, but for the places in [dry], where something else is now.
  void water(Water water, double life, {Set<(int, int)> dry = const {}}) {
    final pixels = this.pixels["water"];
    final color = Float64List(3);
    // It moves a whole pixel at a time.
    final shift = (life * 5).floor() % 16;
    final y = water.level;
    for (final (cx, cz) in water.cells) {
      if (dry.contains((cx, cz))) continue;
      if (!lens.shows(cx + 0.5, y, cz + 0.5, 0.8)) continue;
      for (final (i, (dx, dz)) in const [
        (0, 0),
        (1, 0),
        (1, 1),
        (0, 1),
      ].indexed) {
        final x = (cx + dx).toDouble();
        final z = (cz + dz).toDouble();
        light.mix(1, (index) {
          final lamp = light.lamps[index];
          return lamp.falls(x, y, z, 0, 1, 0);
        }, color);
        _triangles.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          dx == 0 ? pixels.left + 0.02 : pixels.right - 0.02,
          pixels.top + shift + (dz == 0 ? 0.02 : 15.98),
          color[0] * water.shade.r,
          color[1] * water.shade.g,
          color[2] * water.shade.b,
          1 - water.clear,
        );
      }
      _triangles.side(lens, splits: 4);
    }
    _flush();
  }

  /// The way of light that a low sun lays over the water: short bright strokes
  /// that come and go.
  void glitter(
    double level,
    double life,
    Color color,
    double strength, {
    required double x,
    required double from,
    required double to,
  }) {
    final paint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 90; i++) {
      final z = from + (to - from) * i / 90;
      final beat = (life * 1.6 + _dice(i, 1, 221) * 9).floor();
      final seen = _dice(i, beat, 222);
      if (seen < 0.42) continue;
      final off = (_dice(i, beat, 223) - 0.5) * (1.2 + (i / 90) * 2.4);
      final spot = Spot(x: x + off, y: level, z: z);
      if (!lens.sees(spot)) continue;
      final size = lens.sizeAt(spot);
      _canvas.drawRect(
        Rect.fromCenter(
          center: lens.of(spot),
          width: size * (0.25 + 0.5 * _dice(i, beat, 224)),
          height: max(1, size / 24),
        ),
        paint..color = color.withValues(alpha: strength * seen),
      );
    }
  }

  void rings(Iterable<Ring> rings) {
    for (final Ring(:at, :wide, :seen) in rings) {
      if (seen <= 0) continue;
      final corners = [
        for (final (dx, dz) in const [(-1, -1), (1, -1), (1, 1), (-1, 1)])
          Spot(x: at.x + dx * wide, y: at.y, z: at.z + dz * wide),
      ];
      if (!corners.every(lens.sees)) continue;
      _canvas.drawPath(
        Path()
          ..addPolygon([for (final corner in corners) lens.of(corner)], true),
        Paint()
          ..color = StoryColors.foam.withValues(alpha: seen)
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.miter
          ..strokeWidth = max(1, lens.sizeAt(at) / 16),
      );
    }
  }
}
