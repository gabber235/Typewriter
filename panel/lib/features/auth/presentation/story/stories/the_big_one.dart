part of "../story.dart";

/// Somebody has the biggest fish of their life on the hook, and so has somebody
/// on the other side of the lake. It shows a cutscene with a camera that
/// travels, and a teammate who changes the story while it runs.
class TheBigOne extends Tale {
  const TheBigOne();

  // When everything happens, in seconds.
  static const bites = 1.9;
  static const pulls = 3.0;
  static const races = 6.0;
  static const parts = 9.3;
  static const says = 11.2;
  static const above = 14.0;
  static const asks = 17.0;
  static const chosen = 22.0;

  /// When the winner throws their weight back, each time with some meters of
  /// line. The second one gets the other from the pier.
  static const heaves = [22.4, 23.15, 23.95, 24.75, 25.55];
  static const lettered = 23.7;
  static const publishes = 26.05;

  /// The big one, out of the water and through the air.
  static const flies = 26.5;
  static const lands = 27.8;
  static const trophy = 28.7;

  /// The float beside the pier has something of its own.
  static const twitches = 31.2;
  static const tugs = 32.5;

  /// When both are in the water.
  static const splash = 33.2;

  @override
  String get name => "The big one";
  @override
  double get ends => 34.9;
  @override
  double get rests => 30.6;
  @override
  Curtain get curtain => const RisingCurtain("water block", shines: 0.12);
  @override
  Shot get talks => LakeScene.pier;

  @override
  Map<String, double> get moments => const {
    "The beginning": 0,
    "It bites": bites - 0.3,
    "The monster": pulls,
    "Along the line": races,
    "The other one": parts + 0.8,
    "Both on the hook": above,
    "The answers": asks + 0.4,
    "The reeling": chosen,
    "The new title": publishes - 1.2,
    "The flight": flies - 0.3,
    "The trophy": trophy,
    "The tug": twitches - 0.3,
  };

  static const _monster = "It's a monster!";
  static const _hat = "Mine's wearing a hat!";

  @override
  Question get question => const Question(
    ["Reel him in!", "Let him win!"],
    from: asks,
    until: chosen,
  );

  @override
  List<Line> get lines => const [
    Line(
      _monster,
      from: pulls + 0.4,
      until: races - 0.1,
      above: Spot(x: -3.7, y: 2.6, z: 0.9),
      tail: 0.4,
    ),
    Line(
      _hat,
      from: says,
      until: above - 0.1,
      above: Spot(x: 3.75, y: 2.2, z: 0.9),
      tail: 0.6,
      seen: LakeScene.other,
    ),
  ];

  @override
  List<From<TypewriterAct>> get acts => const [
    From(0, TypewriterAct.idle),
    From(bites, TypewriterAct.surprised),
    From(pulls, TypewriterAct.writing),
    From(races, TypewriterAct.idle),
    From(parts + 0.4, TypewriterAct.surprised),
    From(says, TypewriterAct.writing),
    From(above, TypewriterAct.thinking),
    From(asks, TypewriterAct.pointingRight),
    From(chosen, TypewriterAct.idle),
    From(lettered - 0.6, TypewriterAct.writing),
    From(publishes, TypewriterAct.succeeded),
    From(trophy + 0.4, TypewriterAct.proud),
    From(twitches + 0.5, TypewriterAct.surprised),
    From(tugs - 0.1, TypewriterAct.hiding),
  ];

  @override
  List<From<CardBuilder>> get cards => [
    From(
      0,
      (clock) => _FieldsCard(
        clock,
        kind: _Kind.start,
        icon: Icons.phishing_rounded,
        title: "Fishing contest",
        fields: [
          _Value("Start", (at) => "On bite", on: (at) => at >= bites),
          _Value("Place", (at) => "Lake"),
        ],
      ),
    ),
    From(
      pulls - 0.2,
      (clock) => _DialogueCard(
        clock,
        speaker: "Angler",
        portrait: "angler front",
        text: _monster,
        said: pulls + 1,
      ),
    ),
    From(
      races - 0.2,
      (clock) => _SceneCard(
        clock,
        from: races - 0.2,
        until: parts + 1,
        keys: const [races, races + 1.5, parts - 0.6, parts + 0.7],
      ),
    ),
    From(
      says - 0.2,
      (clock) => _DialogueCard(
        clock,
        speaker: "Rival",
        portrait: "rival front",
        text: _hat,
        said: says + 1,
      ),
    ),
    From(
      asks - 0.8,
      (clock) =>
          _OptionsCard(clock, title: "Choose a winner", question: question),
    ),
    From(
      lettered - 0.8,
      (clock) => _TitleCard(
        clock,
        before: "BIGGEST ",
        first: "FISH",
        second: "CATCH",
        writes: lettered - 0.6,
        written: lettered,
        takes: lettered + 1,
        publishes: publishes,
      ),
    ),
    From(
      trophy + 0.2,
      (clock) => _FieldsCard(
        clock,
        kind: _Kind.stored,
        icon: Icons.emoji_events_outlined,
        title: "Fishing contest",
        fields: [
          _Value(
            "Winner",
            (at) => clock.chosen == 0 ? "Angler" : "Rival",
            portrait: clock.chosen == 0 ? "angler front" : "rival front",
          ),
          _Value("Catch", (at) => "1 fisherman"),
        ],
      ),
    ),
  ];

  @override
  Scene scene(Pixels pixels) => LakeScene(pixels);
}

typedef _Lake = TheBigOne;

class LakeScene extends Scene {
  LakeScene(super.pixels) {
    _build();
  }

  @override
  Tale get tale => const TheBigOne();

  // The set.

  static const level = -1.125;
  static const _sunset = Spot(x: 0.1, y: 0.075, z: -1);
  static final _sun = Lamp.sun(
    const Spot(x: 0.62, y: 0.5, z: 0.75),
    StoryColors.eveningLight,
  );
  static const _sky = Sky(
    top: StoryColors.eveningTop,
    low: StoryColors.eveningLow,
    sun: _sunset,
    sunColor: StoryColors.eveningSun,
    clouds: 0.8,
    cloudColor: StoryColors.eveningCloud,
  );

  static const _shore = 0;
  static const _under = 1;
  static const _piers = 2;

  @override
  late final Blocks blocks = Blocks(pixels, [_sun]);

