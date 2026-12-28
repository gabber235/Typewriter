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
        Skin(pixels[name], top: pixels.maybe("$name top")),
        shines: shines,
      ),
    ],
  ),
  round: 0.72,
);

Thing lantern(Pixels pixels) => Thing(
  Joint(
    boxes: [
      Box(
        0,
        0,
        0,
        6,
        7,
        6,
        Skin(pixels["lantern"], top: pixels["lantern top"]),
        shines: 1,
      ),
      Box(0, 7, 0, 4, 2, 4, pixels.all("lantern top"), shines: 0.3),
    ],
  ),
  round: 0.3,
);

/// A cart of twenty by sixteen pixels. It goes along its own z.
Thing minecart(Pixels pixels) {
  final iron = Skin(pixels["cart"], top: pixels["cart top"]);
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

/// Small pieces that fly away from one place, such as dust or splinters.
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

  Burst._(this._pieces) : super(Joint(joints: _pieces), round: 0);

  final List<Joint> _pieces;

  void rest() => shown = false;

  /// Shows the pieces that far after they flew off at [since], [wide] apart at
  /// first. They rise as dust, or are thrown [up] and fall on the
  /// [floor]. They can begin from all over something that is [tall].
  void fly(
    double at,
    double since,
    Spot from, {
    double wide = 0,
    double up = 0,
    double floor = 0,
    double tall = 0,
  }) {
    final time = at - since;
    final lasts = up > 0 ? 1.1 : 0.7;
    if (time < 0 || time > lasts) return;
    shown = true;
    x = from.x;
    y = from.y;
    z = from.z;
    for (final (i, piece) in _pieces.indexed) {
      final around = i / _pieces.length * 2 * pi;
      final far = up > 0
          ? time * (0.7 + (i * 3 % 4) * 0.3)
          : _out.transform(time / lasts) * (0.35 + (i * 5 % 4) * 0.12);
      final high = up > 0
          ? (up + (i * 7 % 5) * 0.5) * time - 8 * time * time
          : 0.1 + time * (0.3 + (i * 3 % 5) * 0.14) + tall * (i * 5 % 7) / 6;
      piece
        ..x = cos(around) * (wide + far) * 16
        ..y = max(floor - from.y + 0.06, high) * 16
        ..z = sin(around).abs() * far * 16
        ..turn = up > 0 ? time * (5 + i) : 0;
      // Smaller in one step, since there are no halves of a pixel.
      final side = time < lasts * (0.45 + (i % 4) * 0.13) ? 2.0 : 1.0;
      piece.boxes.first
        ..wide = side
        ..high = side
        ..deep = side;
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
Thing plant(Pixels pixels, String name, {int high = 1}) => Thing(
  Joint(
    boxes: const [],
    joints: [
      for (final turn in const [pi / 4, -pi / 4])
        Joint(
          turn: turn,
          boxes: [
            for (var up = 0; up < high; up++)
              Box(0, up * 16, 0, 16, 16, 1, pixels.all(name), item: true),
          ],
        ),
    ],
  ),
  round: 0,
);
