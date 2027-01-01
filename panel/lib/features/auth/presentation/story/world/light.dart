part of "../story.dart";

/// An opening in the wall at zero, which only lets the light behind it through.
class Doorway {
  const Doorway({required this.half, required this.high});

  /// Half of how wide it is.
  final double half;

  final double high;
}

/// A light at one place. It gets weaker with every block away from it, as the
/// light of a block does.
class Lamp {
  const Lamp({
    required this.at,
    required this.color,
    required this.reach,
    this.behind,
  }) : casts = false;

  /// The sun, as a lamp so far away that it gets everywhere the same. Blocks
  /// cast a shadow in it.
  Lamp.sun(Spot towards, this.color)
    : at = Spot(x: towards.x * 60, y: towards.y * 60, z: towards.z * 60),
      reach = 900,
      behind = null,
      casts = true;

  final Spot at;
  final Color color;

  /// How many blocks away nothing of it is left.
  final double reach;

  /// The opening it shines through.
  final Doorway? behind;

  /// Whether blocks stand in its way.
  final bool casts;

  /// How much of it gets to a side there that looks along the normal.
  double falls(double x, double y, double z, double nx, double ny, double nz) {
    final dx = at.x - x;
    final dy = at.y - y;
    final dz = at.z - z;
    final far = sqrt(dx * dx + dy * dy + dz * dz);
    final level = 1 - far / reach;
    if (level <= 0) return 0;
    final facing = (dx * nx + dy * ny + dz * nz) / (far + 0.0001);
    // A side turned away gets less of it, but never nothing.
    final turned = facing > -0.25
        ? 0.45 + 0.55 * ((facing + 0.25) / 1.25)
        : 0.45;
    return level / (2.6 - 1.6 * level) * turned;
  }

  /// How much of it comes past the sides of its opening, and how high it goes
  /// through there. In front of the opening it is everywhere.
  ({double share, double height}) through(double x, double y, double z) {
    final behind = this.behind;
    if (behind == null || z <= 0) return (share: 1, height: -9);
    final t = z / (z - at.z);
    final across = x + (at.x - x) * t;
    return (
      share: clampDouble((behind.half + 0.25 - across.abs()) / 0.7, 0, 1),
      height: y + (at.y - y) * t,
    );
  }
}

/// How strong every light of a set is at one moment.
class Light {
  const Light({
    required this.lamps,
    required this.strengths,
    this.air = 1,
    this.open = 0,
    this.fill = 1,
    this.tint = StoryColors.caveAir,
  });

  final List<Lamp> lamps;

  /// How strong each of the [lamps] is.
  final List<double> strengths;

  /// The light that is everywhere.
  final double air;

  /// How high the door of an opening is up. No light comes through below that.
  final double open;

  /// How much stronger the [air] is on who plays. A camera close to somebody
  /// brings some light of its own.
  final double fill;

  /// The color of the [air], a bit colder than that of a flame or the sun.
  final Color tint;

  Light get onPlayers => Light(
    lamps: lamps,
    strengths: strengths,
    air: air * fill * 1.25,
    open: open,
    tint: tint,
  );

  /// The same light, of which only a [share] gets somewhere.
  Light dimmed(double share) => Light(
    lamps: lamps,
    strengths: [for (final strength in strengths) strength * share],
    air: air * share,
    open: open,
    fill: fill,
    tint: tint,
  );

  /// How light each side of a block is: the top the most, then the sides along
  /// the wall, then those out of it, and below it is the darkest. This is what
  /// lets a block read as a block.
  static double sideOn(double nx, double ny, double nz) =>
      nx * nx * 0.62 + nz * nz * 0.82 + ny * ny * (ny > 0 ? 1 : 0.5);

  /// Full light that comes on slowly, so the shade in the brightest places does
  /// not get lost over white.
  static double softly(double light) {
    if (light <= 0.8) return light;
    final over = (light - 0.8) * 3;
    return 0.8 + 0.34 * over / (1 + over);
  }

  /// How much an open door lets through at that [height].
  double under(double height) => clampDouble((open - height + 0.3) / 0.8, 0, 1);

  /// The color of the light where [got] of each lamp comes, and [air] of the
  /// rest.
  void mix(double air, double Function(int lamp) got, Float64List to) {
    var red = this.air * air * tint.r;
    var green = this.air * air * tint.g;
    var blue = this.air * air * tint.b;
    for (var i = 0; i < lamps.length; i++) {
      final much = got(i) * strengths[i];
      if (much <= 0) continue;
      final color = lamps[i].color;
      red += much * color.r;
      green += much * color.g;
      blue += much * color.b;
    }
    to
      ..[0] = red
      ..[1] = green
      ..[2] = blue;
  }
}