  late final Water _water = Water(
    [
      for (var x = -26; x < 26; x++)
        for (var z = -17; z < 11; z++)
          if (z > -16 + (_dice(x, 0, 401) * 2).floor() &&
              x < _bend(z) + 2 - (_dice(z, 0, 403) * 2).floor())
            (x, z),
    ],
    level: level,
    clear: 0,
    shade: StoryColors.eveningWater,
    mirrors: _sky,
  );

  /// Where the shore at the right begins. It comes closer towards the camera.
  static int _bend(int z) => 19 - max(0, z - 1) * 2 ~/ 3;

  void _build() {
    // The other shore, with an opening in the wood for the sun.
    for (var x = -30; x < 30; x++) {
      for (var z = -24; z < -14; z++) {
        final side = max(0, (x - 1).abs() - 7) / 9;
        final high =
            -2 +
            ((-15 - z) * 0.25 + side * 1.6 + _spots(x & 15, z & 15, 4, 4, 402))
                .floor();
        for (var y = -3; y <= min(high, 3); y++) {
          final top = y == min(high, 3);
          blocks.set(x, y, z, top ? (y < -1 ? "sand" : "grass") : "dirt");
        }
      }
    }
    // It goes on at the right, where the lake would end in the sky.
    for (var z = -14; z < 14; z++) {
      for (var x = _bend(z); x < 30; x++) {
        final high =
            -2 +
            ((x - _bend(z)) * 0.3 + _spots(x & 15, z & 15, 4, 4, 404)).floor();
        for (var y = -3; y <= high; y++) {
          final top = y == high;
          blocks.set(x, y, z, top ? (y < -1 ? "sand" : "grass") : "dirt");
        }
      }
    }
    for (final (x, z, high) in const [
      (26, -10, 7),
      (24, -4, 6),
      (27, 2, 8),
      (25, 8, 6),
      (-23, -20, 9),
      (-19, -21, 8),
      (-16, -19, 7),
      (-12, -21, 8),
      (-9, -20, 6),
      (12, -21, 8),
      (15, -19, 7),
      (19, -21, 9),
      (24, -20, 8),
    ]) {
      blocks.spruce(x, _top(x, z), z, high: high);
    }
    for (final (x, z) in const [(-6, -21), (9, -20), (22, -18)]) {
      blocks.birch(x, _top(x, z), z);
    }
    // Two short piers that face each other.
    for (final (from, to, end) in const [(-12, -3, -4), (3, 12, 3)]) {
      for (var x = from; x < to; x++) {
        for (final z in const [0, 1]) {
          blocks.set(x, -1, z, "spruce planks");
        }
      }
      for (final x in [end, end + (end < 0 ? -4 : 4)]) {
        for (final z in const [0, 1]) {
          blocks.set(x, -2, z, "spruce log");
        }
      }
    }
    blocks.build(
      inside: (0, 3, 3),
      outside: true,
      layer: (x, y, z) =>
          z < -10 || x > 12 ? _shore : (y < -1 ? _under : _piers),
    );
  }

  int _top(int x, int z) {
    var y = 6;
    while (y > -3 && !blocks._has(x, y - 1, z)) {
      y--;
    }
    return y;
  }

  // The cast.

  late final you = Fisher.withHat(pixels);
  late final rival = Fisher.withBoots(pixels);
  late final _hat = Thing(Joint(boxes: strawHat(pixels)), round: 0);
  late final _bobber = bobber(pixels);
  late final yourLine = Cord(pixels);
  late final hisLine = Cord(pixels);
  late final _hooks = [hook(pixels), hook(pixels)];

  /// The rods once nobody holds them any more.
  late final _yourRod = Rod(pixels);
  late final _hisRod = Rod(pixels);
  late final _dropped = [
    Thing(_yourRod.whole, round: 0),
    Thing(_hisRod.whole, round: 0),
  ];
  late final _bucket = bucket(pixels);
  late final _splashes = [
    for (var i = 0; i < 6; i++) Burst(pixels, "spray", count: 18, shines: 0.3),
  ];

  /// The reeds hide a whole pier. They stand in rows, each a bit out of line.
  late final _reeds = [
    for (var row = 0; row < 8; row++)
      for (var i = 0; i < 7; i++)
        Reed(
          pixels,
          Spot(
            x: -0.05 + i * 0.4 + (row.isOdd ? 0.2 : 0) + _off(row * 7 + i, 0),
            y: level - 0.05,
            z: -0.85 + row * 0.42 + _off(row * 7 + i, 1),
          ),
          high: (row * 7 + i) % 9 == 4 ? 2 : 3,
          kind: row * 7 + i,
          // Those behind stand in the shade of the others.
          green: (row / 8 + _dice(row, i, 405) * 1.9).floor().clamp(0, 2),
        ),
  ];

  static double _off(int number, int axis) =>
      ((number * 0.7548 + axis * 0.31 + number * axis * 0.5698) % 1 - 0.5) *
      0.16;

  late final _pushed = ReedsPushed(
    _reeds,
    from: _Lake.races,
    until: _Lake.asks + 2,
    parted: _Lake.parts + 0.9,
    through: (t) {
      final now = _shotAt(t, 1);
      // It opens a way from us to who stands behind it, for as long as we look
      // through it.
      const parts = _Lake.parts;
      final ahead =
          during(t, parts - 0.45, parts + 0.55, Curves.easeInOutSine) *
          (1 - during(t, parts + 1.5, parts + 2.1));
      return (
        at: now.eye,
        to: mixed(now.eye, const Spot(x: 3, y: 0, z: 1), ahead),
      );
    },
  );

  @override
  List<Thing> get things => [
    _bucket,
    _bobber,
    yourLine,
    hisLine,
    ..._hooks,
    ..._dropped,
    ..._reeds,
    you.actor,
    rival.actor,
    _hat,
    ..._splashes,
  ];

  // Where everybody is.

  static const _yours = Spot(x: -3.7, y: 0, z: 0.9);
  static const _his = Spot(x: 3.7, y: 0, z: 0.9);
  static const _float = Spot(x: -0.95, y: level + 0.06, z: -0.3);
  static const double _toLake = 1.05;
  static const double _throws = _Lake.flies + 0.4;

  final _rings = <Ring>[];

