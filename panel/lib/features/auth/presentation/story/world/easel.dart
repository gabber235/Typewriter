part of "../story.dart";

/// What a scene is drawn on: it sees the world through the camera of the scene
/// and in its light.
class Easel {
  Easel(this.pixels);

  final Pixels pixels;
  final _triangles = Triangles();

  late Canvas _canvas;
  late Rect _stage;
  late Rect _inside;
  late Lens lens;
  late Light light;

  /// Draws [scene] on [size], as large as fits [stage]. Everything around that
  /// is more of the world. Who matters stays [inside] of what is surely seen. The bands of a cutscene have the color of
  /// the [page], so the picture itself gets wider.
  void draw(
    Canvas canvas,
    Size size, {
    required Rect stage,
    required Rect inside,
    required Scene scene,
    required Take take,
    required Color page,
  }) {
    final frame = scene.framing.at(take, stage: stage, inside: inside);
    scene.play(take);
    _canvas = canvas;
    _stage = stage;
    _inside = inside;
    light = scene.light;
    lens = Lens(
      scene.shot,
      size: stage.size * frame.closer,
      middle: stage.center + frame.by,
      picture: Offset.zero & size,
    );
    canvas.drawRect(Offset.zero & size, Paint()..color = StoryColors.darkness);
    scene.paint(this, take);
    final wideness = scene.wideness;
    if (wideness > 0) {
      final paint = Paint()..color = page;
      final above = (stage.top + stage.height * 0.03) * wideness;
      final below =
          (size.height - stage.bottom + stage.height * 0.045) * wideness;
      canvas
        ..drawRect(Rect.fromLTWH(0, 0, size.width, above), paint)
        ..drawRect(
          Rect.fromLTWH(0, size.height - below, size.width, below),
          paint,
        );
    }
    scene.write(this, take);
  }

  /// Draws [things] right before the camera, over all of a picture of [size],
  /// as seen through a [shot] of their own and in plain light.
  void over(Canvas canvas, Size size, Shot shot, List<Thing> things) {
    _canvas = canvas;
    lens = Lens(shot, size: size, middle: size.center(Offset.zero));
    light = const Light(lamps: [], strengths: [], air: 3);
    players(things);
  }

  void _flush() => _triangles.draw(_canvas, pixels.paint);

  void blocks(Blocks blocks, {int layer = 0}) {
    blocks.draw(layer, lens, light, _triangles);
    _flush();
  }

  /// Draws them all in one go, who is behind before who is in front. Only a
  /// [share] of the light gets to them, and less of them can be [seen]. Only
  /// what is [above] a height shows, for who is in water goes under in it.
  void players(
    Iterable<Thing> things, {
    double share = 1,
    double seen = 1,
    double above = double.negativeInfinity,
  }) {
    _triangles.above = above;
    final troupe = Troupe();
    for (final thing in things) {
      if (thing.shown) troupe.add(thing.whole, thing.place);
    }
    troupe.draw(
      lens,
      share == 1 ? light : light.dimmed(share),
      _triangles,
      seen: seen,
    );
    _flush();
    _triangles.above = double.negativeInfinity;
  }

  /// A shadow on the floor under everybody, longer away from each lamp, and
  /// smaller the higher they are over it.
  void shadows(Iterable<Thing> things) {
    final white = pixels["white"].center;
    for (final thing in things) {
      if (!thing.shown || thing.round <= 0) continue;
      final near = (1 - (thing.y - thing.floor) * 0.55).clamp(0.0, 1.0);
      if (near <= 0) continue;
      final wide = thing.round * (0.55 + 0.45 * near);
      final y = thing.floor + 0.075;
      _blob(white, thing.x, y, thing.z, wide, wide, 0, 0.5 * near);
      for (final (index, lamp) in light.lamps.indexed) {
        final dx = thing.x - lamp.at.x;
        final dz = thing.z - lamp.at.z;
        final far = sqrt(dx * dx + dz * dz);
        if (far < 0.1) continue;
        final (:share, :height) = lamp.through(thing.x, thing.floor, thing.z);
        final level = max(0, 1 - far / lamp.reach);
        final strength =
            0.42 *
            near *
            share *
            light.under(height) *
            min(1, light.strengths[index]) *
            level;
        final long = wide * 2.1;
        _blob(
          white,
          thing.x + dx / far * long * 0.8,
          y,
          thing.z + dz / far * long * 0.8,
          long,
          wide * 0.8,
          atan2(dz, dx),
          strength,
        );
      }
    }
    _flush();
  }

