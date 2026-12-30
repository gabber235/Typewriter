part of "../story.dart";

/// How something is pushed over: how far, in radians, and to where. Its length
/// is how far.
typedef ReedLean = ({double x, double z});

/// One reed. It stands on its own, so it never goes through another one, and it
/// bends in parts from its root. The first [green] is the darkest of three.
class Reed extends Thing {
  factory Reed(
    Pixels pixels,
    Spot root, {
    int high = 3,
    int kind = 0,
    int green = 0,
  }) {
    final whole = pixels.kind("reed", green)!;
    // The picture has three of them next to each other.
    final (from, wide, stem) = const [
      (0.0, 4.0, 2.0),
      (5.0, 6.0, 2.5),
      (11.0, 5.0, 3.0),
    ][kind % 3];
    return Reed._(
      root,
      [
        for (final (start, long, _) in _partsOf(high))
          Joint(
            joints: [
              Joint(
                boxes: [
                  Box(
                    wide / 2 - stem,
                    0,
                    0,
                    wide,
                    long,
                    0,
                    Skin(
                      Rect.fromLTWH(
                        whole.left + from,
                        whole.bottom - start - long,
                        wide,
                        long,
                      ),
                    ),
                    item: true,
                  ),
                ],
              ),
            ],
          ),
      ],
      high: high,
      own: 0.6 + (kind * 0.618 % 1 - 0.5) * 0.7 + (kind.isEven ? 0 : pi / 2),
    );
  }

  Reed._(this.root, this._parts, {required this.high, required this.own})
    : super(Joint(joints: _parts), round: 0);

  final Spot root;
  final int high;

  /// Which way its picture looks.
  final double own;
  final List<Joint> _parts;

  /// Where each part starts, how long it is, and how much of the bend it has.
  /// It bends the most near its root.
  static List<(double, double, double)> _partsOf(int high) => [
    (0, 8, 0.36),
    (8, 8, 0.68),
    for (var up = 1; up < high; up++) (up * 16, 16, 0.82 + up * 0.1),
  ];

  /// Bends it. What [lean] tells for a part higher up comes a bit later there.
  void bend(ReedLean Function(double late) lean, {double sinks = 0}) {
    stand(root);
    shown = sinks < 1;
    whole.high = 1 - sinks;
    var (x, y, z) = (0.0, 0.0, 0.0);
    for (final (i, (start, long, share)) in _partsOf(high).indexed) {
      final to = lean(start / 16 * 0.05);
      final far = sqrt(to.x * to.x + to.z * to.z);
      final way = far == 0 ? 0.0 : atan2(to.x, to.z);
      final over = min(1.5, far * share);
      _parts[i]
        ..x = x
        ..y = y
        ..z = z
        ..turn = way
        ..nod = over
        ..joints.first.turn = own - way;
      x += sin(way) * sin(over) * long;
      y += cos(over) * long;
      z += cos(way) * sin(over) * long;
    }
  }
}

/// How far reeds lean while something goes through them. Each is pushed aside by
/// what comes near, and swings back once it is past.
class ReedsPushed {
  ReedsPushed(
    this._reeds, {
    required this.from,
    required double until,
    required double parted,
    required ({Spot at, Spot to}) Function(double time) through,
  }) {
    const steps = 4;
    const step = 1 / _perSecond / steps;
    final count = ((until - from) * _perSecond).ceil();
    final speeds = [for (final _ in _reeds) Float64List(2)];
    final leans = [for (final _ in _reeds) Float64List(2)];
    final ways = [
      for (var frame = 0; frame < count; frame++)
        through(from + frame / _perSecond),
    ];
    final way = through(parted);
    final sides = [
      for (final reed in _reeds) _sideOf(reed.root, way.at, way.to),
    ];
    for (final now in ways) {
      for (final (i, reed) in _reeds.indexed) {
        final push = _pushOn(reed.root, sides[i], now.at, now.to);
        final hard = push.hard;
        // What holds it aside is stiff. On its own it swings.
        final pull = _mix(46, 240, hard);
        final hold = _mix(6.4, 27, hard);
        final (lean, speed) = (leans[i], speeds[i]);
        for (var part = 0; part < steps; part++) {
          for (var axis = 0; axis < 2; axis++) {
            final to = axis == 0 ? push.lean.x : push.lean.z;
            speed[axis] +=
                ((to - lean[axis]) * pull - speed[axis] * hold) * step;
            lean[axis] += speed[axis] * step;
          }
        }
        _frames.add((x: lean[0], z: lean[1]));
      }
    }
  }

  static const _perSecond = 60;

  /// How wide what goes through pushes them away.
  static const _reach = 1.25;
  static const _most = 1.35;

  final List<Reed> _reeds;
  final double from;
  final _frames = <ReedLean>[];

  /// The side a reed goes to, which is where it stands beside the way through.
  /// It never changes, or else it would swing right through what passes.
  static double _sideOf(Spot root, Spot at, Spot to) {
    final along = (root.x - at.x) / (to.x - at.x);
    return root.z < at.z + (to.z - at.z) * along ? -1 : 1;
  }

  static ({ReedLean lean, double hard}) _pushOn(
    Spot root,
    double side,
    Spot at,
    Spot to,
  ) {
    final (wx, wz) = (to.x - at.x, to.z - at.z);
    final long = sqrt(wx * wx + wz * wz);
    final along = long == 0
        ? 0.0
        : (((root.x - at.x) * wx + (root.z - at.z) * wz) / (long * long)).clamp(
            0.0,
            1.0,
          );
    final dx = root.x - at.x - wx * along;
    final dz = root.z - at.z - wz * along;
    final far = sqrt(dx * dx + dz * dz);
    if (far >= _reach) return (lean: (x: 0, z: 0), hard: 0);
    final near = 1 - far / _reach;
    final hard = near * near * (3 - 2 * near);
    final (sx, sz) = far > 0.05
        ? (dx / far * 0.6, side * max(0.8, dz.abs() / far))
        : (0.0, side);
    final (fx, fz) = long == 0 ? (0.0, 0.0) : (wx / long, wz / long);
    final (lx, lz) = (sx + fx * 0.35, sz + fz * 0.35);
    final size = sqrt(lx * lx + lz * lz);
    final much = _most * min(1, hard * 2) / max(size, 0.2);
    return (lean: (x: lx * much, z: lz * much), hard: min(1, hard * 2));
  }

  /// How far a reed leans at a moment.
  ReedLean of(int reed, double time) {
    final at = (time - from) * _perSecond;
    if (at <= 0) return (x: 0, z: 0);
    final last = _frames.length ~/ _reeds.length - 1;
    final frame = min(at, last.toDouble());
    final a = _frames[frame.floor() * _reeds.length + reed];
    final b = _frames[min(last, frame.floor() + 1) * _reeds.length + reed];
    final part = frame - frame.floor();
    return (x: _mix(a.x, b.x, part), z: _mix(a.z, b.z, part));
  }
}
