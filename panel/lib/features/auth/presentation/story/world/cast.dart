import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/pixels.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Box;

/// The eyes, brows and mouth on the front of a head. They tell what somebody
/// feels, so they can do more than the rest of the head.
class Face {
  Face(
    Pixels pixels, {
    required this.front,
    required this.eyes,
    required this.apart,
    required this.mouthAt,
    this.white = 2.4,
    this.high = 2.8,
    bool brows = true,
    String iris = "dark",
  }) {
    final light = pixels.all("white");
    final dark = pixels.all("dark");
    for (final side in const [-1.0, 1.0]) {
      _whites.add(
        Box(
          side * apart,
          eyes,
          front + 0.1,
          white,
          high,
          0.2,
          light,
          shines: 0.25,
        ),
      );
      _pupils.add(
        Box(side * apart, eyes, front + 0.2, 1.5, 1.9, 0.2, pixels.all(iris)),
      );
      _gleams.add(
        Box(
          side * apart,
          eyes,
          front + 0.3,
          0.55,
          0.6,
          0.2,
          light,
          shines: 0.8,
        ),
      );
      if (brows) {
        _brows.add(
          Box(
            side * apart,
            eyes + high + 0.3,
            front + 0.3,
            white + 0.4,
            0.7,
            0.4,
            dark,
          ),
        );
      }
    }
    _mouth = Box(0, mouthAt, front + 0.1, 2.6, 0.7, 0.2, dark);
    _tooth = Box(0.8, mouthAt, front + 0.2, 0.9, 0.8, 0.2, light)
      ..shown = false;
  }

  final double front;
  final double eyes;
  final double apart;
  final double mouthAt;
  final double white;
  final double high;
  final _whites = <Box>[];
  final _pupils = <Box>[];
  final _gleams = <Box>[];
  final _brows = <Box>[];
  late final Box _mouth;
  late final Box _tooth;

  List<Box> get boxes => [
    ..._whites,
    ..._pupils,
    ..._gleams,
    ..._brows,
    _mouth,
    _tooth,
  ];

  /// Looks at the [side] and [up], each from -1 to 1, with the eyes that far
  /// [open]. Wide open eyes have small pupils.
  void look(
    double side,
    double up, {
    double open = 1,
    double brow = 0,
    double angry = 0,
  }) {
    final wide = max(0.0, open - 1);
    for (var i = 0; i < 2; i++) {
      final middle = (i == 0 ? -1 : 1) * apart;
      final whole = high * open;
      _whites[i]
        ..high = max(0.25, whole)
        ..y = eyes + (high - whole) * 0.4;
      final size = 1 - wide * 0.55;
      final pupil = min(1.9 * size, whole);
      _pupils[i]
        ..shown = open > 0.2
        ..wide = 1.5 * size
        ..high = pupil
        ..x = middle + side * (white - 1.5 * size) / 2
        ..y = _whites[i].y + (whole - pupil) * (0.5 + up * 0.5);
      _gleams[i]
        ..shown = open > 0.55
        ..x = _pupils[i].x + 0.3
        ..y = _pupils[i].y + pupil * 0.6;
      if (_brows.length > i) {
        _brows[i]
          ..y = eyes + high * max(1, open) + 0.35 + brow
          ..tilt = (i == 0 ? -1 : 1) * angry;
      }
    }
  }

  void mouth(
    double wide,
    double high, {
    bool tooth = false,
    double side = 0,
    double up = 0,
  }) {
    _mouth
      ..wide = wide
      ..high = high
      ..x = side
      ..y = mouthAt - high / 2 + 0.35 + up;
    _tooth
      ..shown = tooth && high > 0.9
      ..x = side + wide * 0.22
      ..y = _mouth.y + high - 0.8;
  }
}

/// Somebody with a head, two arms and two legs. The feet are at zero.
abstract class Somebody {
  Joint get body;
  Joint get head;
  Joint get leftArm;
  Joint get rightArm;
  Joint get leftLeg;
  Joint get rightLeg;
  Face get face;

  /// The whole figure, which stands on its feet.
  late final Joint whole = Joint(joints: [leftLeg, rightLeg, body]);

  /// Walks: the legs swing, [far] being how many steps it went.
  void walk(double far, {double swing = 0.6}) {
    final by = sin(far * pi) * swing;
    leftLeg.nod = by;
    rightLeg.nod = -by;
    whole.y = cos(far * pi).abs() * 0.7 * min(1, swing * 1.4);
  }
}

