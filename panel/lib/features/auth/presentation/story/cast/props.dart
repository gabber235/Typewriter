part of "../story.dart";

/// A block that is not part of the ground, so somebody can stand behind it.
Thing looseBlock(Pixels pixels, String name, {double shines = 0}) => Thing(
  Joint(
    boxes: [
      Box(
        0,
        0,
        0,
        16,
        16,
        16,
        Skin(
          pixels[name],
          top: pixels.maybe("$name top"),
          bottom: pixels.maybe("$name bottom"),
        ),
        shines: shines,
      ),
    ],
  ),
  round: 0.72,
);

/// A lantern with a flame that never holds still.
class Lantern extends Thing {
  factory Lantern(Pixels pixels) {
    final flames = [
      for (var flame = 0; flame < _flames; flame++)
        Skin(pixels["lantern $flame"], top: pixels["lantern top"]),
    ];
    final glass = Box(0, 0, 0, 6, 7, 6, flames.first, shines: 1);
    return Lantern._(
      Joint(
        boxes: [
          glass,
          Box(0, 7, 0, 4, 2, 4, pixels.all("lantern top"), shines: 0.3),
        ],
      ),
      glass,
      flames,
    );
  }

  Lantern._(super.body, this._glass, this._skins) : super(round: 0.3);

  final Box _glass;
  final List<Skin> _skins;

  /// Shows the flame as it is after that many seconds.
  void burn(double life) => _glass.skin =
      _skins[(_dice((life * 5).floor(), 0, 230) * _flames).floor()];
}

/// A cart of twenty by sixteen pixels. It goes along its own z.
Thing minecart(Pixels pixels) {
  final iron = Skin(pixels["cart"], top: pixels["cart rim"]);
  return Thing(
    Joint(
      boxes: [
        Box(0, 2, 0, 12, 2, 16, pixels.all("cart top")),
        for (final side in const [-1.0, 1.0]) ...[
          Box(side * 7, 2, 0, 2, 10, 20, iron),
          Box(0, 2, side * 9, 12, 10, 2, iron),
        ],
      ],
    ),
    round: 0.7,
  );
}

/// Small pieces that come from one place, such as dust, splinters or drops.
class Burst extends Thing {
  factory Burst(
    Pixels pixels,
    String name, {
    int count = 12,
    double shines = 0,
  }) => Burst._([
    for (var i = 0; i < count; i++)
      Joint(boxes: [Box(0, -1, 0, 2, 2, 2, pixels.all(name), shines: shines)]),
  ]);

  Burst._(this._pieces) : super(Joint(joints: _pieces), round: 0) {
    shown = false;
  }

  final List<Joint> _pieces;

  void rest() => shown = false;

  /// Whether anything of it is there, that long after it began.
  bool _begins(double time, double lasts, Spot from) {
    if (time < 0 || time > lasts) return false;
    shown = true;
    x = from.x;
    y = from.y;
    z = from.z;
    return true;
  }

  /// Which way a piece goes. They go to all sides, and none like the next.
  static double _way(int i) => i * 2.4;

  static void _size(Joint piece, double side) => piece.boxes.first
    ..wide = side
    ..high = side
    ..deep = side;

  /// Throws them [up] at [since]. They fall on the [floor] and lie there until
  /// they go one by one, or go under in it when that is [water].
  void fly(
    double at,
    double since,
    Spot from, {
    required double up,
    double floor = 0,
    bool water = false,
  }) {
    final time = at - since;
    const lasts = 1.4;
    if (!_begins(time, lasts, from)) return;
    for (final (i, piece) in _pieces.indexed) {
      final speed = up + (i * 7 % 5) * 0.5;
      final low = floor - from.y + 0.06;
      // When it is down again: where up t - 8 t t gets to the floor.
      final lands = (speed + sqrt(max(0, speed * speed - 32 * low))) / 16;
      final flown = min(time, lands);
      final far = flown * (0.7 + (i * 3 % 4) * 0.3);
      final down = time >= lands;
      piece
        ..shown = down
            ? !water && time < lasts - 0.4 * _dice(i, 1, 231)
            : time < lasts
        ..x = cos(_way(i)) * far * 16
        ..y = (down ? low : speed * time - 8 * time * time) * 16
        ..z = sin(_way(i)) * far * 16
        ..turn = flown * (5 + i);
      _size(piece, i % 3 == 0 || time > 0.7 ? 1 : 2);
    }
  }

