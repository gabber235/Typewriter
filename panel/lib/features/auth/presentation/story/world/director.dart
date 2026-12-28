import "package:typewriter_panel/features/auth/presentation/story/beats.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/cast.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/lens.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/light.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/pixels.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Box;

part "director_player.dart";
part "director_things.dart";
part "director_zombies.dart";

const _soft = Curves.easeInOutCubic;
const _out = Curves.easeOutCubic;
const _in = Curves.easeInCubic;
const _jump = Curves.easeInOutSine;
const _over = Curves.easeOutBack;

/// Where somebody stands, and which way they look.
class _Stand {
  double x = 0;
  double y = 0;
  double z = 0;
  double turn = 0;

  Place get place => Place.at(x, y, z, turn: turn);
}

/// Puts everybody and everything in its place for one moment of the story.
///
/// Every moment follows from the time alone, so the story can be shown from any
/// moment on. What goes on all the time, such as breathing, follows the time
/// that never stops.
class Director {
  Director(Pixels pixels)
    : player = Player(pixels),
      pip = Pip(pixels),
      mum = Mum(pixels),
      chicken = Chicken(pixels) {
    _build(pixels);
  }

  final Player player;
  final Pip pip;
  final Mum mum;
  final Chicken chicken;

  final playerAt = _Stand();
  final pipAt = _Stand();
  final mumAt = _Stand();
  final chickenAt = _Stand();

  late final Joint door;
  late final Joint _emerald;
  late final Joint _emeraldBits;
  late final Joint _lantern;
  late final Joint _crates;
  late final Joint _posts;
  late final Joint _rail;
  late final Joint _cartBack;
  late final Joint _cart;
  late final Joint _tower;
  late final Joint _hearts;
  late final Joint _puffs;
  late final List<Joint> _dirt;
  late final List<Joint> _chips;
  late final List<Joint> _heart;
  late final List<Joint> _puff;
  late final List<Joint> _feathers;
  late final Joint _title;
  late final List<Joint> _letters;

  double _cartAlong = 0;

  static const playerHome = Spot(x: 0.45, y: 0.0, z: 1.15);
  static const _strikesFrom = Spot(x: -0.62, y: 0.0, z: 1.1);
  static const _pipHides = Spot(x: -2.28, y: 0.0, z: 2.5);
  static const _pipStands = Spot(x: -1.15, y: 0.0, z: 1.8);
  static const _mumHides = Spot(x: 2.95, y: 0.0, z: 1.0);
  static const cartHome = Spot(x: 2.75, y: 0.0, z: 3.1);

  static const towerHome = Spot(x: 2.3, y: 0.0, z: 1.75);

  /// Which way the rail runs.
  static const _railTurn = 0.95;

  /// The boxes of the front part, those behind the gate, and those right before
  /// the camera.
  late Shot shot;
  late MineLight light;

  /// Sets everything for [t] seconds into the story, in which the answer was
  /// [chosen]. The time that never stops is [life].
  void set(double t, double life, {required int chosen}) {
    _cartAlong = 0;
    _gate(t, life);
    _player(t, life, tower: chosen == 1);
    _chicken(t, life);
    _pip(t, life);
    _mum(t, life);
    _things(t, life, tower: chosen == 1);
    _camera(t, life);
  }

  double _up = 0;
  double _wallShadow = 0;
  double _looms = 0;

  double get lanternShadow => _wallShadow;

  /// How much more than himself the shadow of the little one is, up to one.
  double get looms => _looms;

  /// When each block of the tower is put down.
  static double _placesDirt(int block) => block < 3
      ? Beats.escape + 0.34 + block * 0.3
      : Beats.charge + 0.42 + (block - 3) * 0.3;

  /// How many blocks of the tower are there.
  static int blocksAt(double t) =>
      [0, 1, 2].where((block) => t >= _placesDirt(block)).length;

  // The camera.

  /// How the mine is seen while everybody plays in it.
  static const wide = Shot(
    eye: Spot(x: 3.0, y: 2.9, z: 9.9),
    look: Spot(x: -0.25, y: 1.6, z: 1.2),
    wide: 0.45,
    high: 0.32,
  );
  static const _before = Shot(
    eye: Spot(x: 0.35, y: 0.55, z: 6.2),
    look: Spot(x: 0, y: 1.45, z: -3),
    wide: 0.42,
    high: 0.32,
  );
  static const _close = Shot(
    eye: Spot(x: 0.3, y: 0.66, z: -0.2),
    look: Spot(x: 0.05, y: 0.66, z: -2.6),
    wide: 0.36,
    high: 0.32,
  );
  static const _hero = Shot(
    eye: Spot(x: 0.95, y: 0.8, z: 9.2),
    look: Spot(x: 0.3, y: 2.0, z: 0),
    wide: 0.4,
    high: 0.32,
  );

