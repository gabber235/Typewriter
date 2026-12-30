part of "../story.dart";

/// The sky over a set: its colors, and the square sun, moon, stars and clouds in
/// it.
class Sky {
  const Sky({
    required this.top,
    required this.low,
    this.sun,
    this.sunColor = StoryColors.sun,
    this.moon,
    this.stars = 0,
    this.clouds = 0,
    this.cloudColor = StoryColors.words,
  });

  /// The color right above, and that where it meets the ground.
  final Color top;
  final Color low;

  /// In which direction the sun and the moon are, seen from the middle.
  final Spot? sun;
  final Color sunColor;
  final Spot? moon;

  /// How much there is to see of the stars and of the clouds, up to one.
  final double stars;
  final double clouds;
  final Color cloudColor;

  /// Halfway from one to the next. The sun and the moon are where the caller
  /// puts them.
  static Sky between(Sky from, Sky to, double t, {Spot? sun, Spot? moon}) =>
      Sky(
        top: Color.lerp(from.top, to.top, t)!,
        low: Color.lerp(from.low, to.low, t)!,
        sun: sun,
        sunColor: Color.lerp(from.sunColor, to.sunColor, t)!,
        moon: moon,
        stars: _mix(from.stars, to.stars, t),
        clouds: _mix(from.clouds, to.clouds, t),
        cloudColor: Color.lerp(from.cloudColor, to.cloudColor, t)!,
      );
}

extension SkyOnEasel on Easel {
  static const _away = 90.0;

  Offset _towards(Spot direction) {
    final eye = lens.shot.eye;
    return lens.of(
      Spot(
        x: eye.x + direction.x * _away,
        y: eye.y + direction.y * _away,
        z: eye.z + direction.z * _away,
      ),
    );
  }

  bool _isAhead(Spot direction) {
    final eye = lens.shot.eye;
    return lens.away(
          eye.x + direction.x,
          eye.y + direction.y,
          eye.z + direction.z,
        ) >
        0.05;
  }