class Player extends Somebody {
  Player(Pixels pixels) {
    face = Face(pixels, front: 4.5, eyes: 2.9, apart: 2.3, mouthAt: 1.3);
    final shirt = pixels.all("shirt");
    Joint arm(double side) => Joint(
      x: side * 5.4,
      y: 8.2,
      boxes: [
        Box(0, -4.4, 0, 3.4, 5.4, 4, shirt),
        Box(0, -7.6, 0, 3, 3.2, 3.6, pixels.all("skin")),
      ],
      joints: [if (side > 0) pick],
    );
    pick = Joint(
      y: -6.6,
      z: 1,
      boxes: [
        Box(0, -0.8, 5.5, 1.6, 1.6, 16, pixels.all("log")),
        Box(0, -5, 13, 2, 10, 2.4, pixels.all("steel"), shines: 0.2),
        Box(0, -7, 11.8, 1.8, 3, 2, pixels.all("steel"), shines: 0.2),
        Box(0, 4, 11.8, 1.8, 3, 2, pixels.all("steel"), shines: 0.2),
      ],
    );
    leftArm = arm(-1);
    rightArm = arm(1);
    Joint leg(double side) => Joint(
      x: side * 2.1,
      y: 6.6,
      boxes: [
        Box(0, -4, 0, 3.8, 4.4, 4, pixels.all("trousers")),
        Box(0, -6.6, 0.5, 4.4, 3, 5.6, pixels.all("boots")),
      ],
    );
    leftLeg = leg(-1);
    rightLeg = leg(1);
    head = Joint(
      y: 9,
      boxes: [
        Box(0, 0, 0, 10, 9, 9, pixels.of("player"), stuck: face.boxes),
        Box(0, 7.4, 0, 11, 3.6, 10, pixels.all("helmet")),
        Box(0, 6.8, 1, 12, 1, 12.4, pixels.all("helmet rim")),
        Box(0, 8, 5.4, 3.2, 2.8, 1.4, pixels.all("iron")),
        Box(0, 8.4, 6.2, 2.2, 2, 0.6, pixels.all("glass"), shines: 1),
      ],
    );
    body = Joint(
      y: 6.4,
      boxes: [
        Box(
          0,
          0,
          0,
          8,
          9,
          5,
          Skin(pixels["shirt front"], left: pixels["shirt"]),
        ),
      ],
      joints: [leftArm, rightArm, head],
    );
  }

  @override
  late final Joint body;
  @override
  late final Joint head;
  @override
  late final Joint leftArm;
  @override
  late final Joint rightArm;
  @override
  late final Joint leftLeg;
  @override
  late final Joint rightLeg;
  late final Joint pick;
  @override
  late final Face face;
}

class Pip extends Somebody {
  Pip(Pixels pixels) {
    face = Face(
      pixels,
      front: 4.5,
      eyes: 2.8,
      apart: 2.35,
      mouthAt: 1.3,
      white: 2.7,
      high: 3.1,
    );
    final green = pixels.all("green");
    Joint arm(double side) => Joint(
      x: side * 3.9,
      y: 4.4,
      boxes: [
        Box(0, -1.6, 0, 2.2, 2.4, 2.4, pixels.all("stripes")),
        Box(0, -4.6, 0, 2, 3, 2.2, green),
        for (final finger in const [-0.75, 0.75])
          Box(finger, -5.8, 0, 0.8, 1.4, 1.2, green),
      ],
    );
    leftArm = arm(-1);
    rightArm = arm(1);
    Joint leg(double side) => Joint(
      x: side * 1.5,
      y: 3,
      boxes: [
        Box(0, -1.4, 0, 2.6, 1.8, 2.8, pixels.all("shorts")),
        Box(0, -3, 0.2, 2.4, 1.8, 3, green),
      ],
    );
    leftLeg = leg(-1);
    rightLeg = leg(1);
    head = Joint(
      y: 5.2,
      boxes: [
        Box(0, 0, 0, 10, 9, 9, pixels.of("pip"), stuck: face.boxes),
        // One stubborn lock.
        Box(0.4, 9, 0.6, 1.4, 1.6, 1.4, pixels.all("bag pocket")),
        Box(1.2, 10.2, 0.6, 1.4, 1.2, 1.4, pixels.all("bag pocket")),
      ],
    );
    body = Joint(
      y: 2.8,
      boxes: [
        Box(0, 0, 0, 5.6, 5.4, 3.6, pixels.all("stripes")),
        // A bag for the first day.
        Box(0, 0, -3.2, 5.2, 5, 3, pixels.all("bag")),
        Box(0, 0.6, -5, 3.6, 2.4, 0.9, pixels.all("bag pocket")),
      ],
      joints: [leftArm, rightArm, head],
    );
  }