  @override
  void play(Take take) {
    final t = take.at;
    for (final splash in _splashes) {
      splash.rest();
    }
    _rings.clear();
    light = Light(
      lamps: [_sun],
      strengths: const [1.15],
      air: 0.8,
      tint: StoryColors.eveningAir,
    );
    final side = take.chosen == 0 ? -1.0 : 1.0;
    final (winner, loser) = side < 0 ? (you, rival) : (rival, you);
    _bucket.stand(const Spot(x: -5.6, y: 0, z: 1.3), turn: 0.2);
    _angler(take);
    _rival(take);
    _lookDown(t);
    _reel(t, winner, side);
    _isReeled(t, loser, winner, side);
    _wearHat(t, take.chosen);
    _drop(t, loser, _Lake.heaves[1] + 0.05, side);
    _drop(t, winner, _throws, -side);
    you.actor.show();
    rival.actor.show();
    _lines(take, winner, loser, side);
    _wet(take, loser.actor, side);
    _reedsMove(take, loser.actor);
    _camera(take, side);
  }

  // Both of them.

  /// What the monster does before they know each other: when it pulls at the
  /// angler, and how hard. Below zero the angler pulls back.
  static const _tugsAt = [
    (_Lake.pulls, 1.0),
    (_Lake.pulls + 0.55, 0.6),
    (_Lake.pulls + 1.15, -0.7),
    (_Lake.pulls + 1.6, 1.3),
    (_Lake.pulls + 2.4, -0.8),
    (_Lake.races + 1.1, 0.7),
    (_Lake.parts, -0.9),
    (_Lake.parts + 0.8, 0.6),
    (_Lake.parts + 1.7, -0.7),
    (_Lake.parts + 2.9, -1.0),
    (_Lake.parts + 3.7, 0.8),
  ];

  /// How far the line goes to the rival at a moment, and below zero to the
  /// angler. While it is asked who wins, they take turns.
  double _pulled(Take take) {
    final t = take.at;
    var by = 0.0;
    for (final (at, much) in _tugsAt) {
      by +=
          much *
          during(t, at, at + 0.12, _out) *
          (1 - during(t, at + 0.14, at + 0.6));
    }
    final turn = (take.life / 1.6) % 2;
    final part = (turn % 1) * 1.6;
    final heave =
        during(part, 0, 0.28, _out) *
        (1 - during(part, 0.9, 1.5)) *
        (turn < 1 ? -1 : 1);
    return by + heave * _wars(t);
  }

  /// How much of a tug of war it is.
  static double _wars(double t) =>
      during(t, _Lake.asks - 0.3, _Lake.asks + 0.1) *
      (1 - during(t, _Lake.chosen, _Lake.chosen + 0.25));

  /// How much they fight at all: not before it bites, and not while both
  /// understand what they have caught.
  static double _fights(double t) =>
      during(t, _Lake.pulls, _Lake.pulls + 0.1) *
      (1 -
          during(t, _Lake.above + 0.5, _Lake.above + 0.9) +
          during(t, _Lake.asks - 0.5, _Lake.asks));

  void _angler(Take take) {
    final t = take.at;
    const bites = _Lake.bites;
    const pulls = _Lake.pulls;
    final pulled = _pulled(take);
    final fights = _fights(t);
    // The rod nods first. Then they lean closer to look, and that is when it
    // pulls for the first time.
    final nods = bump(t, 1.12, 1.32) * 0.2 + bump(t, 1.5, 1.72) * 0.3;
    final under = during(t, bites + 0.05, bites + 0.2, _out);
    final closer =
        during(t, pulls - 0.35, pulls - 0.05) *
        (1 - during(t, pulls, pulls + 0.1));
    // The heaviest pull takes them over the planks, heels first.
    final dragged =
        0.36 * during(t, pulls + 1.6, pulls + 1.85, _out) -
        0.36 * during(t, _Lake.races + 2, _Lake.parts);
    final angler = you.actor
      ..enter(take, _yours, turn: _toLake)
      ..x += dragged + 0.12 * pulled * fights;
    you.hold(
      _mix(
        0.5 - nods - under * 0.3 - closer * 0.4,
        0.75 - 0.42 * pulled,
        fights,
      ),
      braced: max(fights, closer * 0.4),
      load: nods * 0.6 + under * 0.35 + fights * (0.45 + 0.2 * pulled.abs()),
    );
    angler
      ..head.nod += 0.22 * (1 - during(t, bites, bites + 0.2)) + closer * 0.15
      ..feel(bites + 0.2, Mood.amazed)
      ..feel(pulls, Mood.scared)
      ..talk(pulls + 0.4, pulls + 1.4);
  }

  void _rival(Take take) {
    final t = take.at;
    final pulled = _pulled(take);
    final fights =
        1 - during(t, 0.0, 0.1) + (t < _Lake.pulls + 1 ? 1 : _fights(t));
    final fisher = rival.actor
      ..enter(take, _his, turn: -_toLake, mood: Mood.fierce)
      ..x += 0.12 * pulled * min(1, fights);
    rival.hold(
      _mix(0.5, 0.75 + 0.42 * pulled, min(1, fights)),
      braced: min(1, fights),
      load: 0.1 + min(1, fights) * (0.45 + 0.3 * pulled.abs()),
    );
    fisher
      ..talk(_Lake.says, _Lake.says + 1.4)
      // With an eye on us.
      ..head.turn +=
          0.45 *
          during(t, _Lake.parts + 0.4, _Lake.parts + 0.8) *
          (1 - during(t, _Lake.above, _Lake.above + 0.4));
  }

  /// One after the other they look at their own trousers, and then both at each
  /// other.
  void _lookDown(double t) {
    const above = _Lake.above;
    for (final (actor, looks) in [
      (you.actor, above + 0.9),
      (rival.actor, above + 1.35),
    ]) {
      final down =
          during(t, looks, looks + 0.25) *
          (1 - during(t, above + 2.1, above + 2.3));
      actor
        ..feel(above + 0.4, Mood.calm)
        ..head.nod += 0.4 * down
        ..feel(looks + 0.3, Mood.doubting)
        ..feel(above + 2.15, Mood.amazed)
        ..feel(_Lake.asks - 0.1, Mood.fierce);
    }
  }

