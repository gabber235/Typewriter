part of "../story.dart";

/// Builds a body as large as everybody has in the game: a head of 8, a body of
/// 8 by 12 by 4 and limbs of 4 by 12 by 4.
Actor _grown(
  Pixels pixels, {
  required String head,
  required String front,
  required String back,
  required String side,
  required String top,
  required String arm,
  required String leg,
  required Face face,
  List<Box> onHead = const [],
  Joint? inHand,
}) {
  Skin limb(String name) => Skin(pixels[name]);
  final leftArm = Joint(
    x: -5,
    y: 10,
    boxes: [Box(-1, -10, 0, 4, 12, 4, limb(arm))],
  );
  final rightArm = Joint(
    x: 5,
    y: 10,
    boxes: [Box(1, -10, 0, 4, 12, 4, limb(arm))],
    joints: [?inHand],
  );
  Joint legOn(double side) =>
      Joint(x: side * 2, y: 12, boxes: [Box(0, -12, 0, 4, 12, 4, limb(leg))]);
  final headJoint = Joint(
    y: 12,
    boxes: [
      Box(0, 0, 0, 8, 8, 8, pixels.of(head), stuck: face.boxes),
      ...onHead,
    ],
  );
  return Actor._(
    round: 0.45,
    face: face,
    leftArm: leftArm,
    rightArm: rightArm,
    leftLeg: legOn(-1),
    rightLeg: legOn(1),
    head: headJoint,
    body: Joint(
      y: 12,
      boxes: [
        Box(
          0,
          0,
          0,
          8,
          12,
          4,
          Skin(
            pixels[front],
            back: pixels[back],
            left: pixels[side],
            top: pixels[top],
          ),
        ),
      ],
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
    actor = _grown(
      pixels,
      head: "player",
      front: "miner front",
      back: "miner back",
      side: "miner side",
      top: "miner top",
      arm: "miner arm",
      leg: "miner leg",
      face: Face(pixels, iris: "eye blue"),
      inHand: pickaxe,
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
}

/// The grown up zombie, with a bun, pearls and an apron.
Actor zombieMum(Pixels pixels) => _grown(
  pixels,
  head: "mum",
  front: "mum body front",
  back: "mum body back",
  side: "mum body side",
  top: "mum body top",
  arm: "mum arm",
  leg: "mum leg",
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
    boxes: [Box(side, -5, 0, 2, 6, 2, pixels.all("pip arm"))],
  );
  Joint leg(double side) => Joint(
    x: side,
    y: 6,
    boxes: [Box(0, -6, 0, 2, 6, 2, pixels.all("pip leg"))],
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
