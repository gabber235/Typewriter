import "package:typewriter_panel/features/auth/presentation/story/story_colors.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/lens.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// The light in the mine: a lantern on the floor, what shines out of the gate,
/// the emerald in its door, and a little that is everywhere.
class MineLight {
  const MineLight({
    this.lantern = 1,
    this.gate = 0,
    this.open = 0,
    this.emerald = 0,
    this.air = 1,
    this.fill = 1,
    this.onFigures = false,
  });

  static const lanternAt = Spot(x: -3.1, y: 0.42, z: 3.5);
  static const gateAt = Spot(x: 0.0, y: 2.1, z: -3.2);
  static const emeraldAt = Spot(x: 0.0, y: 2.1, z: 0.7);

  static const lanternLamp = Lamp(
    at: Spot(x: -3.1, y: 0.9, z: 3.5),
    color: StoryColors.lantern,
    reach: 3.7,
  );
  static const gateLamp = Lamp(at: gateAt, color: StoryColors.gate, reach: 5.2);
  static const emeraldLamp = Lamp(
    at: emeraldAt,
    color: StoryColors.emerald,
    reach: 2.3,
  );

  /// Half of how wide the way through the gate is, and where it ends.
  static const gateHalf = 2.0;

  final double lantern;
  final double gate;

  /// How high the door is up. No light comes through below that.
  final double open;
  final double emerald;
  final double air;

  /// How much stronger the light of the air is on figures. A camera that is
  /// close to somebody brings some light of its own.
  final double fill;

  /// Figures get a whiter light than the rock, so they keep their own colors
  /// and stand out from it.
  final bool onFigures;

  MineLight get forFigures => MineLight(
    lantern: lantern,
    gate: gate,
    open: open,
    emerald: emerald,
    air: air * fill,
    onFigures: true,
  );

  /// The same light, of which only a [share] gets somewhere.
  MineLight dimmed(double share) => MineLight(
    lantern: lantern * share,
    gate: gate * share,
    open: open,
    emerald: emerald * share,
    air: air * share,
    fill: fill,
  );

  /// The light everywhere, which has no place and is stronger from the front.
  static double airOn(double nx, double ny, double nz) =>
      0.23 + 0.08 * max(0, ny) + 0.15 * max(0, nz * 0.8 + nx * 0.45);

  /// How much of the light behind the gate gets past its sides, and how high
  /// it goes through the gate. Behind the wall it is everywhere.
  static ({double share, double height}) through(double x, double y, double z) {
    if (z <= 0) return (share: 1, height: -9);
    final t = z / (z - gateAt.z);
    final across = x + (gateAt.x - x) * t;
    return (
      share: ((gateHalf + 0.25 - across.abs()) / 0.7).clamp(0, 1),
      height: y + (gateAt.y - y) * t,
    );
  }

  /// How much of it an open door lets through at that [height].
  double under(double height) => ((open - height + 0.3) / 0.8).clamp(0, 1);

  double red(double air, double lantern, double gate, double emerald) =>
      this.air * air * (onFigures ? 1.75 : 0.9) +
      this.lantern * lantern * 1.55 +
      this.gate * gate * (onFigures ? 0.62 : 0.14) +
      this.emerald * emerald * 0.2;
  double green(double air, double lantern, double gate, double emerald) =>
      this.air * air * (onFigures ? 1.6 : 0.72) +
      this.lantern * lantern * 0.94 +
      this.gate * gate * (onFigures ? 1.02 : 1.15) +
      this.emerald * emerald * 1.1;
  double blue(double air, double lantern, double gate, double emerald) =>
      this.air * air * (onFigures ? 1.95 : 1.36) +
      this.lantern * lantern * 0.42 +
      this.gate * gate * 1.02 +
      this.emerald * emerald * 0.55;
}