  /// How far back the winner leans while they reel, and how often the reel went
  /// around: down and forward with it, and then back with everything.
  static (double, double) _pumps(double t) {
    var back = _mix(0.7, 0.0, during(t, _Lake.chosen, _Lake.heaves.first));
    var turns = during(t, _Lake.chosen, _Lake.heaves.first, _even);
    for (final (i, heave) in _Lake.heaves.indexed) {
      final next = i + 1 < _Lake.heaves.length
          ? _Lake.heaves[i + 1]
          : _Lake.flies;
      back = _mix(back, 1.05, during(t, heave, heave + 0.22, _out));
      back = _mix(back, 0, during(t, heave + 0.3, next - 0.06));
      turns += 1.4 * during(t, heave + 0.3, next - 0.06, _even);
    }
    // Deep down first, and then the big one.
    back -= 0.3 * during(t, _Lake.flies - 0.35, _Lake.flies - 0.1);
    back = _mix(
      back,
      1.35,
      during(t, _Lake.flies - 0.05, _Lake.flies + 0.14, _out),
    );
    return (back, turns);
  }

  void _reel(double t, Fisher winner, double side) {
    if (t < _Lake.chosen) return;
    const lands = _Lake.lands;
    final actor = winner.actor;
    final (back, turns) = _pumps(t);
    final lets = during(t, _throws, _throws + 0.4);
    actor
      ..x = side * 3.7
      ..y = 0;
    winner.hold(back, braced: 1, load: 0.35 + 0.5 * max(0, back), turns: turns);
    // One boot off the planks with the last one.
    actor
      ..leftLeg.nod -= 0.3 * bump(t, _Lake.flies, _Lake.flies + 0.4)
      ..whole.nod *= 1 - lets
      ..turnTo(_throws, _throws + 0.4, 0)
      ..pose(_throws, _throws + 0.4, Pose.rests)
      ..pose(_throws, _throws + 0.45, _opens)
      ..y = actor.y * (1 - lets)
      ..feel(_Lake.chosen + 0.1, Mood.fierce)
      ..feel(_throws, Mood.amazed)
      // Watches it come.
      ..head.turn += -side * 0.6 * lets * (1 - during(t, lands, lands + 0.4));
    // It is heavy: down with it, back a little, and up again.
    final sinks =
        during(t, lands, lands + 0.1, _out) *
        (1 - during(t, lands + 0.16, lands + 0.5, _over));
    actor
      ..dip(0.3 * sinks)
      ..body.nod -= 0.1 * sinks
      ..x += side * 0.22 * during(t, lands, lands + 0.2, _out)
      ..feel(lands + 0.35, Mood.glad)
      ..dip(0.16 * bump(t, _Lake.trophy - 0.25, _Lake.trophy + 0.1))
      ..pose(_Lake.trophy - 0.05, _Lake.trophy + 0.4, _lifts, _out)
      ..feel(_Lake.trophy, Mood.proud);
    // The arms get tired, with one step aside.
    final tires =
        during(t, _Lake.trophy + 0.8, _Lake.tugs - 0.4, _even) *
        (1 - during(t, _Lake.tugs - 0.1, _Lake.tugs));
    const steps = _Lake.trophy + 1.5;
    final trembles = sin(t * 43) * 0.035 * tires;
    actor
      ..leftArm.roll += trembles
      ..rightArm.roll += trembles
      ..x -= side * 0.16 * during(t, steps, steps + 0.3)
      ..leftLeg.roll -= 0.2 * bump(t, steps, steps + 0.2)
      ..rightLeg.roll += 0.2 * bump(t, steps + 0.15, steps + 0.35);
    _goesUnder(t, winner, side);
  }

  /// The arms open, ready for what comes.
  static const _opens = Pose(
    leftArm: Bend(-1, -0.08),
    rightArm: Bend(-1, 0.08),
  );

  /// As high as arms go, for everybody to see.
  static const _lifts = Pose(
    leftArm: Bend(-3.05, -0.1),
    rightArm: Bend(-3.05, 0.1),
    head: Bend(0),
  );

  /// The float dips, both look at it and at each other, and then it is their
  /// own turn. The hook of the other rod is still in those trousers.
  void _goesUnder(double t, Fisher winner, double side) {
    const twitches = _Lake.twitches;
    const tugs = _Lake.tugs;
    final actor = winner.actor
      ..pose(
        twitches + 0.45,
        twitches + 0.65,
        Pose.head(side: -side * 0.75, down: 0.3),
      )
      ..feel(twitches + 0.5, Mood.doubting)
      ..pose(twitches + 0.9, twitches + 1.05, Pose.head(down: -0.5))
      ..feel(twitches + 0.9, Mood.amazed)
      ..feel(tugs, Mood.scared);
    if (t < tugs) return;
    // To the edge on their heels, over their toes, and down.
    final slides = during(t, tugs, tugs + 0.16, _out);
    final tips = during(t, tugs + 0.08, tugs + 0.5, Curves.easeInQuad);
    final leaves = during(t, tugs + 0.24, tugs + 0.4);
    final falls = max(0.0, t - tugs - 0.38);
    actor
      ..x -= side * (0.62 * slides + 0.4 * leaves + 1.3 * falls)
      ..y -= 7 * falls * falls
      ..z += 0.35 * leaves
      ..roll = side * tips * 1.5
      ..floor = falls > 0 ? level : 0
      ..shown = t < _Lake.splash + 0.2;
  }

  /// How far the other is on the way, in blocks, before the throw.
  static double _hauled(double t) {
    var far = 0.0;
    for (final (i, heave) in _Lake.heaves.indexed) {
      final much = i == 0 ? 0.4 : (i == 1 ? 1.5 : 1.07);
      far +=
          much * during(t, heave + 0.05, heave + (i == 0 ? 0.25 : 0.62), _out);
    }
    return far;
  }

  static const _entersWater = 23.75;

