part of "../story.dart";

/// Somebody who fishes, with a rod in the right hand.
class Fisher {
  Fisher._(Pixels pixels, String name, {this.hat, bool booted = false}) {
    rod = Joint(
      x: 1,
      y: -9,
      boxes: [Box(5, -3, 0, 16, 16, 1, pixels.all("rod"), item: true)],
      turn: -pi / 2,
    )..roll = -pi / 4;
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
  late final Actor actor;

  /// The end of the rod, where the line begins.
  Spot get tip => actor.on(rod, 13, 13);

  /// Where a hook gets hold of the trousers.
  Spot get trousers => actor.on(actor.body, actor.turn > 0 ? 3 : -3, 1, 2);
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
    boxes: [Box(0, 0, 0, 7, 8, 7, Skin(pixels["iron"], top: pixels["water"]))],
  ),
  round: 0.3,
);