  void _blob(
    Offset white,
    double x,
    double y,
    double z,
    double long,
    double wide,
    double turn,
    double strength,
  ) {
    if (strength <= 0.01) return;
    const around = 14;
    final c = cos(turn);
    final s = sin(turn);
    void set(int index, double part, double strength) {
      final angle = part / around * 2 * pi;
      final a = cos(angle) * long;
      final b = sin(angle) * wide;
      final far = strength > 0 ? 0.0 : 1.0;
      final px = x + (a * c - b * s) * far;
      final pz = z + (a * s + b * c) * far;
      _triangles.corner(
        index,
        lens.right(px, y, pz),
        lens.up(px, y, pz),
        lens.away(px, y, pz),
        white.dx,
        white.dy,
        0.03,
        0.03,
        0.04,
        strength,
      );
    }

    for (var i = 0; i < around; i++) {
      set(0, i.toDouble(), strength);
      set(1, i.toDouble(), 0);
      set(2, i + 1.0, 0);
      set(3, i.toDouble(), strength);
      _triangles.side(lens, splits: 0);
    }
  }

  /// The shadow of somebody on the wall at zero, which grows the closer they
  /// are to the [lamp]. It always shows them from behind and stands on the
  /// floor, which a real one would not, but it has to be read at once. It never
  /// grows to more than [most] times as large as they are. Up to one it [rises]
  /// from the floor. In the [recess] of the wall it lies as deep as that is.
  ///
  /// As they [near] who sees them, up to one, it shrinks to what they really are
  /// and stays with them, instead of growing across the whole wall.
  void wallShadow(
    Thing who,
    Lamp lamp, {
    required Doorway recess,
    required double deep,
    required double strength,
    required double rises,
    double most = 9,
    double near = 0,
  }) {
    if (strength <= 0 || rises <= 0 || lens.shot.eye.z < 1) return;
    if (who.z < 0.2 || who.z > lamp.at.z - 0.2) return;
    final nears = lamp.at.z / (lamp.at.z - who.z);
    final middle = _mix(
      lamp.at.x + (who.x - lamp.at.x) * nears,
      who.x + 0.5,
      near,
    );
    final grows = _mix(min(nears, most), 1.1, near);
    final only = Troupe()
      ..add(who.whole, Place.at(0, who.y * 0.6, 0, turn: pi));
    Path opening(double half, double high) => Path()
      ..addPolygon([
        for (final (x, y) in [
          (-half, 0.0),
          (half, 0.0),
          (half, high),
          (-half, high),
        ])
          lens.of(Spot(x: x, y: y, z: 0)),
      ], true);
    final inside = opening(recess.half, recess.high);
    final paint = Paint()
      ..color = StoryColors.shadow.withValues(alpha: 0.42 * strength);
    for (final (z, part) in [
      (0.0, Path.combine(PathOperation.difference, opening(6, 8), inside)),
      (-deep, inside),
    ]) {
      _canvas
        ..save()
        ..clipPath(part);
      // A flame is not a point, so the edge is soft.
      for (final (dx, larger) in const [
        (0.0, 1.0),
        (0.05, 1.025),
        (-0.05, 0.98),
      ]) {
        _canvas.drawPath(
          only.shadowOnWall(
            lens,
            (x, y, _) => Spot(
              x: middle + x * grows * larger + dx,
              y: y * grows * larger * rises,
              z: z,
            ),
          ),
          paint,
        );
      }
      _canvas.restore();
    }
  }

  /// Light in the air, which only adds.
  void glow(Spot at, double size, Color color, double strength) {
    if (strength <= 0.01 || !lens.sees(at)) return;
    final middle = lens.of(at);
    final wide = lens.sizeAt(at) * size;
    _canvas.drawCircle(
      middle,
      wide,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(
          middle,
          wide,
          [
            color.withValues(alpha: min(1, strength)),
            color.withValues(alpha: min(1, strength) * 0.32),
            color.withValues(alpha: 0),
          ],
          const [0, 0.35, 1],
        ),
    );
  }

