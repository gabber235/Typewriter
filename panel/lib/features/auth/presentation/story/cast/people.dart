part of "../story.dart";

/// Builds somebody as large as everybody is in the game: a head of 8, a body of
/// 8 by 12 by 4 and limbs of 4 by 12 by 4. The sheet has their head, body, arm
/// and leg under their [name].
Actor _grown(
  Pixels pixels,
  String name, {
  Face? face,
  List<Box> onHead = const [],
  // For each leg its own, since every box is in one place.
  List<Box> Function()? onLeg,
  Joint? inHand,
}) {
  final looks = face ?? Face(pixels);
  final arm = pixels.limb("$name arm");
  final leg = pixels.limb("$name leg");
  final leftArm = Joint(x: -5, y: 10, boxes: [Box(-1, -10, 0, 4, 12, 4, arm)]);
  final rightArm = Joint(
    x: 5,
    y: 10,
    boxes: [Box(1, -10, 0, 4, 12, 4, arm)],
    joints: [?inHand],
  );
  Joint legOn(double side) => Joint(
    x: side * 2,
    y: 12,
    boxes: [Box(0, -12, 0, 4, 12, 4, leg), ...?onLeg?.call()],
  );
  final headJoint = Joint(
    y: 12,
    boxes: [
      Box(0, 0, 0, 8, 8, 8, pixels.of(name), stuck: looks.boxes),
      ...onHead,
    ],
  );
  return Actor._(
    round: 0.45,
    face: looks,
    leftArm: leftArm,
    rightArm: rightArm,
    leftLeg: legOn(-1),
    rightLeg: legOn(1),
    head: headJoint,
    body: Joint(
      y: 12,
      boxes: [Box(0, 0, 0, 8, 12, 4, pixels.of("$name body"))],
      joints: [leftArm, rightArm, headJoint],
    ),
  );
}

/// The player: a miner with a yellow helmet and a pickaxe.
class Miner {
  Miner(Pixels pixels) {
    // It points ahead of the hand that holds it.
    pickaxe = Joint(
      x: 1,
      y: -9,
      boxes: [Box(4, -4, 0, 16, 16, 1, pixels.all("pickaxe"), item: true)],
      turn: -pi / 2,
    )..roll = -pi / 4;
    dirt = Joint(
      y: -10,
      z: 6,
      boxes: [Box(0, -4, 0, 8, 8, 8, pixels.small("dirt"))],
    );
    actor = _grown(
      pixels,
      "player",
      face: Face(pixels, iris: "eye blue"),
      inHand: Joint(joints: [pickaxe, dirt]),
      onHead: [
        Box(
          0,
          5,
          0,
          10,
          4,
          10,
          Skin(pixels["helmet"], top: pixels["helmet top"]),
        ),
        Box(0, 6, 5.5, 2, 2, 1, pixels.all("lamp"), shines: 1),
      ],
    );
  }

  late final Actor actor;
  late final Joint pickaxe;

  /// A block of dirt in the same hand.
  late final Joint dirt;
}

/// The grown up zombie, with a bun, pearls and an apron.
Actor zombieMum(Pixels pixels) => _grown(
  pixels,
  "mum",
  face: Face(
    pixels,
    white: "eye pale",
    brow: "brow green",
    mouth: "mouth green",
  ),
  onHead: [Box(0, 8, -1, 4, 3, 4, pixels.all("bun"))],
);

/// The baby zombie: the head of a grown up on half a body.
Actor babyZombie(Pixels pixels) {
  final face = Face(
    pixels,
    white: "eye pale",
    brow: "brow green",
    mouth: "mouth green",
  );
  Joint arm(double side) => Joint(
    x: side * 2,
    y: 5,
    boxes: [Box(side, -5, 0, 2, 6, 2, pixels.limb("pip arm"))],
  );
  Joint leg(double side) => Joint(
    x: side,
    y: 6,
    boxes: [Box(0, -6, 0, 2, 6, 2, pixels.limb("pip leg"))],
  );
  final leftArm = arm(-1);
  final rightArm = arm(1);
  final head = Joint(
    y: 6,
    boxes: [
      Box(0, 0, 0, 8, 8, 8, pixels.of("pip"), stuck: face.boxes),
      // One stubborn lock.
      Box(0, 8, 0, 2, 2, 1, pixels.all("tuft")),
    ],
  );
  return Actor._(
    round: 0.32,
    face: face,
    leftArm: leftArm,
    rightArm: rightArm,
    leftLeg: leg(-1),
    rightLeg: leg(1),
    head: head,
    body: Joint(
      y: 6,
      boxes: [
        Box(0, 0, 0, 4, 6, 2, pixels.all("stripes")),
        // A bag for the first day.
        Box(0, 1, -2, 4, 4, 2, pixels.all("bag")),
      ],
      joints: [leftArm, rightArm, head],
    ),
  );
}