  /// Dust that something heavy drives out over the floor. It stays low, and
  /// lies there for a moment. There is none in the [gap] around the middle.
  void puff(double at, double since, Spot from, {double gap = 0}) {
    final time = at - since;
    const lasts = 0.95;
    if (!_begins(time, lasts, from)) return;
    for (final (i, piece) in _pieces.indexed) {
      final goes = _out.transform(min(1, time / 0.5));
      final far = goes * (0.25 + (i * 5 % 4) * 0.13);
      final side = i.isEven ? 1.0 : -1.0;
      final hops = 0.05 + (i * 3 % 5) * 0.03;
      piece
        ..shown = time < lasts - 0.35 * _dice(i, 2, 231)
        ..x = side * (gap + cos(_way(i)).abs() * far) * 16
        ..y = (0.07 + sin(min(1, time / 0.34) * pi) * hops) * 16
        ..z = sin(_way(i)) * (gap == 0 ? far : far.abs()) * 16
        ..turn = _way(i);
      _size(piece, i % 3 == 0 || time > 0.5 ? 1 : 2);
    }
  }

  /// Sparks that rise from all over something that is [wide] and [tall].
  void rise(
    double at,
    double since,
    Spot from, {
    double wide = 0,
    double tall = 0,
  }) {
    final time = at - since;
    const lasts = 0.8;
    if (!_begins(time, lasts, from)) return;
    for (final (i, piece) in _pieces.indexed) {
      final far = wide + _out.transform(time / lasts) * 0.35;
      piece
        ..shown = time < lasts * (0.6 + 0.4 * _dice(i, 3, 231))
        ..x = cos(_way(i)) * far * 16
        ..y =
            (0.1 + time * (0.3 + (i * 3 % 5) * 0.14) + tall * (i * 5 % 7) / 6) *
            16
        ..z = sin(_way(i)) * far * 16
        ..turn = 0;
      _size(piece, time < lasts * (0.45 + (i % 4) * 0.13) ? 2 : 1);
    }
  }
}

/// A line between two places, in pieces that go before and behind what is
/// there.
class Cord extends Thing {
  factory Cord(Pixels pixels) => Cord._([
    for (var i = 0; i < 26; i++)
      Joint(boxes: [Box(0, 0, 0, 0.45, 1, 0.45, pixels.all("cord"))]),
  ]);

  Cord._(this._pieces) : super(Joint(joints: _pieces), round: 0);

  final List<Joint> _pieces;

  /// Hangs it between two places. It is as [slack] as it is longer than the way
  /// between them, and hangs through by that much in its middle.
  void hang(Spot from, Spot to, {double slack = 0}) {
    Spot at(int i) {
      final t = i / _pieces.length;
      final spot = mixed(from, to, t);
      return Spot(x: spot.x, y: spot.y - 4 * slack * t * (1 - t), z: spot.z);
    }

    for (final (i, piece) in _pieces.indexed) {
      final a = at(i);
      final b = at(i + 1);
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final dz = b.z - a.z;
      final long = sqrt(dx * dx + dy * dy + dz * dz);
      piece
        ..x = a.x * 16
        ..y = a.y * 16
        ..z = a.z * 16
        ..turn = atan2(dx, dz)
        ..nod = long == 0 ? 0 : acos(dy / long)
        ..boxes.first.high = min(16, long * 16 + 0.1);
    }
  }
}

/// Small hearts that rise from somebody who is glad.
class Hearts extends Thing {
  factory Hearts(Pixels pixels) => Hearts._([
    for (var i = 0; i < 3; i++)
      Joint(
        boxes: [
          Box(0, 0, 0, 7, 6, 1, pixels.all("heart"), item: true, shines: 0.7),
        ],
      ),
  ]);

  Hearts._(this._hearts) : super(Joint(joints: _hearts), round: 0);

  final List<Joint> _hearts;

  void rise(double at, double since, Spot from) {
    stand(from);
    shown = true;
    for (final (i, heart) in _hearts.indexed) {
      final time = at - since - i * 0.34;
      heart
        ..shown = time > 0 && time < 1.3
        ..x = (i - 1) * 6
        ..y = time * 10;
    }
  }
}

/// Something that grows on two planes that cross, such as reeds or a flower.
Thing plant(Pixels pixels, String name, {int high = 1, double turn = 0}) =>
    Thing(
      Joint(
        boxes: const [],
        joints: [
          for (final side in const [pi / 4, -pi / 4])
            Joint(
              turn: turn + side,
              boxes: [
                for (var up = 0; up < high; up++)
                  Box(0, up * 16, 0, 16, 16, 0, pixels.all(name), item: true),
              ],
            ),
        ],
      ),
      round: 0,
    );
