part of "../story.dart";

/// Still water, a little lower than a whole block, over a part of the grid.
class Water {
  Water(
    this.cells, {
    required this.level,
    this.clear = 0.25,
    this.shade = StoryColors.words,
    this.mirrors,
  });

  /// Which places of the grid it fills.
  final List<(int, int)> cells;

  /// How high its surface is.
  final double level;

  /// How much there is to see of what is under it.
  final double clear;

  /// The color of the light on it, or its own color if it [mirrors].
  final Color shade;

  /// The sky it mirrors: far away nearly all of it, and right below the camera
  /// nothing.
  final Sky? mirrors;

  /// The color where [far] blocks away, and [low] of them below who looks. It is
  /// [ahead] of them where the sun is, up to one.
  void _mirrorOn(Float64List color, double far, double low, double ahead) {
    final flat = 1 - low / far;
    final share = flat * flat * flat * flat * (0.62 + 0.38 * ahead);
    final sun = ahead * ahead * ahead * ahead * share * share;
    final sky = mirrors!;
    const rose = StoryColors.eveningRose;
    const white = 255 / (_mirror & 0xFF);
    // From blue right to orange it would turn gray, so it goes past a rose.
    final toRose = min(1, share * 2);
    final toSky = max(0, share * 2 - 1);
    final toSun = sun * 0.45;
    final ofSky = toSky * (1 - toSun) * white;
    final ofRose = toRose * (1 - toSky) * (1 - toSun) * white;
    final ofOwn = (1 - toRose) * (1 - toSky) * (1 - toSun) * white;
    final ofSun = toSun * white;
    color
      ..[0] =
          shade.r * ofOwn +
          rose.r * ofRose +
          sky.low.r * ofSky +
          sky.sunColor.r * ofSun
      ..[1] =
          shade.g * ofOwn +
          rose.g * ofRose +
          sky.low.g * ofSky +
          sky.sunColor.g * ofSun
      ..[2] =
          shade.b * ofOwn +
          rose.b * ofRose +
          sky.low.b * ofSky +
          sky.sunColor.b * ofSun;
  }
}

/// A ring that goes out over the water from one place.
class Ring {
  const Ring({required this.at, required this.wide, required this.seen});

  /// What a splash at [since] leaves after it: two rings, one behind the other.
  static Iterable<Ring> after(
    double at,
    double since,
    Spot from, {
    double wide = 1.3,
    double lasts = 1.3,
  }) sync* {
    for (final (late, share) in const [(0.0, 1.0), (0.16, 0.72)]) {
      final k = (at - since - late) / lasts;
      if (k <= 0 || k >= 1) continue;
      yield Ring(
        at: from,
        wide: 0.2 + _out.transform(k) * wide * share,
        seen: 0.8 * (1 - k),
      );
    }
  }

  final Spot at;
  final double wide;
  final double seen;
}

/// How many drawings of water there are, each a tenth of a second after the one
/// before.
const _waters = 16;