  /// Fills the picture with the [sky]. It comes before everything else.
  void sky(Sky sky, double life) {
    final shot = lens.shot;
    final dx = shot.look.x - shot.eye.x;
    final dz = shot.look.z - shot.eye.z;
    final far = max(0.01, sqrt(dx * dx + dz * dz));
    final ahead = Spot(x: dx / far, y: 0, z: dz / far);
    final edge = _towards(ahead).dy;
    final above = _towards(Spot(x: ahead.x, y: 0.75, z: ahead.z)).dy;
    final all = lens.picture;
    _canvas.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, edge),
          Offset(0, min(above, edge - 1)),
          [sky.low, Color.lerp(sky.low, sky.top, 0.62)!, sky.top],
          const [0, 0.42, 1],
        ),
    );
    if (sky.stars > 0) _stars(sky.stars, life);
    if (sky.moon case final moon?) {
      _disc(moon, 7, StoryColors.moon, StoryColors.moonShade, 0.18);
    }
    if (sky.sun case final sun?) {
      _disc(sun, 9, sky.sunColor, StoryColors.sunMiddle, 0.6);
    }
    if (sky.clouds > 0) _clouds(sky, life);
  }

  void _stars(double strength, double life) {
    final paint = Paint();
    for (var i = 0; i < 130; i++) {
      final around = _dice(i, 1, 201) * 2 * pi;
      final up = 0.06 + _dice(i, 2, 202) * 0.94;
      final wide = sqrt(1 - up * up * 0.9);
      final star = Spot(x: cos(around) * wide, y: up, z: sin(around) * wide);
      if (!_isAhead(star)) continue;
      final seen =
          strength * (0.45 + 0.4 * _dice(i, 3, 203) + 0.15 * sin(life * 2 + i));
      final side = lens.zoom / 230 * (i % 5 == 0 ? 2 : 1.25);
      _canvas.drawRect(
        Rect.fromCenter(center: _towards(star), width: side, height: side),
        paint..color = StoryColors.star.withValues(alpha: seen.clamp(0, 1)),
      );
    }
  }

  /// A square light in the sky, of eight by eight pixels, with a glow around it.
  void _disc(Spot at, double size, Color color, Color inside, double glow) {
    if (!_isAhead(at)) return;
    final middle = _towards(at);
    final side = lens.zoom / _away * size;
    final wide = side * 5;
    _canvas
      ..drawCircle(
        middle,
        wide,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            middle,
            wide,
            [
              color.withValues(alpha: glow),
              color.withValues(alpha: glow * 0.3),
              color.withValues(alpha: 0),
            ],
            const [0, 0.35, 1],
          ),
      )
      ..drawRect(
        Rect.fromCenter(center: middle, width: side, height: side),
        Paint()..color = color,
      )
      ..drawRect(
        Rect.fromCenter(
          center: middle,
          width: side * 0.75,
          height: side * 0.75,
        ),
        Paint()..color = inside,
      );
  }

  /// Clouds of large squares that drift by, all at the same height. Each is as
  /// thick as a step, so from below they look soft and not like paper.
  void _clouds(Sky sky, double life) {
    const cell = 7.0;
    const high = 30.0;
    const thick = 2.6;
    final drift = life * 0.35;
    final first = (drift / cell).floor();
    bool isThere(int row, int column) =>
        _spots((column + first) & 15, row & 15, 4, 2, 211) >= 0.62;
    void add(Path path, List<Spot> corners) {
      if (!corners.every(lens.sees)) return;
      path.addPolygon([for (final corner in corners) lens.of(corner)], true);
    }

    final eye = lens.shot.eye;
    final (sides, under) = (Path(), Path());
    for (var row = -10; row < 0; row++) {
      for (var column = -13; column < 13; column++) {
        if (!isThere(row, column)) continue;
        final x = (column + first) * cell - drift;
        final z = row * cell;
        Spot at(double dx, double dy, double dz) =>
            Spot(x: x + dx, y: high + dy, z: z + dz);
        add(under, [
          at(0, 0, 0),
          at(cell, 0, 0),
          at(cell, 0, cell),
          at(0, 0, cell),
        ]);
        // Only the sides that look at the camera.
        if (!isThere(row + 1, column)) {
          add(sides, [
            at(0, 0, cell),
            at(cell, 0, cell),
            at(cell, thick, cell),
            at(0, thick, cell),
          ]);
        }
        final side = x > eye.x ? 0.0 : cell;
        if (!isThere(row, column + (side == 0 ? -1 : 1))) {
          add(sides, [
            at(side, 0, 0),
            at(side, 0, cell),
            at(side, thick, cell),
            at(side, thick, 0),
          ]);
        }
      }
    }
    final color = sky.cloudColor;
    final shade = Color.lerp(color, sky.top, 0.16)!;
    _canvas
      ..drawPath(
        sides,
        Paint()..color = color.withValues(alpha: 0.9 * sky.clouds),
      )
      ..drawPath(
        under,
        Paint()..color = shade.withValues(alpha: 0.86 * sky.clouds),
      );
  }

  /// Air between here and what is far away, which takes the color of the sky
  /// where that meets the ground.
  void haze(Color color, double strength, {double high = 5}) {
    if (strength <= 0) return;
    final eye = lens.shot.eye;
    final edge = lens.of(Spot(x: eye.x, y: 0, z: eye.z - _away)).dy;
    final top = lens.of(Spot(x: eye.x, y: high * 4, z: eye.z - _away)).dy;
    final all = lens.picture;
    _canvas.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, edge),
          Offset(0, min(top, edge - 1)),
          [color.withValues(alpha: strength), color.withValues(alpha: 0)],
        )
        ..blendMode = BlendMode.srcOver,
    );
  }
}
