part of "../story.dart";

/// Somebody who fishes, with a rod in the right hand and the left one at the
/// reel.
class Fisher {
  Fisher._(Pixels pixels, String name, {this.hat, bool booted = false}) {
    final cane = pixels.all("cane");
    _crank = Joint(
      x: -1.5,
      y: 4.5,
      z: 1.8,
      boxes: [Box(-0.5, -0.5, 0, 1, 3.5, 1, pixels.all("crank"))],
    );
    // In three pieces that each bend a little.
    _last = Joint(y: 8, boxes: [Box(0, 0, 0, 0.7, 8, 0.7, cane)]);
    _middle = Joint(
      y: 8,
      boxes: [Box(0, 0, 0, 1, 8, 1, cane)],
      joints: [_last],
    );
    _first = Joint(
      y: 6,
      boxes: [Box(0, 0, 0, 1.4, 8, 1.4, cane)],
      joints: [_middle],
    );
    rod = Joint(
      x: 1,
      y: -10,
      boxes: [
        Box(0, -4, 0, 1.8, 6, 1.8, pixels.all("cork")),
        Box(0, 2, 0, 1.8, 4, 1.8, pixels.all("cork")),
        Box(0, 3, 1.8, 2.2, 3, 2, pixels.all("reel")),
      ],
      joints: [_first, _crank],
    );
    actor = _grown(
      pixels,
      name,
      inHand: rod,
      onHead: [...?hat],
      onLeg: booted
          ? () => [Box(0, -12, 1, 6, 6, 9, pixels.all("boot"))]
          : null,
    );
  }

  /// The one with the straw hat.
  factory Fisher.withHat(Pixels pixels) =>
      Fisher._(pixels, "angler", hat: strawHat(pixels));

  /// The one with the enormous boots.
  factory Fisher.withBoots(Pixels pixels) =>
      Fisher._(pixels, "rival", booted: true);

  final List<Box>? hat;
  late final Joint rod;
  late final Joint _first;
  late final Joint _middle;
  late final Joint _last;
  late final Joint _crank;
  late final Actor actor;

  /// Points the rod [ahead] of straight up, however the arm is held, and bends
  /// it by [load]. The reel has gone around so many [turns].
  void aim(double ahead, {double load = 0, double turns = 0}) {
    final held = actor.whole.nod + actor.body.nod + actor.rightArm.nod;
    rod
      ..nod = ahead - held
      ..roll = -actor.rightArm.roll;
    for (final piece in [_first, _middle, _last]) {
      piece.nod = load / 3;
    }
    _crank.nod = turns * 2 * pi;
  }

  /// The grip, where the left hand goes.
  Spot get grip => actor.on(rod, -1, 4.5);

  /// The knob of the crank, which goes around.
  Spot get knob => actor.on(_crank, -1, 2.5);

  /// The end of the rod, where the line begins.
  Spot get tip => actor.on(_last, 0, 8);

  /// Where a hook gets hold of the trousers.
  Spot get trousers => actor.on(actor.whole, actor.turn > 0 ? 4 : -4, 10, 2);
}

/// The hook at the end of a line.
Thing hook(Pixels pixels) {
  final steel = pixels.all("hook");
  return Thing(
    Joint(
      boxes: [
        Box(0, 0, 0, 0.8, 3, 0.8, steel),
        Box(0.8, -0.8, 0, 2.4, 0.8, 0.8, steel),
        Box(1.8, 0, 0, 0.8, 1.4, 0.8, steel),
      ],
    ),
    round: 0,
  );
}

/// A hat for a head of eight pixels.
List<Box> strawHat(Pixels pixels) => [
  Box(0, 6, 0, 14, 1, 14, pixels.all("straw")),
  Box(0, 7, 0, 9, 1, 9, pixels.all("straw band")),
  Box(0, 8, 0, 9, 3, 9, pixels.all("straw")),
];

/// The red and white float of a fishing line.
Thing bobber(Pixels pixels) => Thing(
  Joint(boxes: [Box(0, 0, 0, 4, 4, 4, pixels.all("bobber"), shines: 0.15)]),
  round: 0,
);

Thing stool(Pixels pixels) {
  final wood = pixels.all("spruce planks");
  return Thing(
    Joint(
      boxes: [
        Box(0, 6, 0, 10, 2, 10, wood),
        for (final x in const [-3.0, 3.0])
          for (final z in const [-3.0, 3.0]) Box(x, 0, z, 2, 6, 2, wood),
      ],
    ),
    round: 0.4,
  );
}

Thing bucket(Pixels pixels) => Thing(
  Joint(
    boxes: [
      Box(0, 0, 0, 7, 8, 7, Skin(pixels["iron"], top: pixels["water 0"])),
    ],
  ),
  round: 0.3,
);
