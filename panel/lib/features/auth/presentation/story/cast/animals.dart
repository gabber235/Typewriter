part of "../story.dart";

/// An ordinary white chicken.
class Chicken extends Thing {
  factory Chicken(Pixels pixels) {
    final white = pixels.all("chicken");
    final claw = pixels.all("claw");
    final dark = pixels.all("eye dark");
    final downy = pixels.all("chicken head");
    Joint wing(double side) => Joint(
      x: side * 3,
      y: 5,
      boxes: [Box(side * 0.5, -4, 0, 1, 4, 6, pixels.all("wing"))],
    );
    Joint leg(double side) => Joint(
      x: side * 2,
      y: 5,
      boxes: [Box(0, -5, 0, 1, 5, 1, claw), Box(0, -5, 1.5, 3, 1, 2, claw)],
    );
    final head = Joint(
      y: 4,
      z: 4,
      boxes: [
        Box(
          0,
          0,
          0,
          4,
          6,
          3,
          downy,
          stuck: [
            for (final side in const [-1.0, 1.0]) ...[
              Box(side * 1.5, 4, 1.52, 1, 1, 0.02, dark),
              Box(side * 2.02, 4, 1, 0.02, 1, 1, dark),
            ],
          ],
        ),
        Box(0, 2, 2.5, 4, 2, 2, pixels.all("beak")),
        Box(0, 0, 2, 2, 2, 1, pixels.all("wattle")),
      ],
    );
    final legs = [leg(-1), leg(1)];
    final wings = [wing(-1), wing(1)];
    final body = Joint(
      y: 5,
      boxes: [Box(0, 0, 0, 6, 6, 8, white)],
      joints: [...wings, head],
    );
    return Chicken._(Joint(joints: [...legs, body]), head, legs, wings);
  }

  Chicken._(super.whole, this.head, this._legs, this._wings)
    : super(round: 0.36);

  final Joint head;
  final List<Joint> _legs;
  final List<Joint> _wings;

  /// Stands there with everything still.
  void enter(Spot at, {double turn = 0}) {
    stand(at, turn: turn);
    whole
      ..y = 0
      ..roll = 0;
    head
      ..nod = 0
      ..roll = 0
      ..z = 4;
    for (final joint in [..._legs, ..._wings]) {
      joint
        ..nod = 0
        ..roll = 0;
    }
  }

  /// Gives light to the claws alone, up to one.
  void lightClaws(double much) {
    for (final leg in _legs) {
      for (final box in leg.boxes) {
        box.shines = much;
      }
    }
  }

  /// Lifts the toes of one foot, up to one.
  void tap(double much) => _legs[1].nod = -0.5 * much;

  /// Has gone so many [steps], as firmly as [much], up to one.
  void step(double steps, double much) {
    final swing = sin(steps * pi) * 0.9 * much;
    _legs[0].nod = swing;
    _legs[1].nod = -swing;
    whole.y += sin(steps * pi).abs() * 1.2 * much;
    head.z = 4 + (sin(steps * pi * 2) * much).roundToDouble();
  }

  /// Beats with the wings, as firmly as [much], up to one.
  void flap(double at, double much) {
    final beat = much * (1 + sin(at * 44) * 0.7);
    _wings[0].roll = -beat;
    _wings[1].roll = beat;
  }
}