  void _isReeled(double t, Fisher loser, Fisher winner, double side) {
    if (t < _Lake.chosen) return;
    final actor = loser.actor;
    final x = side * (_hauled(t) - 3.7);
    final over = _Lake.heaves[1];
    // Unaware at first, then with their heels in the planks.
    actor.y = 0;
    loser.hold(
      _mix(
            0.8,
            -0.1,
            during(t, _Lake.heaves.first, _Lake.heaves.first + 0.15),
          ) +
          0.9 * during(t, _Lake.heaves.first + 0.25, over - 0.1),
      braced: 1,
      load: 0.7,
    );
    actor
      ..x = x
      ..feel(_Lake.heaves.first, Mood.scared);
    if (t < over + 0.05) return;
    // Out from under themselves, feet first, on their back over the lake.
    var middle = Spot(
      x: x,
      y: _mix(
        0.95,
        level + 0.2,
        during(t, over + 0.14, _entersWater, Curves.easeInQuad),
      ),
      // Along the reeds that still stand, and not through them.
      z: 0.95 + 0.27 * during(t, over + 0.05, over + 0.45),
    );
    var nod = -1.2 * during(t, over + 0.05, over + 0.42);
    for (final heave in _Lake.heaves.skip(2)) {
      final jerk = bump(t, heave + 0.05, heave + 0.5);
      middle = Spot(x: middle.x, y: middle.y + 0.22 * jerk, z: middle.z);
      nod -= 0.25 * jerk;
    }
    final flight = during(t, _Lake.flies, _Lake.lands, _even);
    final held = _heldBy(winner.actor);
    if (flight > 0) {
      middle = Spot(
        x: _mix(middle.x, held.x, flight),
        y: _mix(middle.y, held.y, flight) + 4 * 2.5 * flight * (1 - flight),
        z: _mix(middle.z, held.z, min(1, flight * 1.5)),
      );
    }
    final flat = during(t, _Lake.flies, _Lake.lands - 0.1);
    nod = _mix(nod, -pi / 2, flat) + 0.5 * bump(t, _Lake.flies, _Lake.lands);
    // On those hands, whichever way they go.
    if (flight == 1) nod -= winner.actor.roll.abs();
    final flails = 1 - during(t, _Lake.lands, _Lake.lands + 0.3);
    final swing = sin(t * 11);
    actor
      ..turnTo(over, over + 0.3, side * pi / 2, steps: false)
      ..tumble(middle, nod)
      ..pose(
        over + 0.05,
        over + 0.25,
        Pose(
          leftArm: Bend(-2.2 + 0.7 * swing * flails, -0.35),
          rightArm: Bend(-2.2 - 0.7 * swing * flails, 0.35),
          leftLeg: Bend(-0.2 + sin(t * 9) * 0.22 * flails, -0.08),
          rightLeg: Bend(-0.2 - sin(t * 9) * 0.22 * flails, 0.08),
          // The face to us.
          head: Bend(-0.1, 0, -side * 1.15),
          body: const Bend(0),
        ),
      )
      ..feel(_Lake.lands + 0.45, Mood.doubting)
      // Hangs there, and lets them know what they think of it.
      ..pose(
        _Lake.lands + 0.1,
        _Lake.lands + 0.4,
        const Pose(leftArm: Bend(0), rightArm: Bend(0)),
      )
      ..pose(
        _Lake.trophy + 0.1,
        _Lake.trophy + 0.5,
        const Pose(leftArm: Bend(-1.9, -0.3), rightArm: Bend(-1.9, 0.3)),
      )
      ..leftLeg.nod -= 0.6 * bump(t, _Lake.trophy + 1.4, _Lake.trophy + 1.8)
      ..pose(_Lake.trophy + 1.9, _Lake.trophy + 2.3, Pose.guards)
      ..feel(_Lake.trophy + 0.5, Mood.calm)
      ..feel(_Lake.trophy + 1.9, Mood.doubting)
      ..feel(_Lake.twitches + 0.65, Mood.amazed)
      ..feel(_Lake.tugs, Mood.scared)
      ..pose(_Lake.tugs, _Lake.tugs + 0.15, Pose.cheers, _out)
      ..floor = x.abs() < 3 && flight < 1 ? level : 0
      ..shown = t < _Lake.splash + 0.2;
  }

  /// The middle of who lies on somebody's hands.
  static Spot _heldBy(Actor actor) {
    final left = actor.hand(actor.leftArm);
    final right = actor.hand(actor.rightArm);
    final on = mixed(left, right, 0.5);
    // Arms that are ahead go down to the hands, so there it is a little further.
    final ahead = sin(-actor.leftArm.nod);
    // On the way up there is a head to pass.
    final passes = max(0, sin(2 * actor.leftArm.nod));
    final high = 0.265 + 0.05 * ahead + 0.05 * passes;
    return Spot(
      x: on.x - sin(actor.roll) * high,
      y: on.y + cos(actor.roll) * high,
      z: on.z + 0.42 * ahead + 0.16 * passes,
    );
  }

  /// The hat stays with whoever wins. It leaves with the big throw, and finds
  /// the other head just after the catch.
  void _wearHat(double t, int chosen) {
    final off = chosen == 1 && t > _Lake.flies + 0.1;
    // Whoever is held up lies on it, and presses its crown flat.
    final flat = during(t, _Lake.trophy, _Lake.trophy + 0.2);
    for (final hat in [you.actor.head.boxes, _hat.whole.boxes]) {
      hat.last.high = _mix(3, 0.8, flat);
    }
    for (final box in you.actor.head.boxes.skip(1)) {
      box.shown = !off;
    }
    _hat.shown = off;
    if (!off) return;
    const leaves = _Lake.flies + 0.1;
    const sits = _Lake.lands + 0.4;
    final goes = during(t, leaves, sits, _even);
    final head = rival.actor.on(rival.actor.head);
    final from = Spot(x: 1.4 - 0.9, y: -0.3, z: 0.95);
    final at = mixed(from, head, during(t, leaves + 0.15, sits));
    final squash = bump(t, sits, sits + 0.16);
    _hat
      ..stand(
        Spot(x: at.x, y: at.y + 4 * 2.1 * goes * (1 - goes), z: at.z),
        turn: rival.actor.turn + (1 - goes) * 5 * pi,
      )
      ..whole.high = 1 - 0.12 * squash
      ..whole.nod = rival.actor.head.nod * goes
      ..roll = sin(goes * pi) * 0.35 + rival.actor.roll * goes
      ..shown = rival.actor.shown;
  }