extension WaterOnEasel on Easel {
  /// Draws it, but for the places in [dry], where something else is now.
  void water(Water water, double life, {Set<(int, int)> dry = const {}}) {
    final color = Float64List(3);
    final beat = (life * 10).floor();
    final y = water.level;
    final mirrors = water.mirrors != null;
    final name = mirrors ? "mirror" : "water";
    final drawings = [
      for (var turn = 0; turn < _waters; turn++) pixels["$name $turn"],
    ];
    final sun = water.mirrors?.sun;
    final shade = mirrors ? StoryColors.words : water.shade;
    for (final (cx, cz) in water.cells) {
      if (dry.contains((cx, cz))) continue;
      if (!lens.shows(cx + 0.5, y, cz + 0.5, 0.8)) continue;
      final eye = lens.shot.eye;
      final (ex, ey, ez) = (eye.x - cx - 0.5, eye.y - y, eye.z - cz - 0.5);
      final far = sqrt(ex * ex + ey * ey + ez * ez);
      final (:left, :top, :size) = _PixelSheet.fitFor(lens, far, ey / far);
      // Each has its own moment, so the waves do not come and go all at once.
      final own = beat + (_dice(cx, cz, 227) * _waters).floor();
      final pixels = drawings[own % _waters];
      // Some are turned around, so the waves do not run on from block to block.
      final turnsX = _dice(cx, cz, 225) < 0.5;
      final turnsZ = _dice(cx, cz, 226) < 0.5;
      for (final (i, (dx, dz)) in const [
        (0, 0),
        (1, 0),
        (1, 1),
        (0, 1),
      ].indexed) {
        final x = (cx + dx).toDouble();
        final z = (cz + dz).toDouble();
        if (mirrors) {
          final (tx, tz) = (x - eye.x, z - eye.z);
          final along = sqrt(tx * tx + tz * tz) + 0.001;
          final low = eye.y - y;
          final ahead = sun == null
              ? 0.0
              : max(0.0, (tx * sun.x + tz * sun.z) / along);
          water._mirrorOn(color, sqrt(along * along + low * low), low, ahead);
        } else {
          light.mix(1, (index) {
            final lamp = light.lamps[index];
            return lamp.falls(x, y, z, 0, 1, 0);
          }, color);
        }
        _triangles.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          left +
              ((dx == 0) != turnsX ? pixels.left + 0.02 : pixels.right - 0.02) *
                  size,
          top +
              ((dz == 0) != turnsZ ? pixels.top + 0.02 : pixels.bottom - 0.02) *
                  size,
          color[0] * shade.r,
          color[1] * shade.g,
          color[2] * shade.b,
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
      final time = life * 1.1 + _dice(i, 1, 221) * 9;
      final beat = time.floor();
      final bright = _dice(i, beat, 222);
      if (bright < 0.42) continue;
      // Each comes and goes at its own place.
      final part = time - beat;
      final seen = bright * min(1, min(part, 1 - part) / 0.18);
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

  /// Draws each as a row of pixels that lie on the water, and breaks up as it
  /// goes.
  void rings(Iterable<Ring> rings) {
    for (final (index, Ring(:at, :wide, :seen)) in rings.indexed) {
      if (seen <= 0) continue;
      final paint = Paint()
        ..color = StoryColors.foam.withValues(alpha: min(1, seen));
      const pixel = 1 / 16;
      final half = (wide * 16).round();
      // Without its corners, for a wave goes out in a round.
      final flat = half - (half * 0.35).round();
      final path = Path();
      for (var along = -flat; along < flat; along++) {
        for (var side = 0; side < 4; side++) {
          if (_dice(along ~/ 2 + 40, side + index * 4, 225) > 0.35 + seen) {
            continue;
          }
          final a = along * pixel;
          final b = (half - 1) * pixel;
          final (x, z) = switch (side) {
            0 => (a, b),
            1 => (a, -b),
            2 => (b, a),
            _ => (-b, a),
          };
          _pixelAt(path, at.x + x, at.y, at.z + z, pixel);
        }
      }
      // The corners go in steps.
      for (var step = 0; step < half - flat; step++) {
        if (_dice(step ~/ 2, index, 226) > 0.35 + seen) continue;
        for (final (sx, sz) in const [(-1, -1), (1, -1), (1, 1), (-1, 1)]) {
          _pixelAt(
            path,
            at.x + sx * (flat + step) * pixel,
            at.y,
            at.z + sz * (half - 1 - step) * pixel,
            pixel,
          );
        }
      }
      _canvas.drawPath(path, paint);
    }
  }

  /// Something huge that swims by, [long] blocks and deep down. It is only seen
  /// as a darker place in the water.
  void deep(Spot at, double long, double seen) {
    if (seen <= 0) return;
    const pixel = 1 / 8;
    final path = Path();
    final half = (long / 2 / pixel).round();
    for (var along = -half; along < half; along++) {
      final part = along / half;
      // A round head, and a tail that gets wide again at its end.
      final wide = part > -0.72
          ? sqrt(max(0, 1 - pow((part - 0.1) / 0.9, 2))) * 0.26
          : 0.05 + (-0.72 - part) * 0.75;
      final side = (long * wide / pixel).round();
      for (var across = -side; across < side; across++) {
        _pixelAt(
          path,
          at.x + along * pixel,
          at.y,
          at.z + across * pixel,
          pixel,
        );
      }
    }
    _canvas.drawPath(
      path,
      Paint()..color = StoryColors.deep.withValues(alpha: 0.6 * min(1, seen)),
    );
  }

  void _pixelAt(Path path, double x, double y, double z, double side) {
    final corners = [
      Spot(x: x, y: y, z: z),
      Spot(x: x + side, y: y, z: z),
      Spot(x: x + side, y: y, z: z + side),
      Spot(x: x, y: y, z: z + side),
    ];
    if (!corners.every(lens.sees)) return;
    path.addPolygon([for (final corner in corners) lens.of(corner)], true);
  }
}
