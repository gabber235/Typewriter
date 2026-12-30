part of "../story.dart";

/// Toby, who is in bed on time. He sleeps in his pyjamas.
Actor sleeper(Pixels pixels) => _grown(pixels, "toby");

/// Nora, who has only one more block to put away.
class Sorter {
  Sorter(Pixels pixels) {
    dirt = Joint(
      y: -10,
      z: 6,
      boxes: [Box(0, -4, 0, 8, 8, 8, pixels.small("dirt"))],
    );
    // What a snowball leaves behind on her hair, and what she would never let go of.
    final patch = pixels.all("snow patch");
    snow = [
      Box(0, 8, 0, 8, 1, 8, patch),
      Box(-1, 9, 0, 4, 1, 5, patch),
      Box(-2, 6, 4.3, 4, 2, 0.6, patch),
      Box(1.5, 7, 4.3, 3, 1, 0.6, patch),
    ];
    actor = _grown(pixels, "nora", inHand: dirt, onHead: snow);
  }

  late final Actor actor;
  late final Joint dirt;
  late final List<Box> snow;
}

/// A bed of two blocks long, with its pillow to the left. Who lies in it has the
/// head on the pillow and the feet at the other end.
class Bed extends Thing {
  factory Bed(Pixels pixels) {
    final cloth = pixels.all("blanket");
    final wood = pixels.all("oak planks");
    final mattress = Joint(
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
          for (final z in const [-14.5, 14.5]) Box(x, 0, z, 3, 3, 3, wood),
      ],
    );
    final blanket = Box(0, 9, 0, 24, 5, 17, cloth);
    final fold = Box(0, 9, 0.6, 0, 10, 13, cloth);
    return Bed._(
      Joint(boxes: [blanket, fold], joints: [mattress]),
      mattress,
      blanket,
      fold,
    );
  }

  Bed._(super.whole, this.mattress, this._blanket, this._fold)
    : super(round: 0);

  final Joint mattress;
  final Box _blanket;
  final Box _fold;

  /// Where the hem of the blanket is, in sixteenths of a block to the right of
  /// the middle: at a chin, at the hips of who sits, and folded at the feet.
  static const double chin = -8;
  static const double hips = 6.5;
  static const double feet = 12.5;

  double _hem = chin;

  /// How high who is in it lies, in sixteenths of a block.
  double get top => 9 * mattress.high;

  /// Goes down under who lands on it, wholly at one.
  void give(double much) => mattress.high = 1 - 0.18 * much;

  /// Pulls the blanket up to its [hem], and from a chin on that far [over] the
  /// face.
  void cover(double hem, {double over = 0}) {
    _hem = hem;
    _blanket
      ..y = top
      ..wide = 16.5 - hem
      ..x = (16.5 + hem) / 2;
    _fold
      ..shown = over > 0.1
      ..y = top
      ..wide = over
      ..x = chin - over / 2;
  }

  /// Lays somebody in it, on their back or [prone]. They sit [up] straight at
  /// one, with their legs still along the bed.
  void lay(Actor who, {double up = 0, bool prone = false}) {
    final side = prone ? -1.0 : 1.0;
    who
      ..stand(
        Spot(x: x + 1, y: y + (top + 2) / 16, z: z),
        turn: side * pi / 2,
      )
      ..floor = 9 / 16;
    who.whole.nod = -side * pi / 2;
    who.body.nod += side * up * pi / 2;
    // A head is thicker than a chest, and on its corner thicker still.
    final head = who.head;
    head.z =
        side *
        (4 * (cos(head.turn).abs() + sin(head.turn).abs()) - 2) *
        (1 - min(1, up));
  }

  /// Leaves of who lies in it only what the blanket does not cover.
  void tuck(Actor who) {
    // From the hips, which are there, to each end.
    const hip = 4.0;
    final under = max(0.0, hip - _hem);
    for (final leg in [who.leftLeg, who.rightLeg]) {
      final seen = (_hem - hip).clamp(0.0, 12.0);
      leg.shown = seen > 0;
      leg.boxes.first
        ..y = -seen
        ..high = seen;
    }
    who.body.boxes.first
      ..shown = under < 12
      ..y = under
      ..high = max(0, 12 - under);
    for (final arm in [who.leftArm, who.rightArm]) {
      // An arm that is lifted is not under it.
      final hidden = arm.nod.abs() > 0.4 ? 0.0 : under;
      arm.shown = hidden < 12;
      arm.boxes.first
        ..y = hidden - 10
        ..high = max(0, 12 - hidden);
    }
  }

  /// Makes somebody whole again who is out of it.
  static void free(Actor who) {
    who.head.z = 0;
    for (final (joint, low) in [
      (who.leftLeg, -12.0),
      (who.rightLeg, -12.0),
      (who.leftArm, -10.0),
      (who.rightArm, -10.0),
      (who.body, 0.0),
    ]) {
      joint.boxes.first
        ..y = low
        ..high = 12;
    }
  }
}

/// A chest with a lid that opens.
class Chest extends Thing {
  factory Chest(Pixels pixels) {
    final wood = Skin(
      pixels["chest"],
      back: pixels["chest side"],
      left: pixels["chest side"],
      top: pixels["chest inside"],
    );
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
            back: pixels["chest lid side"],
            left: pixels["chest lid side"],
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

  /// Where a hand goes that opens or shuts it.
  Spot get latch => on(_lid, 0, 1, 15);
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

  /// Beats its wings, which are that far down at each [beat], or holds them
  /// still. As far as they are [swept] it falls more than it flies.
  void beat(double beat, {double much = 1, double swept = 0}) {
    final by = sin(beat) * 0.4 * much;
    for (final (i, wing) in _wings.indexed) {
      final side = i == 0 ? -1.0 : 1.0;
      wing
        ..turn = side * swept * 0.75
        ..roll = side * by
        ..joints.first.turn = side * swept * 0.45
        ..joints.first.roll = side * by * 1.2;
    }
    _tail.nod = sin(beat - 1) * 0.2 * much;
  }

  /// Opens its eyes wide, up to one.
  void stare(double much) {
    for (final eye in _eyes) {
      eye.high = 1 + much.roundToDouble();
    }
  }
}