  @override
  late final Joint body;
  @override
  late final Joint head;
  @override
  late final Joint leftArm;
  @override
  late final Joint rightArm;
  @override
  late final Joint leftLeg;
  @override
  late final Joint rightLeg;
  @override
  late final Face face;
}

class Mum extends Somebody {
  Mum(Pixels pixels) {
    face = Face(
      pixels,
      front: 4.5,
      eyes: 3.4,
      apart: 2.3,
      mouthAt: 1.6,
      white: 2.5,
    );
    final green = pixels.all("green");
    final dress = pixels.all("dress");
    Joint arm(double side) => Joint(
      x: side * 5,
      y: 10,
      boxes: [
        Box(0, -4, 0, 2.8, 4.8, 3.2, dress),
        Box(0, -8.6, 0, 2.4, 4.6, 2.8, green),
      ],
    );
    leftArm = arm(-1);
    rightArm = arm(1);
    Joint leg(double side) =>
        Joint(x: side * 1.9, y: 5, boxes: [Box(0, -5, 0, 3, 5.4, 3.2, green)]);
    leftLeg = leg(-1);
    rightLeg = leg(1);
    final pearl = pixels.all("white");
    head = Joint(
      y: 11.4,
      boxes: [
        Box(0, 0, 0, 10, 10, 9, pixels.of("mum"), stuck: face.boxes),
        Box(0, 9.6, -1.4, 6, 4.6, 5.6, pixels.all("mum back")),
        for (var i = 0; i < 5; i++)
          Box(
            (i - 2) * 1.5,
            -0.9 - (2 - (i - 2).abs()) * 0.4,
            3.4,
            1.2,
            1.2,
            1.2,
            pearl,
          ),
      ],
    );
    body = Joint(
      y: 4.6,
      boxes: [
        Box(0, 5, 0, 7.4, 6.4, 4.6, dress),
        Box(0, 0, 0, 9, 5.2, 6, dress),
        Box(0, 0.6, 3.1, 6.2, 9.4, 0.5, pixels.all("apron")),
      ],
      joints: [leftArm, rightArm, head],
    );
  }

  @override
  late final Joint body;
  @override
  late final Joint head;
  @override
  late final Joint leftArm;
  @override
  late final Joint rightArm;
  @override
  late final Joint leftLeg;
  @override
  late final Joint rightLeg;
  @override
  late final Face face;
}

class Chicken {
  Chicken(Pixels pixels) {
    final white = pixels.all("chicken");
    final claw = pixels.all("claw");
    Joint wing(double side) => Joint(
      x: side * 4.2,
      y: 5.6,
      boxes: [Box(side * 0.6, -4.6, 0, 1.3, 5, 7, pixels.all("wing"))],
    );
    leftWing = wing(-1);
    rightWing = wing(1);
    Joint leg(double side) => Joint(
      x: side * 2,
      y: 4.4,
      boxes: [
        Box(0, -4.2, 0, 1, 4.6, 1, claw),
        Box(0, -4.4, 1, 2.6, 0.8, 3, claw),
      ],
    );
    leftLeg = leg(-1);
    rightLeg = leg(1);
    final dark = pixels.all("dark");
    final light = pixels.all("white");
    // Its eyes are on the sides as well as a bit in front.
    head = Joint(
      y: 6,
      z: 4.4,
      boxes: [
        Box(
          0,
          0,
          0,
          5,
          7,
          4.4,
          white,
          stuck: [
            for (final side in const [-1.0, 1.0]) ...[
              Box(side * 1.75, 4, 2.3, 1.1, 1.4, 0.2, dark),
              Box(side * 1.95, 4.8, 2.4, 0.45, 0.5, 0.2, light, shines: 1),
              Box(side * 2.6, 4, 1.1, 0.2, 1.4, 1.4, dark),
            ],
          ],
        ),
        Box(0, 2.2, 3.2, 3, 1.8, 2.4, pixels.all("beak")),
        Box(0, 0.4, 2.6, 1.4, 2, 1.2, pixels.all("wattle")),
        Box(0, 7, 0.4, 1.4, 1.4, 3, pixels.all("wattle")),
      ],
    );
    body = Joint(
      y: 4,
      boxes: [
        Box(0, 0, 0, 7.4, 6.6, 9, white),
        Box(0, 3.6, -5, 5, 4, 2, white),
      ],
      joints: [leftWing, rightWing, head],
    );
    whole = Joint(joints: [leftLeg, rightLeg, body]);
  }

  late final Joint body;
  late final Joint head;
  late final Joint leftWing;
  late final Joint rightWing;
  late final Joint leftLeg;
  late final Joint rightLeg;
  late final Joint whole;
}
