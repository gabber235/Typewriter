import "dart:ui" as ui;

import "package:typewriter_panel/features/auth/presentation/story/beats.dart";
import "package:typewriter_panel/features/auth/presentation/story/story_colors.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/director.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/lens.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/light.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/mine.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/pixels.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/troupe.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Draws the mine with everybody in it, at one moment of the story.
class WorldPicture {
  WorldPicture(this._pixels)
    : _mine = Mine(_pixels),
      director = Director(_pixels);

  final Pixels _pixels;
  final Mine _mine;
  final Director director;
  final _triangles = Triangles();
  final _troupe = Troupe();

  /// Draws on [size], with what matters inside [stage]. Everything around that
  /// is more of the world. The black [bars] of a cutscene are this far in.
  void draw(
    Canvas canvas,
    Size size, {
    required Rect stage,
    required double t,
    required double life,
    required int chosen,
    double bars = 0,
  }) {
    director.set(t, life, chosen: chosen);
    final lens = Lens(director.shot, size: stage.size, middle: stage.center);
    final light = director.light;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = StoryColors.darkness);

    if (light.open > 0) {
      _mine.draw(MinePart.chamber, lens, light, _triangles);
      _triangles.draw(canvas, _pixels.paint);
      _glow(
        canvas,
        lens,
        Spot(x: 0, y: 2.4, z: -9.4),
        6.5,
        StoryColors.gateGlow,
        0.34 * light.gate,
      );
      _feet(lens, light, behind: true);
      _figures(director.behindGate, lens, light.dimmed(director.reveal));
      _triangles.draw(canvas, _pixels.paint);
    }
    _figures([(director.door, Place.origin)], lens, light);
    _mine.draw(MinePart.front, lens, light, _triangles);
    _figures([(director.rail, Place.origin)], lens, light);
    _triangles.draw(canvas, _pixels.paint);
    if (light.open > 0) _shaft(canvas, lens, light);

    _troupe.clear();
    for (final (figure, place) in director.inFront) {
      _troupe.add(figure, place);
    }
    _wallShadow(canvas, lens, light);
    _feet(lens, light, behind: false);
    _triangles.draw(canvas, _pixels.paint);
    if (t > Beats.title - 0.3 && t < Beats.ends) {
      _figures([director.title], lens, light);
    }
    _troupe
      ..draw(lens, light, _triangles)
      ..clear();
    _triangles.draw(canvas, _pixels.paint);