  /// The light that falls through an opening in the wall at zero, seen in the
  /// dust.
  void shaft(double half, double high, Color color, double strength) {
    // From inside there is no beam to see.
    final outside = ((lens.shot.eye.z - 0.6) / 5).clamp(0.0, 1.0);
    if (outside == 0 || high < 0.1 || strength <= 0) return;
    // From the opening down to the floor before it.
    final path = Path()
      ..addPolygon([
        for (final spot in [
          Spot(x: -half, y: high, z: 0),
          Spot(x: half, y: high, z: 0),
          Spot(x: half * 2.3, y: 0, z: 4.6),
          Spot(x: -half * 2.3, y: 0, z: 4.6),
        ])
          lens.of(spot),
      ], true);
    final from = lens.of(Spot(x: 0, y: high, z: 0));
    final to = lens.of(const Spot(x: 0, y: 0, z: 4.6));
    if ((from - to).distance < 1) return;
    // Next to the camera it goes on far outside the picture. A blur needs a
    // texture for all of that, and the engine draws nothing if it is too large.
    final soft = min(
      lens.sizeAt(const Spot(x: 0, y: 0, z: 2)) * 0.22,
      lens.picture.longestSide * 0.1,
    );
    final seen = Path()..addRect(lens.picture.inflate(soft * 3));
    _canvas.drawPath(
      Path.combine(PathOperation.intersect, path, seen),
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, soft)
        ..shader = ui.Gradient.linear(from, to, [
          color.withValues(alpha: strength * outside),
          color.withValues(alpha: 0),
        ]),
    );
  }

  /// Pixels of dust that hang in the light around a place. They come before who
  /// plays, for over a face they would read as a part of it. The closest to the
  /// camera would be large squares, so there are none.
  void motes(
    double life,
    Spot around,
    Color color,
    double strength, {
    int count = 17,
    double wide = 3.5,
  }) {
    final paint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < count; i++) {
      final angle = i * 2.399;
      final far = wide * (0.25 + 0.75 * (i * 7 % count) / count);
      final spot = Spot(
        x: around.x + cos(angle) * far + sin(life * 0.21 + i) * 0.4,
        y:
            around.y +
            (i * 5 % count) / count * 3.8 +
            sin(life * 0.33 + i) * 0.3,
        z: around.z + sin(angle) * far * 0.6,
      );
      final clears = (lens.away(spot.x, spot.y, spot.z) - 3).clamp(0.0, 1.0);
      final seen = strength * clears * (0.3 + 0.3 * sin(life * 0.9 + i * 1.7));
      if (seen <= 0.02) continue;
      final side = lens.sizeAt(spot) / 16;
      _canvas.drawRect(
        Rect.fromCenter(center: lens.of(spot), width: side, height: side),
        paint..color = color.withValues(alpha: min(1, seen)),
      );
    }
  }

  /// One line of small letters low in the picture, as the game tells what goes
  /// on.
  void notice(
    String text, {
    required double at,
    required double from,
    required double until,
    Color color = StoryColors.words,
  }) {
    if (at < from || at > until) return;
    final seen =
        during(at, from, from + 0.15) * (1 - during(at, until - 0.25, until));
    final pixel = max(1, _stage.height * 0.0055).toDouble();
    _letters(
      text,
      Offset(_stage.center.dx, _stage.top + _stage.height * 0.86),
      pixel,
      color,
      seen,
    );
  }

  /// Letters around the middle of their top, with the shadow that words in the
  /// game have.
  void _letters(
    String text,
    Offset top,
    double pixel,
    Color color,
    double seen,
  ) {
    final shape = text.pixels;
    final left = top.dx - text.pixelsWide * pixel / 2;
    for (final (shift, shade) in [
      (pixel, Color.lerp(color, StoryColors.black, 0.75)!),
      (0.0, color),
    ]) {
      _canvas
        ..save()
        ..translate(left + shift, top.dy + shift)
        ..scale(pixel)
        ..drawPath(shape, Paint()..color = shade.withValues(alpha: seen))
        ..restore();
    }
  }

  /// A title over the picture, in letters of whole pixels with the shadow that
  /// words in the game have. It is there [from] a moment until another.
  void title(
    String text, {
    required double at,
    required double from,
    required double until,
    String above = "",
    Color color = StoryColors.title,
    double high = 0.2,
  }) {
    if (at < from || at > until) return;
    final seen =
        during(at, from, from + 0.12) * (1 - during(at, until - 0.4, until));
    // It lands from closer by, as a stamp, but never wider than the stage. For
    // a moment it is as bright as what it was struck from.
    final near = 1 + 0.2 * (1 - during(at, from, from + 0.16, _in));
    final struck = bump(at, from + 0.1, from + 0.34);
    final wide = text.pixelsWide;
    final pixel = max(
      1,
      (min(_stage.width * 0.78, _inside.width) / wide).clamp(
        0,
        _stage.height * 0.02,
      ),
    );
    final middle = Offset(_inside.center.dx, _stage.top + _stage.height * high);
    _canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..scale(near);
    if (above.isNotEmpty) {
      _letters(
        above,
        Offset(0, -pixel * 7.5),
        pixel * 0.5,
        StoryColors.words,
        seen,
      );
    }
    _letters(
      text,
      Offset(0, -pixel * 2),
      pixel.toDouble(),
      Color.lerp(color, StoryColors.words, struck)!,
      seen,
    );
    _canvas.restore();
  }
}
