part of "../story.dart";

/// A fishing rod, which bends in three pieces, with a reel that goes around.
class Rod {
  Rod(Pixels pixels) {
    final cane = pixels.all("cane");
    _crank = Joint(
      x: -1.5,
      y: 4.5,
      z: 1.8,
      boxes: [Box(-0.5, -0.5, 0, 1, 3.5, 1, pixels.all("crank"))],
    );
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
    whole = Joint(
      boxes: [
        Box(0, -4, 0, 1.8, 6, 1.8, pixels.all("cork")),
        Box(0, 2, 0, 1.8, 4, 1.8, pixels.all("cork")),
        Box(0, 3, 1.8, 2.2, 3, 2, pixels.all("reel")),
      ],
      joints: [_first, _crank],
    );
  }

  late final Joint whole;
  late final Joint _first;
  late final Joint _middle;
  late final Joint _last;
  late final Joint _crank;

  /// Its thin end while [who] has it, where the line begins.
  Spot tipOn(Thing who) => who.on(_last, 0, 8);

  /// Bends it by [load], after the reel has gone around so many [turns].
  void bend(double load, {double turns = 0}) {
    for (final piece in [_first, _middle, _last]) {
      piece.nod = load / 3;
    }
    _crank.nod = turns * 2 * pi;
  }
}

/// Somebody who fishes, with a rod in the right hand and the left one at the
/// reel.
class Fisher {
  Fisher._(Pixels pixels, String name, {this.hat, bool booted = false})
    : rod = Rod(pixels) {
    actor = _grown(
      pixels,
      name,
      inHand: Joint(x: 1, y: -10, joints: [rod.whole]),
      onHead: [...?hat],
      onLeg: booted
          ? () => [
              Box(
                0,
                -12,
                1,
                6,
                6,
                9,
                Skin(pixels["boot"], top: pixels["boot top"]),
              ),
            ]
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
  final Rod rod;
  late final Actor actor;

  /// Holds the rod with both hands before the belly. How far they lean [back]
  /// into it is one with everything they have, and nothing while they give way.
  /// Who is [braced] stands with one foot ahead.
  void hold(
    double back, {
    double braced = 0,
    double load = 0,
    double turns = 0,
  }) {
    final leans = _mix(0.05, -0.2, back) * braced;
    actor
      ..whole.nod = leans
      ..body.nod = _mix(0.24, -0.2, back) * braced
      ..body.roll = 0
      ..head.nod = -(leans + actor.body.nod) * 0.8
      ..leftLeg.nod = -0.42 * braced
      ..rightLeg.nod = 0.34 * braced
      ..y -= 0.05 * braced;
    actor.rightArm
      ..nod = _mix(-0.62, -1.02, back)
      ..roll = -0.5
      ..turn = 0;
    aim(_mix(1.25, 0.25, back), load: load, turns: turns);
    actor.reach(-1, 0, actor.leftArm, grip);
  }

  /// Points the rod [ahead] of straight up, however the arm is held.
  void aim(double ahead, {double load = 0, double turns = 0}) {
    final arm = actor.rightArm;
    final by = ahead - actor.whole.nod - actor.body.nod - arm.nod;
    rod.whole
      ..nod = atan2(sin(by), cos(arm.roll) * cos(by))
      ..roll = -asin(sin(arm.roll) * cos(by));
    rod.bend(load, turns: turns);
  }

  /// Where the left hand goes on the rod.
  Spot get grip => actor.on(rod.whole, 0, 3.5);

  /// The end of the rod, where the line begins.
  Spot get tip => rod.tipOn(actor);

  /// Where a hook gets hold of the trousers.
  Spot get trousers => actor.on(actor.whole, actor.turn > 0 ? 3 : -3, 10, 2.2);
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

Thing bucket(Pixels pixels) => Thing(
  Joint(
    boxes: [
      Box(0, 0, 0, 7, 8, 7, Skin(pixels["bucket"], top: pixels["bucket top"])),
    ],
  ),
  round: 0.3,
);