  /// Lets go of a rod, which falls to the [side] of the lake. It leaves the hand
  /// as it was held, and turns over from there.
  void _drop(double t, Fisher fisher, double since, double side) {
    final mine = identical(fisher, you);
    final thing = _dropped[mine ? 0 : 1];
    final gone = t >= since;
    fisher.rod.whole.shown = !gone;
    thing.shown = gone;
    if (!gone) return;
    final time = t - since;
    // Off the pier, for the fish may have it.
    final x = mine ? -3.0 : 3.0;
    final out = mine ? 1.0 : -1.0;
    final turns = 0.6 + time * 3.2;
    final free = during(time, 0, 0.3);
    final from = fisher.actor.on(fisher.rod.whole);
    final along = fisher.actor.on(fisher.rod.whole, 0, 16);
    final at = mixed(
      from,
      Spot(
        x: x + out * min(1.6, time * 1.9),
        y: 0.95 + 1.1 * time - 7 * time * time,
        // Before the one in the water, and the float.
        z: 1.75 + 0.35 * during(time, 0, 0.2),
      ),
      free,
    );
    final dx = _mix(along.x - from.x, out * sin(turns), free);
    final dy = _mix(along.y - from.y, cos(turns), free);
    final dz = _mix(along.z - from.z, 0, free);
    thing
      ..stand(at, turn: atan2(dx, dz))
      ..whole.nod = atan2(sqrt(dx * dx + dz * dz), dy)
      ..shown = thing.y > level - 0.3;
    (mine ? _yourRod : _hisRod).bend(0.7 * (1 - free));
  }

  // The lines, the hooks and the float.

  void _lines(Take take, Fisher winner, Fisher loser, double side) {
    final t = take.at;
    const bites = _Lake.bites;
    const pulls = _Lake.pulls;
    final down = during(t, bites, bites + 0.12, _in);
    final nibbles = bump(t, 1.1, 1.3) * 0.07 + bump(t, 1.48, 1.7) * 0.1;
    final floats = sin(take.life * 2) * 0.02;
    _bobber.stand(
      Spot(
        x: _float.x,
        y: _float.y + floats - nibbles - down * 0.35,
        z: _float.z,
      ),
      turn: 0.4,
    );
    _bobber.shown = down < 1;
    // Under the water to the reeds, and there it is in somebody's trousers.
    final swims = during(t, pulls - 0.12, pulls + 0.5, _soft);
    final yours = mixed(
      Spot(x: _bobber.x, y: max(level, _bobber.y + 0.2), z: _bobber.z),
      rival.trousers,
      swims,
    );
    final rests =
        during(t, _Lake.above + 0.4, _Lake.above + 0.8) *
        (1 - during(t, _Lake.asks - 0.4, _Lake.asks - 0.1));
    var slack = 0.35 * (1 - down) + 0.45 * rests;
    yourLine.shown = hisLine.shown = true;
    if (t > _Lake.chosen) {
      final (back, _) = _pumps(t);
      slack =
          0.22 *
          (1 - back).clamp(0, 1) *
          during(t, _Lake.chosen, _Lake.chosen + 0.2);
    }
    // The line that wins, until the rod falls and the hook lets go.
    final winning = side < 0 ? yourLine : hisLine;
    final losing = side < 0 ? hisLine : yourLine;
    if (t < _Lake.chosen) {
      yourLine.hang(you.tip, yours, slack: slack);
      hisLine
        ..hang(rival.tip, you.trousers, slack: 0.45 * rests)
        ..shown = t > _Lake.parts - 0.5;
    } else {
      winning
        ..hang(winner.tip, loser.trousers, slack: slack)
        ..shown = t < _throws;
      _losingLine(t, floats, losing, winner, loser, side);
    }
    final hooked = t > _Lake.parts - 1;
    _hooks[0]
      ..stand(rival.trousers)
      ..shown = hooked && rival.actor.shown && (side > 0 || t < _throws);
    _hooks[1]
      ..stand(you.trousers)
      ..shown = hooked && you.actor.shown && (side < 0 || t < _throws);
  }

  /// The other line stays in the trousers of who wins, and swims beside the
  /// pier with a float on it. Until that is somebody's meal.
  void _losingLine(
    double t,
    double floats,
    Cord line,
    Fisher winner,
    Fisher loser,
    double side,
  ) {
    const twitches = _Lake.twitches;
    const tugs = _Lake.tugs;
    final lets = _Lake.heaves[1] + 0.05;
    final mine = identical(loser, you);
    // It goes down with the rod that fell, and comes loose under the water.
    final swims = during(t, lets + 0.55, lets + 1.1);
    final place = Spot(x: side * 1.95, y: level + 0.06, z: 1.75);
    final dips =
        bump(t, twitches, twitches + 0.22) +
        bump(t, twitches + 0.4, twitches + 0.56) +
        bump(t, twitches + 0.6, twitches + 0.78);
    final under = during(t, tugs - 0.1, tugs, _in);
    final end = swims < 1
        ? mixed(
            t < lets
                ? loser.tip
                : (mine ? _yourRod : _hisRod).tipOn(_dropped[mine ? 0 : 1]),
            Spot(x: place.x, y: level, z: place.z),
            swims,
          )
        : Spot(
            x: place.x - side * under * 1.2,
            y: place.y + floats + 0.2 - dips * 0.12 - under * 0.4,
            z: place.z,
          );
    line
      ..hang(
        winner.trousers,
        end,
        slack: 0.5 * during(t, lets, lets + 0.4) * (1 - under),
      )
      ..shown = winner.actor.shown;
    if (t < lets + 0.9) return;
    _bobber
      ..stand(
        Spot(
          x: place.x,
          y:
              place.y +
              floats -
              dips * 0.14 -
              under * 0.4 -
              0.3 * (1 - during(t, lets + 0.9, lets + 1.15, _over)),
          z: place.z,
        ),
        turn: 0.4,
      )
      ..shown = under < 1;
  }

  // The lake.

  double _shape = 0;
  Spot _shapeAt = _float;

