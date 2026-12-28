part of "../story.dart";

/// Toby, who is in bed on time. He sleeps in his pyjamas.
Actor sleeper(Pixels pixels) => _grown(pixels, "toby");

/// Nora, who has only one more block to put away.
class Sorter {
  Sorter(Pixels pixels) {
    dirt = Joint(
      y: -11,
      z: 3,
      boxes: [Box(0, -4, 0, 8, 8, 8, pixels.all("dirt"))],
    );
    // What a snowball leaves behind, and what she would never let go of.
    snow = Box(0, 2, 4.5, 4, 3, 1, pixels.all("snow"));
    actor = _grown(pixels, "nora", inHand: dirt, onHead: [snow]);
  }

  late final Actor actor;
  late final Joint dirt;
  late final Box snow;
}

/// A bed of two blocks long, with its pillow to the left.
class Bed extends Thing {
  factory Bed(Pixels pixels) {
    final blanket = Box(4, 9, 0, 22, 4, 15, pixels.all("blanket"));
    final wood = pixels.all("oak planks");
    return Bed._(
      Joint(
        joints: [
          Joint(
            turn: pi / 2,
            boxes: [
              Box(
                0,
                3,
                0,
                16,
                6,
                32,
                Skin(
                  pixels["bed end"],
                  left: pixels["bed side"],
                  top: pixels["bed top"],
                ),
              ),
              for (final x in const [-6.5, 6.5])
                for (final z in const [-14.5, 14.5])
                  Box(x, 0, z, 3, 3, 3, wood),
            ],
          ),
        ],
        boxes: [blanket],
      ),
      blanket,
    );
  }

  Bed._(super.whole, this._blanket) : super(round: 0);

  final Box _blanket;

  /// Pulls the blanket over who is in there, up to the chin at one.
  void cover(double much) {
    _blanket
      ..shown = much > 0
      ..wide = (22 * much).roundToDouble()
      ..x = 15 - (22 * much).roundToDouble() / 2;
  }
}

/// A chest with a lid that opens.
class Chest extends Thing {
  factory Chest(Pixels pixels) {
    final wood = Skin(pixels["chest"], top: pixels["chest inside"]);
    final lid = Joint(
      y: 10,
      z: -7,
      boxes: [
        Box(
          0,
          0,
          7,
          14,
          5,
          14,
          Skin(
            pixels["chest lid"],
            top: pixels["chest top"],
            bottom: pixels["chest inside"],
          ),
        ),
        Box(0, -2, 14.5, 2, 4, 1, pixels.all("latch")),
      ],
    );
    return Chest._(
      Joint(boxes: [Box(0, 0, 0, 14, 10, 14, wood)], joints: [lid]),
      lid,
    );
  }

  Chest._(super.whole, this._lid) : super(round: 0.55);

  final Joint _lid;

  void open(double much) => _lid.nod = -1.35 * much;
}

/// What comes for who does not sleep: flat, blue, and not very bright.
class Swooper extends Thing {
  factory Swooper(Pixels pixels) {
    final skin = Skin(
      pixels["dusk"],
      top: pixels["dusk"],
      bottom: pixels["dusk pale"],
    );
    final eyes = [
      for (final side in const [-2.0, 2.0])
        Box(side, 1, 2.52, 2, 1, 0.02, pixels.all("eye green"), shines: 1),
    ];
    Joint wing(double side) => Joint(
      x: side * 3,
      y: 2,
      boxes: [Box(side * 3.5, -1, 0, 7, 2, 9, skin)],
      joints: [
        Joint(x: side * 7, boxes: [Box(side * 4, -1, 0, 8, 1, 9, skin)]),
      ],
    );
    final wings = [wing(-1), wing(1)];
    final tail = Joint(
      z: -5,
      y: 1,
      boxes: [Box(0, 0, -3, 3, 2, 6, skin)],
      joints: [
        Joint(z: -6, boxes: [Box(0, 0, -3, 1, 1, 6, skin)]),
      ],
    );
    return Swooper._(
      Joint(
        boxes: [Box(0, 0, 0, 5, 3, 10, skin)],
        joints: [
          ...wings,
          tail,
          Joint(z: 5, boxes: [Box(0, -0.5, 2.5, 7, 3, 5, skin, stuck: eyes)]),
        ],
      ),
      wings,
      tail,
      eyes,
    );
  }

  Swooper._(super.whole, this._wings, this._tail, this._eyes)
    : super(round: 0.5);

  final List<Joint> _wings;
  final Joint _tail;
  final List<Box> _eyes;

  /// Flies on with slow beats of its wings, or holds them still.
  void beat(double life, {double much = 1}) {
    final by = sin(life * 5) * 0.4 * much;
    for (final (i, wing) in _wings.indexed) {
      final side = i == 0 ? -1.0 : 1.0;
      wing
        ..roll = side * by
        ..joints.first.roll = side * by * 1.2;
    }
    _tail.nod = sin(life * 5 - 1) * 0.2 * much;
  }

  /// Opens its eyes wide, up to one.
  void stare(double much) {
    for (final eye in _eyes) {
      eye.high = 1 + much.roundToDouble();
    }
  }
}