    final lantern = director.light.lantern;
    _glow(
      canvas,
      lens,
      MineLight.lanternAt,
      3.4,
      StoryColors.lanternGlow,
      0.42 * lantern,
    );
    _glow(
      canvas,
      lens,
      MineLight.lanternAt,
      1.0,
      StoryColors.headlampGlow,
      0.5 * lantern,
    );
    _glow(
      canvas,
      lens,
      Spot(x: 0, y: 2.1 + light.open, z: -0.2),
      1.9,
      StoryColors.emeraldGlow,
      0.3 * light.emerald,
    );
    _motes(canvas, lens, life, light);
    if (bars > 0) {
      final black = Paint()..color = StoryColors.bar;
      final above = (stage.top + stage.height * 0.03) * bars;
      final below = (size.height - stage.bottom + stage.height * 0.045) * bars;
      canvas
        ..drawRect(Rect.fromLTWH(0, 0, size.width, above), black)
        ..drawRect(
          Rect.fromLTWH(0, size.height - below, size.width, below),
          black,
        );
    }
    final white = Director.whiteAt(t, life);
    if (white > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = StoryColors.feather.withValues(alpha: white),
      );
    }
    _feathers(canvas, size, t, light);
    canvas.restore();
  }

  void _figures(Iterable<(Joint, Place)> figures, Lens lens, MineLight light) {
    final troupe = Troupe();
    for (final (figure, place) in figures) {
      troupe.add(figure, place);
    }
    troupe.draw(lens, light, _triangles);
  }

  /// The one shadow that tells the story: that of who stands before the lantern.
  /// It grows the closer he is to it. It always shows him from behind and stands
  /// on the floor, which a real one would not, but it has to be read at once.
  void _wallShadow(Canvas canvas, Lens lens, MineLight light) {
    final strength = director.lanternShadow * light.lantern.clamp(0, 1);
    final at = director.pipAt;
    if (strength <= 0 || lens.shot.eye.z < 1 || at.z < 0.2) return;
    const lamp = MineLight.lanternAt;
    final grows = lamp.z / (lamp.z - at.z);
    final middle = lamp.x + (at.x - lamp.x) * grows;
    final only = Troupe()
      ..add(director.pip.whole, Place.at(0, at.y * 0.6, 0, turn: pi));
    final wall = Path()
      ..addPolygon([
        for (final (x, y) in const [
          (-6.0, 0.0),
          (6.0, 0.0),
          (6.0, 6.0),
          (-6.0, 6.0),
        ])
          lens.of(Spot(x: x, y: y, z: 0)),
      ], true);
    canvas
      ..save()
      ..clipPath(wall);
    final paint = Paint()
      ..color = StoryColors.shadow.withValues(alpha: 0.42 * strength);
    // A flame is not a point, so the edge is soft.
    for (final (dx, larger) in const [
      (0.0, 1.0),
      (0.05, 1.025),
      (-0.05, 0.98),
    ]) {
      canvas.drawPath(
        only.shadowOnWall(
          lens,
          (x, y, z) => Spot(
            x: middle + x * grows * larger + dx,
            y: y * grows * larger * (1 + 0.16 * director.looms),
            z: 0,
          ),
        ),
        paint,
      );
    }
    canvas.restore();
  }

  /// A shadow under everybody's feet, longer away from the light.
  void _feet(Lens lens, MineLight light, {required bool behind}) {
    final white = _pixels["white"].center;
    for (final (spot, wide) in director.standing) {
      if ((spot.z < -2) != behind) continue;
      final near = (1 - spot.y * 0.55).clamp(0.0, 1.0);
      if (near <= 0) continue;
      _blob(lens, white, spot.x, spot.z, wide, wide, 0, 0.6 * near);
      if (behind) continue;
      const lamp = MineLight.lanternAt;
      final dx = spot.x - lamp.x;
      final dz = spot.z - lamp.z;
      final far = sqrt(dx * dx + dz * dz);
      if (far > 0.1) {
        final long = wide * 1.9;
        _blob(
          lens,
          white,
          spot.x + dx / far * long * 0.8,
          spot.z + dz / far * long * 0.8,
          long,
          wide * 0.8,
          atan2(dz, dx),
          0.34 * near * light.lantern * min(1, 6 / (far * far)),
        );
      }
      if (light.gate > 0 && spot.z > 0) {
        final gx = spot.x;
        final gz = spot.z + 3.2;
        final away = sqrt(gx * gx + gz * gz);
        final long = wide * 2.6;
        _blob(
          lens,
          white,
          spot.x + gx / away * long * 0.85,
          spot.z + gz / away * long * 0.85,
          long,
          wide * 0.85,
          atan2(gz, gx),
          0.5 * near * light.gate * (light.open / 4).clamp(0, 1),
        );
      }
    }
  }

  void _blob(
    Lens lens,
    Offset white,
    double x,
    double z,
    double long,
    double wide,
    double turn,
    double strength,
  ) {
    const around = 14;
    const y = 0.02;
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
        0.05,
        0.02,
        0.09,
        strength,
      );
    }

    if (strength <= 0) return;
    for (var i = 0; i < around; i++) {
      set(0, i.toDouble(), strength);
      set(1, i.toDouble(), 0);
      set(2, i + 1.0, 0);
      set(3, i.toDouble(), strength);
      _triangles.side(lens, splits: 0);
    }
  }

  /// Light in the air, which only adds.
  void _glow(
    Canvas canvas,
    Lens lens,
    Spot at,
    double size,
    Color color,
    double strength,
  ) {
    if (strength <= 0.01 || !lens.sees(at)) return;
    final middle = lens.of(at);
    final wide = lens.sizeAt(at) * size;
    canvas.drawCircle(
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

  /// The light that falls out of the gate, seen in the dust.
  void _shaft(Canvas canvas, Lens lens, MineLight light) {
    // From inside there is no beam to see.
    final outside = ((lens.shot.eye.z - 0.6) / 5).clamp(0.0, 1.0);
    if (outside == 0) return;
    final high = min(4.0, light.open);
    if (high < 0.1) return;
    final strength = 0.3 * light.gate * (high / 4) * outside;
    // From the opening down to the floor before it.
    final path = Path()
      ..addPolygon([
        for (final spot in [
          Spot(x: -2.0, y: high, z: 0.0),
          Spot(x: 2.0, y: high, z: 0.0),
          Spot(x: 4.6, y: 0.0, z: 4.6),
          Spot(x: -4.6, y: 0.0, z: 4.6),
        ])
          lens.of(spot),
      ], true);
    final from = lens.of(Spot(x: 0, y: high, z: 0));
    final to = lens.of(Spot(x: 0, y: 0, z: 4.6));
    if ((from - to).distance < 1) return;
    canvas.drawPath(
      path,
      Paint()
        ..blendMode = BlendMode.plus
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          lens.sizeAt(Spot(x: 0, y: 0, z: 2)) * 0.22,
        )
        ..shader = ui.Gradient.linear(from, to, [
          StoryColors.shaft.withValues(alpha: strength),
          StoryColors.shaft.withValues(alpha: 0),
        ]),
    );
  }

  /// Dust that hangs in the light.
  void _motes(Canvas canvas, Lens lens, double life, MineLight light) {
    final paint = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 34; i++) {
      final a = i * 2.399;
      final r = 1 + (i * 37 % 34) / 34 * 5;
      final warm = i.isEven;
      final spot = Spot(
        x: (warm ? -3.6 : 0.2) + cos(a) * r * 0.7 + sin(life * 0.21 + i) * 0.4,
        y: 0.3 + (i * 53 % 34) / 34 * 3.8 + sin(life * 0.33 + i * 2) * 0.3,
        z: (warm ? 3.0 : 2.2) + sin(a) * r * 0.45,
      );
      final strength =
          (warm
              ? light.lantern
              : light.gate * light.open / 4 + light.emerald * 0.3) *
          (0.3 + 0.3 * sin(life * 0.9 + i * 1.7));
      if (strength <= 0.02 || lens.away(spot.x, spot.y, spot.z) < 1) continue;
      final side = lens.sizeAt(spot) * 0.04;
      paint.color = (warm ? StoryColors.warmMote : StoryColors.coldMote)
          .withValues(alpha: min(1, strength));
      canvas.drawRect(
        Rect.fromCenter(center: lens.of(spot), width: side, height: side),
        paint,
      );
    }
  }

  void _feathers(Canvas canvas, Size size, double t, MineLight light) {
    final lens = Lens(
      const Shot(
        eye: Spot(x: 0, y: 0, z: 0),
        look: Spot(x: 0, y: 0, z: -1),
        wide: 0.75,
        high: 0.6,
      ),
      size: size,
      middle: size.center(Offset.zero),
    );
    _figures(
      [(director.feathers, Place.origin)],
      lens,
      const MineLight(lantern: 0, air: 1.5),
    );
    _triangles.draw(canvas, _pixels.paint);
  }
}