  void _wet(Take take, Actor loser, double side) {
    final t = take.at;
    const bites = _Lake.bites;
    const pulls = _Lake.pulls;
    const tugs = _Lake.tugs;
    const splash = _Lake.splash;
    final beside = Spot(x: side * 1.95, y: level + 0.01, z: 1.75);
    Spot on(double x, [double z = 0.95]) => Spot(x: x, y: level + 0.01, z: z);
    final float = on(_float.x, _float.z);
    for (final (since, at, wide) in [
      (0.4, float, 0.9),
      (1.12, float, 0.8),
      (1.5, float, 1.0),
      (bites, float, 1.5),
      // It swims to the reeds.
      (pulls - 0.02, on(-0.6, 0), 0.6),
      (pulls + 0.1, on(-0.2, 0.3), 0.6),
      (pulls + 0.22, on(0.2, 0.5), 0.7),
      (_Lake.heaves[1] + 0.7, on(-side * 1.7), 1.8),
      for (final heave in _Lake.heaves.skip(2)) ...[
        (heave + 0.08, on(side * (_hauled(heave) - 3.3)), 1.1),
        (heave + 0.4, on(side * (_hauled(heave + 0.4) - 3.3)), 1.2),
      ],
      (_Lake.flies, on(side * 1.3), 2.2),
      (_Lake.twitches, beside, 0.7),
      (_Lake.twitches + 0.4, beside, 0.6),
      (_Lake.twitches + 0.62, beside, 0.8),
      (tugs, beside, 1.2),
      (splash - 0.15, on(side * 1.1), 2.2),
      (splash + 0.05, on(side * 1.9), 2.4),
      (splash + 0.45, on(side * 1.5), 2.6),
    ]) {
      _rings.addAll(Ring.after(t, since, at, wide: wide));
    }
    for (final (i, (since, at, up)) in [
      (bites + 0.02, float, 2.6),
      (pulls + 0.1, on(-0.2, 0.3), 1.8),
      (_entersWater - 0.05, on(-side * 1.9), 4.6),
      (_Lake.heaves[2] + 0.08, on(-side * 1.2), 2.6),
      (_Lake.heaves[3] + 0.08, on(-side * 0.1), 2.6),
      (_Lake.heaves[4] + 0.08, on(side * 0.9), 2.6),
      (_Lake.flies, on(side * 1.4), 5.0),
      (tugs, beside, 2.2),
      (splash - 0.15, on(side * 1.1), 5.0),
      (splash - 0.1, on(side * 1.5), 5.6),
      (splash + 0.02, on(side * 2.0), 5.2),
      (splash + 0.05, on(side * 1.7), 6.0),
    ].indexed) {
      _splashes[i % _splashes.length].fly(
        t,
        since,
        at,
        up: up,
        floor: level,
        water: true,
      );
    }
    // Something of four blocks was waiting for this.
    _shape =
        during(t, tugs - 0.45, tugs - 0.05) *
        (1 - during(t, splash + 0.1, splash + 0.7));
    _shapeAt = Spot(
      x:
          side *
          (_mix(-2.5, 2.2, during(t, tugs - 0.45, tugs + 0.1, _out)) -
              3.4 * during(t, tugs + 0.1, splash + 0.6)),
      y: level + 0.005,
      z: 1.75,
    );
    // Somebody had a hat.
    final comes = splash + 0.3;
    if (t < comes) return;
    _hat
      ..stand(
        Spot(
          x: side * 1.75,
          y: level - 0.42 + 0.35 * during(t, comes, comes + 0.3, _over),
          z: 1.3,
        ),
        turn: 0.5 + t * 0.4,
      )
      ..whole.nod = 0
      ..roll = sin(take.life * 2.4) * 0.09
      ..shown = true;
  }

  void _reedsMove(Take take, Actor loser) {
    final t = take.at;
    final life = take.life;
    const parts = _Lake.parts;
    final shakes =
        during(t, _Lake.pulls + 0.35, _Lake.pulls + 0.5) *
        (1 - during(t, parts, parts + 0.4));
    final pulled = _pulled(take).abs();
    final over = _Lake.heaves[1];
    final skims = t > over && t < _Lake.lands;
    for (final (i, reed) in _reeds.indexed) {
      final Spot(:x, :z) = reed.root;
      // The line mows down what stands before it, and it goes under.
      final before = z > 0.8;
      final flat = before
          ? 1.4 * during(t, over + x.abs() * 0.05, over + 0.35, _out)
          : 0.0;
      final sinks = before ? during(t, over + 0.35, over + 1.1) : 0.0;
      final near = skims
          ? exp(-pow(max(0, (loser.x - x).abs() - 0.5) / 0.5, 2) * 1.0)
          : 0.0;
      // It goes through them as a wave, so none runs into the next.
      final wave = x * 0.9 + z * 0.6;
      final sways = sin(life * 1.3 + wave) * 0.035;
      final shivers = sin(life * 19 + wave) * 0.05 * shakes * (0.3 + pulled);
      reed.bend((late) {
        final pushed = _pushed.of(i, t - late);
        return (
          x: pushed.x + sways + shivers,
          z: pushed.z + (before ? flat + near : -near),
        );
      }, sinks: sinks);
    }
  }

  // The camera.

  @override
  double titled(Take take) {
    final t = take.at;
    // Who flies goes right through where it is.
    final flies = t > _Lake.flies - 0.9 && t < _Lake.lands + 0.7;
    return t > _Lake.lettered && t < _Lake.twitches - 0.4 && !flies ? 0.24 : 0;
  }

  @override
  List<Thing> whoMatters(Take take) {
    final t = take.at;
    if (t < _Lake.races) return [you.actor];
    // Along the line there is nobody.
    if (t < _Lake.parts + 0.9) return const [];
    if (t < _Lake.parts + 2.4) return [rival.actor];
    if (t < _Lake.chosen) return [you.actor, rival.actor];
    final (winner, caught) = take.chosen == 0 ? (you, rival) : (rival, you);
    return [
      if (t < _Lake.tugs + 0.4) winner.actor,
      if (t > _Lake.heaves[1] && t < _Lake.twitches - 0.5) caught.actor,
    ];
  }

  static const pier = Shot(
    eye: Spot(x: -0.4, y: 0.3, z: 6.6),
    look: Spot(x: -2.5, y: 0.7, z: 0.6),
    wide: 0.44,
    high: 0.33,
  );

  /// Over the lake, along the line.
  static const _lake = Shot(
    eye: Spot(x: -2.6, y: 0.55, z: 3.4),
    look: Spot(x: 1, y: 0.35, z: 0.9),
    wide: 0.55,
    high: 0.4,
  );
  static const _along = Shot(
    eye: Spot(x: -1.5, y: 0.45, z: 1.5),
    look: Spot(x: 2.6, y: 0.75, z: 1),
    wide: 0.6,
    high: 0.42,
  );
  static const _through = Shot(
    eye: Spot(x: 0.9, y: 0.75, z: 1.8),
    look: Spot(x: 3.7, y: 1.1, z: 0.9),
    wide: 0.68,
    high: 0.52,
  );