  void _camera(double t, double life) {
    final arrive = during(
      t,
      Beats.cutscene,
      Beats.cutscene + 0.95,
      Curves.easeInOutSine,
    );
    final push = during(t, Beats.rises + 0.55, Beats.chicken - 0.2, _soft);
    final back = during(t, Beats.mounts + 0.2, Beats.title - 0.1, _soft);
    var at = Shot.between(wide, _before, arrive);
    at = Shot.between(at, _close, push);
    at = Shot.between(at, _hero, back);
    // On the title the camera keeps going closer, ever so slowly.
    final nears =
        during(t, Beats.title, Beats.charge + 0.6, Curves.easeInOutSine) * 0.6;
    // A little closer to who matters, and back.
    final lean =
        during(t, Beats.whisper - 0.4, Beats.asks) *
        (1 - during(t, Beats.chosen, Beats.scare)) *
        0.05;
    final knock =
        shake(t, Beats.strike, lasts: 0.35) * 0.05 +
        shake(t, Beats.opens, lasts: 0.5) * 0.04 +
        shake(t, Beats.title + 0.06, lasts: 0.5) * 0.09 +
        during(t, Beats.charge, Beats.feathers) *
            (t < Beats.ends ? sin(t * 40) * 0.03 : 0);
    // Slow air in the hands of who holds the camera, but never in the pause.
    final still =
        1 -
        during(t, Beats.cutscene + 1, Beats.chicken - 0.2) *
            (1 - during(t, Beats.mounts, Beats.title));
    final slow = 0.05 * still;
    shot = Shot(
      eye: Spot(
        x: at.eye.x + sin(life * 0.31) * slow * 2 - lean * 6,
        y: at.eye.y + knock + sin(life * 0.43) * slow,
        z: at.eye.z - lean * 12 - nears,
      ),
      look: Spot(x: at.look.x, y: at.look.y + knock * 0.6, z: at.look.z),
      wide: at.wide,
      high: at.high,
      roll: knock * 0.12,
    );
  }

  /// How far the black bars are in.
  static double barsAt(double t) =>
      during(t, Beats.cutscene - 0.1, Beats.cutscene + 0.6, _soft) *
      (1 - during(t, Beats.feathers + 0.35, Beats.ends - 0.35));

  static double _mix(double from, double to, double t) =>
      from + (to - from) * t;

  /// Eyes shut for a moment, now and then.
  static double _blink(double life, double offset) {
    final time = (life + offset) % 3.7;
    return time > 0.16 ? 1 : 0.1 + 0.9 * (time / 0.08 - 1).abs();
  }

  /// How much light falls on the front of the chicken. Until the camera is
  /// close it is only a shape before the light.
  double get reveal => _reveal;
  double _reveal = 1;

  // What to draw where.

  Iterable<(Joint, Place)> get behindGate sync* {
    if (chickenAt.z < -2) yield (chicken.whole, chickenAt.place);
    if (pipAt.z < -2) yield (pip.whole, pipAt.place);
  }

  Iterable<(Joint, Place)> get inFront sync* {
    yield (_lantern, Place.origin);
    yield (_crates, Place.origin);
    yield (_posts, Place.origin);
    yield (_cartBack, Place.origin);
    yield (_tower, Place.origin);
    yield (_emeraldBits, Place.origin);
    yield (_hearts, Place.origin);
    yield (_puffs, Place.origin);
    yield (player.whole, playerAt.place);
    yield (mum.whole, mumAt.place);
    if (pipAt.z >= -2) yield (pip.whole, pipAt.place);
    if (chickenAt.z >= -2) yield (chicken.whole, chickenAt.place);
  }

  Joint get rail => _rail;

  /// The title, which stands before the gate and behind who it is about.
  (Joint, Place) get title =>
      (_title, Place.at(-0.52, 2.78, 0.5, wide: 1.16, high: 1.16, deep: 1.16));

  /// How white it is behind the feathers when one time through goes over into
  /// the next.
  static double whiteAt(double t, double life) {
    if (_opens(t, life)) return 0;
    return t > Beats.ends / 2
        ? during(t, Beats.ends - 0.5, Beats.ends - 0.12, _soft)
        : 1 - during(t, 0.04, 0.34, _soft);
  }

  /// Whether this is the first beginning, which nothing went before.
  static bool _opens(double t, double life) =>
      t < Beats.ends / 2 && life <= t + 0.001;

  Joint get feathers => _feathersAll;
  late final Joint _feathersAll = Joint(joints: _feathers);

  /// Who stands on the floor, and how large they are there.
  Iterable<(Spot, double)> get standing sync* {
    yield (Spot(x: playerAt.x, y: playerAt.y, z: playerAt.z), 0.42);
    yield (Spot(x: pipAt.x, y: pipAt.y, z: pipAt.z), 0.34);
    yield (Spot(x: mumAt.x, y: mumAt.y, z: mumAt.z), 0.42);
    yield (Spot(x: chickenAt.x, y: chickenAt.y, z: chickenAt.z), 0.36);
    yield (Spot(x: _cartBack.x / 16, y: 0, z: _cartBack.z / 16), 0.75);
    yield (
      Spot(x: _crates.joints[0].x / 16, y: 0, z: _crates.joints[0].z / 16),
      0.8,
    );
    yield (
      Spot(x: _crates.joints[1].x / 16, y: 0, z: _crates.joints[1].z / 16),
      0.8,
    );
    if (_dirt.first.shown) {
      yield (Spot(x: _tower.x / 16, y: 0, z: _tower.z / 16), 0.7);
    }
  }
}
