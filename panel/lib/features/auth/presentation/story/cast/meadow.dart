part of "../story.dart";

/// Loom: as thin as a branch, almost three blocks high, and afraid of a puddle.
class Loom {
  Loom(Pixels pixels) {
    final skin = pixels.all("loom");
    final limb = pixels.all("loom limb");
    final face = Face(
      pixels,
      white: "eye violet",
      iris: "eye bright",
      brow: "eye violet",
      mouth: "mouth violet",
    );
    Joint arm(double side) =>
        Joint(x: side * 4, y: 11, boxes: [Box(side, -29, 0, 2, 30, 2, limb)]);
    Joint leg(double side) =>
        Joint(x: side * 2, y: 30, boxes: [Box(0, -30, 0, 2, 30, 2, limb)]);
    // The jaw can come down much further than you would like.
    _jaw = Joint(boxes: [Box(0, 0, 0, 8, 2, 8, skin)]);
    _inside = Box(0, -2, 0, 6, 4, 6, pixels.all("loom inside"), shines: 0.6);
    mask = pumpkin(pixels);
    final head = Joint(
      y: 12,
      boxes: [
        Box(0, 2, 0, 8, 6, 8, skin, stuck: face.boxes),
        _inside,
        mask,
      ],
      joints: [_jaw],
    );
    for (final eye in face.boxes) {
      eye.shines = 0.8;
    }
    block = Joint(
      y: -12,
      z: 10,
      boxes: [
        Box(
          0,
          0,
          0,
          10,
          10,
          10,
          Skin(pixels["grass"], top: pixels["grass top"]),
        ),
      ],
      joints: [
        for (final turn in const [pi / 4, -pi / 4])
          Joint(
            turn: turn,
            y: 10,
            boxes: [Box(0, 0, 0, 16, 16, 1, pixels.all("poppy"), item: true)],
          ),
      ],
    );
    final leftArm = arm(-1);
    final rightArm = arm(1);
    actor = Actor._(
      round: 0.42,
      face: face,
      leftArm: leftArm,
      rightArm: rightArm,
      leftLeg: leg(-1),
      rightLeg: leg(1),
      head: head,
      body: Joint(
        y: 30,
        boxes: [Box(0, 0, 0, 8, 12, 4, skin)],
        joints: [leftArm, rightArm, head, block],
      ),
    );
  }

  late final Actor actor;
  late final Joint _jaw;
  late final Box _inside;
  late final Box mask;

  /// What he carries: grass with a flower on it.
  late final Joint block;

  /// How he holds it.
  static const carries = Pose(
    leftArm: Bend(-0.72, 0.1),
    rightArm: Bend(-0.72, -0.1),
  );

  /// Opens the jaw, up to one.
  void gape(double open) {
    _jaw.y = -(open * 5).roundToDouble();
    if (open <= 0.1) _inside.shown = false;
  }
}

/// Puts a [mask] over the head of somebody, or takes it off. Their own face is
/// not drawn meanwhile, for it is wholly inside.
void _wear(Actor actor, Box mask, {required bool on}) {
  for (final box in actor.head.boxes) {
    box.shown = on == (box == mask);
  }
  for (final joint in actor.head.joints) {
    joint.shown = !on;
  }
}

/// A carved pumpkin over a head of eight pixels.
Box pumpkin(Pixels pixels) => Box(
  0,
  -1,
  0,
  10,
  10,
  10,
  Skin(
    pixels["mask front"],
    back: pixels["mask side"],
    left: pixels["mask side"],
    top: pixels["mask top"],
  ),
)..shown = false;

/// Ann, who looks for flowers and finds a friend.
class Ann {
  Ann(Pixels pixels) {
    mask = pumpkin(pixels);
    dirt = Joint(
      y: -11,
      z: 3,
      boxes: [Box(0, -4, 0, 8, 8, 8, pixels.all("dirt"))],
    );
    actor = _grown(pixels, "ann", inHand: dirt, onHead: [mask]);
  }

  late final Actor actor;
  late final Box mask;
  late final Joint dirt;
}

/// Bo, in armor that shines almost as much as he thinks.
Actor armored(Pixels pixels) {
  final plate = pixels.all("plate");
  return _grown(
    pixels,
    "bo",
    onHead: [
      Box(0, 7, 0, 10, 2, 10, plate),
      Box(0, 0, -4.5, 10, 7, 1, plate),
      for (final side in const [-4.5, 4.5]) Box(side, 0, 0, 1, 7, 8, plate),
    ],
    onLeg: () => [Box(0, -12, 0, 5, 5, 6, plate)],
  );
}

Thing cake(Pixels pixels) => Thing(
  Joint(
    boxes: [
      Box(0, 0, 0, 14, 8, 14, Skin(pixels["cake"], top: pixels["cake top"])),
    ],
  ),
  round: 0.5,
);