  /// Further back, on the way around who is there.
  static const _around = Shot(
    eye: Spot(x: 3.3, y: 1.7, z: 5.6),
    look: Spot(x: 3.4, y: 1.05, z: 0.9),
    wide: 0.55,
    high: 0.38,
  );

  /// The one with the boots, and far away at the other end of the line a hat.
  static const other = Shot(
    eye: Spot(x: 4.9, y: 1.45, z: 4.8),
    look: Spot(x: 1.3, y: 1.05, z: 0.8),
    wide: 0.6,
    high: 0.36,
  );
  static const _near = Shot(
    eye: Spot(x: 0, y: 1.5, z: 9.4),
    look: Spot(x: 0, y: 1, z: 0.4),
    wide: 0.5,
    high: 0.24,
  );
  static const _both = Shot(
    eye: Spot(x: 0, y: 3.1, z: 11.2),
    look: Spot(x: 0, y: 1.05, z: 0),
    wide: 0.47,
    high: 0.27,
  );

  /// Where the camera is, before anything knocks it.
  Shot _shotAt(double t, double side) {
    const races = _Lake.races;
    const parts = _Lake.parts;
    const above = _Lake.above;
    const chosen = _Lake.chosen;
    const calm = Curves.easeInOutSine;
    // Who reels has the picture first, and then the other comes into it.
    final reels = Shot(
      eye: Spot(x: side * 2.9, y: 1.25, z: 7.2),
      look: Spot(x: side * 2.9, y: 1.25, z: 0.9),
      wide: 0.4,
      high: 0.33,
    );
    final comes = during(t, _Lake.heaves[1] + 0.3, _Lake.flies + 0.2, _even);
    final reach = _mix(4.9, 3.1, comes);
    final crossing = Shot(
      eye: Spot(x: side * (4.9 - reach), y: 1.7, z: 1 + reach / 0.47),
      look: Spot(x: side * (4.9 - reach), y: _mix(1.1, 0.8, comes), z: 0.9),
      wide: 0.46,
      high: 0.34,
    );
    final throws = Shot(
      eye: Spot(x: side * 2.5, y: 1.5, z: 8.4),
      look: Spot(x: side * 2.5, y: 2.1, z: 0.9),
      wide: 0.42,
      high: 0.34,
    );
    final prize = Shot(
      eye: Spot(x: side * 3.0, y: 1.4, z: 8.2),
      look: Spot(x: side * 3.0, y: 1.75, z: 0.9),
      wide: 0.38,
      high: 0.34,
    );
    final last = Shot(
      eye: Spot(x: side * 2.5, y: 1.8, z: 8.4),
      look: Spot(x: side * 2.4, y: 0.75, z: 1),
      wide: 0.38,
      high: 0.34,
    );
    var at = pier;
    for (final (from, to, shot, curve) in [
      (races - 0.2, races + 1.4, _lake, calm),
      (races + 1.2, parts - 0.4, _along, calm),
      (parts - 0.2, parts + 0.9, _through, calm),
      (parts + 0.9, parts + 1.8, _around, calm),
      (parts + 1.5, parts + 2.6, other, calm),
      (above - 0.1, above + 0.8, _near, calm),
      (above + 2.4, _Lake.asks, _both, calm),
      (chosen, chosen + 0.55, reels, calm),
      (_Lake.heaves[1] - 0.25, _Lake.heaves[1] + 0.4, crossing, calm),
      (_Lake.flies - 0.3, _Lake.flies + 0.4, throws, calm),
      (_Lake.lands, _Lake.trophy + 0.3, prize, calm),
      (_Lake.twitches - 0.5, _Lake.twitches + 0.1, last, calm),
    ]) {
      at = Shot.between(at, shot, during(t, from, to, curve));
    }
    return at;
  }

  void _camera(Take take, double side) {
    final t = take.at;
    const races = _Lake.races;
    const chosen = _Lake.chosen;
    wideness =
        during(t, races - 0.2, races + 0.4) *
            (1 - during(t, _Lake.asks - 0.4, _Lake.asks)) +
        during(t, chosen, chosen + 0.5) *
            (1 - during(t, _Lake.splash, _Lake.splash + 0.4));
    final at = _shotAt(t, side);
    final knock =
        shake(t, _Lake.pulls) * 0.03 +
        shake(t, _Lake.lands) * 0.05 +
        shake(t, _Lake.publishes) * 0.03 +
        shake(t, _Lake.splash) * 0.05;
    final slow = sin(take.life * 0.4) * 0.05;
    shot = Shot(
      eye: Spot(x: at.eye.x + slow, y: at.eye.y + knock, z: at.eye.z),
      look: Spot(x: at.look.x, y: at.look.y + knock * 0.5, z: at.look.z),
      wide: at.wide,
      high: at.high,
    );
  }

  @override
  void paint(Easel easel, Take take) {
    easel
      ..sky(_sky, take.life)
      ..blocks(blocks, layer: _shore)
      ..haze(StoryColors.eveningLow, 0.24)
      ..blocks(blocks, layer: _under)
      ..water(_water, take.life)
      ..glitter(
        level,
        take.life,
        StoryColors.eveningSun,
        0.5,
        x: 0.6,
        from: -15,
        to: -1.5,
      )
      ..deep(_shapeAt, 4.4, _shape)
      ..rings(_rings)
      ..blocks(blocks, layer: _piers)
      ..shadows([you.actor, rival.actor, _bucket])
      ..motes(
        take.life,
        const Spot(x: 0, y: -0.8, z: 0.5),
        StoryColors.warmMote,
        0.7,
        wide: 7,
        count: 24,
      )
      ..players(things, above: level);
  }

  @override
  void write(Easel easel, Take take) {
    final t = take.at;
    // Who else edits changes the last word, and it lands again.
    const from = _Lake.lettered - 0.1;
    const until = _Lake.twitches;
    t < _Lake.publishes
        ? easel.title(
            "BIGGEST FISH",
            at: t,
            from: from,
            until: until,
            high: 0.14,
          )
        : easel.title(
            "BIGGEST CATCH",
            at: t,
            from: _Lake.publishes,
            until: until,
            high: 0.14,
          );
  }
}
