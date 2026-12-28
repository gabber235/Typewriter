part of "../story.dart";

/// Somebody has the biggest fish of their life on the hook, and so has somebody
/// on the other side of the lake. It shows a cutscene with a camera that
/// travels, and a teammate who changes the story while it runs.
class TheBigOne extends Tale {
  const TheBigOne();

  // When everything happens, in seconds.
  static const bites = 1.9;
  static const pulls = 3.0;
  static const falls = 4.5;
  static const races = 6.0;
  static const parts = 9.3;
  static const above = 14.0;
  static const asks = 17.0;
  static const chosen = 22.0;
  static const flies = 22.9;
  static const lettered = 24.3;
  static const publishes = 26.9;
  static const lands = 27.8;
  static const trophy = 28.7;
  static const twitches = 31.4;
  static const tugs = 32.2;

  @override
  String get name => "The big one";
  @override
  double get ends => 33.6;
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
    "The flight": flies,
    "The new title": publishes - 1.4,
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
      above: Spot(x: -3.9, y: 2.75, z: 0.9),
      tail: 0.4,
    ),
    Line(
      _hat,
      from: parts + 1.1,
      until: above - 0.1,
      above: Spot(x: 3.9, y: 2.3, z: 0.9),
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
    From(parts + 1.1, TypewriterAct.writing),
    From(above, TypewriterAct.thinking),
    From(asks, TypewriterAct.pointingRight),
    From(chosen, TypewriterAct.idle),
    From(lettered - 0.6, TypewriterAct.writing),
    From(publishes, TypewriterAct.succeeded),
    From(trophy + 0.4, TypewriterAct.proud),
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
      parts + 0.9,
      (clock) => _DialogueCard(
        clock,
        speaker: "Rival",
        portrait: "rival front",
        text: _hat,
        said: parts + 2.1,
      ),
    ),
    From(
      asks - 1.4,
      (clock) =>
          _OptionsCard(clock, title: "Choose a winner", question: question),
    ),
    From(
      lettered - 0.9,
      (clock) => _TitleCard(
        clock,
        before: "BIGGEST ",
        first: "FISH",
        second: "CATCH",
        writes: lettered - 0.7,
        written: lettered,
        takes: lettered + 0.9,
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

  // The set.

  static const _level = -1.125;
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
          if (z > -16 + (_dice(x, 0, 401) * 2).floor()) (x, z),
    ],
    level: _level,
    clear: 0,
    shade: StoryColors.eveningWater,
  );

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
    for (final (x, z, high) in const [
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
      layer: (x, y, z) => z < -10 ? _shore : (y < -1 ? _under : _piers),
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
  late final _yourLine = Cord(pixels);
  late final _hisLine = Cord(pixels);
  late final _stool = stool(pixels);
  late final _bucket = bucket(pixels);
  late final _splashes = [
    for (var i = 0; i < 5; i++) Burst(pixels, "spray", count: 16, shines: 0.3),
  ];
  static const _reedsAt = [
    (0.1, -0.55, 3),
    (0.75, -0.2, 2),
    (0.2, 0.35, 2),
    (0.95, 0.55, 3),
    (0.35, 1.2, 3),
    (1.15, 1.35, 3),
    (0.7, 0.85, 3),
    (0.5, -1.3, 3),
    (-0.5, -1.7, 2),
    (1.5, -1.5, 2),
  ];
  late final _reeds = [
    for (final (_, _, high) in _reedsAt) plant(pixels, "reed", high: high),
  ];

  @override
  List<Thing> get things => [
    _stool,
    _bucket,
    _bobber,
    _yourLine,
    _hisLine,
    ..._reeds,
    you.actor,
    rival.actor,
    _hat,
    ..._splashes,
  ];

  // Where everybody is.

  static const _yours = Spot(x: -3.7, y: 0, z: 0.9);
  static const _his = Spot(x: 3.7, y: 0, z: 0.9);
  static const _float = Spot(x: -0.95, y: _level + 0.06, z: 0.85);
  static const double _toLake = 0.9;

  // What has a hook in it, and what is on it.
  Spot _yourHook = _float;
  final _rings = <Ring>[];

  @override
  void play(Take take) {
    final t = take.at;
    for (final splash in _splashes) {
      splash.rest();
    }
    light = Light(
      lamps: [_sun],
      strengths: const [1.15],
      air: 0.8,
      tint: StoryColors.eveningAir,
    );
    _fish(take);
    final (winner, loser) = take.chosen == 0
        ? (you.actor, rival.actor)
        : (rival.actor, you.actor);
    _fly(t, winner, loser, side: take.chosen == 0 ? -1 : 1);
    _wearHat(t, take.chosen);
    you.actor.show();
    rival.actor.show();
    _things(take);
    _camera(take);
  }

  /// How somebody stands who holds a rod: with the arm ahead, or bent backwards
  /// with everything they have.
  static const _waits = Pose(rightArm: Bend(-1.05), leftArm: Bend(-0.95, 0.25));
  static const _digsIn = Pose(
    rightArm: Bend(-1.55),
    leftArm: Bend(-1.5, 0.3),
    body: Bend(-0.32),
    leftLeg: Bend(-0.5),
    rightLeg: Bend(-0.2),
    head: Bend(0.1),
  );

  void _fish(Take take) {
    final t = take.at;
    final lifts = sin(take.life * 9) * 0.05;
    you.actor
      ..enter(take, _yours, turn: _toLake, pose: _waits)
      ..pose(0.1, 0.8, Pose.head(down: 0.3))
      ..pose(_Lake.bites, _Lake.bites + 0.15, Pose.head(down: 0.1), _out)
      ..feel(_Lake.bites, Mood.amazed)
      ..pose(_Lake.pulls - 0.2, _Lake.pulls + 0.05, _digsIn, _out)
      ..feel(_Lake.pulls, Mood.scared)
      ..talk(_Lake.pulls + 0.4, _Lake.pulls + 1.4);
    rival.actor
      ..enter(take, _his, turn: -_toLake, pose: _digsIn, mood: Mood.fierce)
      ..talk(_Lake.parts + 1.1, _Lake.parts + 2.4);
    if (t > _Lake.pulls && t < _Lake.above + 0.3) {
      you.actor.body.nod += lifts;
      rival.actor.body.nod -= lifts;
      you.actor.x += lifts * 0.6;
      rival.actor.x += lifts * 0.6;
    }
    // Both look down at their trousers, and then at each other.
    for (final (actor, other) in [(you.actor, -1.0), (rival.actor, 1.0)]) {
      actor
        ..pose(
          _Lake.above + 0.2,
          _Lake.above + 0.6,
          const Pose(body: Bend(0), leftLeg: Bend(0), rightLeg: Bend(0)),
        )
        ..feel(_Lake.above + 0.2, Mood.calm)
        ..pose(_Lake.above + 0.8, _Lake.above + 1.05, Pose.head(down: 0.75))
        ..pose(_Lake.above + 1.7, _Lake.above + 1.95, Pose.head())
        ..feel(_Lake.above + 1.75, Mood.amazed)
        ..pose(
          _Lake.asks - 0.2,
          _Lake.asks + 0.2,
          const Pose(rightLeg: Bend(-0.45), body: Bend(-0.12)),
        )
        ..feel(_Lake.asks, Mood.fierce)
        ..glance(_Lake.asks + 0.6, side: -other)
        ..glance(_Lake.asks + 2.6);
    }
  }

  /// The one who loses goes feet first over the lake, into the arms of the
  /// other. The [side] is that of the winner.
  void _fly(double t, Actor winner, Actor loser, {required double side}) {
    if (t < _Lake.chosen) return;
    winner
      ..pose(_Lake.chosen + 0.1, _Lake.chosen + 0.5, _digsIn)
      ..pose(
        _Lake.flies - 0.15,
        _Lake.flies + 0.1,
        const Pose(
          rightArm: Bend(-2.7),
          leftArm: Bend(-2.5, 0.3),
          body: Bend(-0.2),
        ),
        _out,
      )
      ..turnTo(_Lake.lands - 0.7, _Lake.lands - 0.2, 0)
      ..pose(_Lake.lands - 0.7, _Lake.lands - 0.2, Pose.rests)
      ..pose(_Lake.lands - 0.7, _Lake.lands - 0.2, Pose.arms(-1.45, 0.12))
      ..feel(_Lake.lands - 1.2, Mood.amazed)
      ..pose(
        _Lake.trophy - 0.05,
        _Lake.trophy + 0.4,
        Pose.arms(-3.05, 0.05),
        _over,
      )
      ..feel(_Lake.trophy, Mood.proud);
    if (t < _Lake.flies) {
      loser
        ..feel(_Lake.chosen + 0.4, Mood.scared)
        ..x += side * during(t, _Lake.flies - 0.4, _Lake.flies, _in) * 0.4;
      return;
    }
    final go = during(t, _Lake.flies, _Lake.lands, _even);
    // On his back in the air, feet towards the winner.
    final over = during(t, _Lake.flies, _Lake.flies + 0.9) * pi / 2 * side;
    final tugged = during(t, _Lake.tugs, _Lake.tugs + 0.8, _in);
    final from = side < 0 ? _his : _yours;
    final to = side < 0 ? _yours : _his;
    // As high as the arms go, for everybody to see.
    final lifted = during(t, _Lake.trophy, _Lake.trophy + 0.45, _over);
    final settles = shake(t, _Lake.lands, speed: 17, lasts: 0.7) * 0.12;
    loser
      ..turn = during(t, _Lake.flies, _Lake.flies + 0.5) == 1
          ? 0
          : loser.turn * (1 - during(t, _Lake.flies, _Lake.flies + 0.5))
      ..float(
        Spot(
          x: _mix(from.x + side * 0.4, to.x, go) - side * tugged * 3,
          y:
              _mix(0.95, 1.18, go) +
              sin(go * pi) * 2.3 -
              settles +
              lifted * 1.36 -
              tugged * 3.4,
          z: _mix(0.9, 1.72, go) - lifted * 0.7,
        ),
        over + sin(t * 5) * 0.12 * (1 - go),
      )
      ..feel(_Lake.flies, Mood.scared)
      ..feel(_Lake.lands + 0.4, Mood.doubting)
      ..pose(
        _Lake.flies,
        _Lake.flies + 0.3,
        Pose(
          leftArm: Bend(-0.3, -1.1 + sin(t * 9) * 0.3 * (1 - go)),
          rightArm: const Bend(-1.2, 0.3),
          leftLeg: Bend(sin(t * 8) * 0.3 * (1 - go)),
          rightLeg: Bend(-sin(t * 8) * 0.3 * (1 - go)),
          head: const Bend(0),
          body: const Bend(0),
        ),
      )
      ..pose(
        _Lake.lands - 0.3,
        _Lake.lands + 0.1,
        const Pose(leftArm: Bend(0, -0.1), rightArm: Bend(-2.95, 0.1)),
      )
      ..feel(_Lake.tugs - 0.5, Mood.amazed);
    winner
      ..y -= settles
      ..feel(_Lake.tugs - 0.4, Mood.scared)
      ..x -= side * tugged * 2.6
      ..y -= tugged * 2.6
      ..roll = side * tugged * 1.1;
  }

  /// The hat of who loses stays behind for a moment, and finds the other head.
  void _wearHat(double t, int chosen) {
    final worn = you.actor.head.boxes.skip(1);
    final off = chosen == 1 && t > _Lake.flies;
    for (final box in worn) {
      box.shown = !off;
    }
    _hat.shown = off;
    if (!off) return;
    final from = Spot(x: _yours.x + 0.15, y: 1.55, z: _yours.z);
    final head = rival.actor.on(rival.actor.head);
    final goes = during(t, _Lake.flies + 0.9, _Lake.trophy + 0.5, _soft);
    final at = mixed(from, head, goes);
    _hat
      ..stand(
        Spot(
          x: at.x,
          y: at.y + sin(goes * pi) * 2.1,
          z: at.z + sin(goes * pi) * 0.5,
        ),
        turn: rival.actor.turn * goes + goes * 4 * pi,
      )
      ..roll = sin(t * 5) * 0.2 * sin(goes * pi) + rival.actor.roll * goes;
  }

  void _things(Take take) {
    final t = take.at;
    final life = take.life;
    final tumbles = during(t, _Lake.falls, _Lake.falls + 0.75, _in);
    _stool
      ..stand(
        Spot(
          x: -4.9 + bump(t, _Lake.falls - 0.3, _Lake.falls + 0.4) * 0.2,
          y: -tumbles * 1.5,
          z: 1.55 + during(t, _Lake.falls - 0.3, _Lake.falls + 0.5) * 1.1,
        ),
        turn: 0.3,
      )
      ..roll = -during(t, _Lake.falls - 0.3, _Lake.falls + 0.7, _in) * 1.9
      ..shown = tumbles < 1;
    _bucket.stand(const Spot(x: -6.1, y: 0, z: 1.3), turn: 0.2);
    // The float, which is gone in one pull.
    final down = during(t, _Lake.bites, _Lake.bites + 0.12, _in);
    final nibbles = bump(t, 0.9, 1.1) * 0.07 + bump(t, 1.35, 1.6) * 0.1;
    _bobber
      ..stand(
        Spot(
          x: _float.x + down * 0.2,
          y: _float.y + sin(life * 2) * 0.02 - nibbles - down * 0.35,
          z: _float.z,
        ),
        turn: 0.4,
      )
      ..shown = down < 1;
    _rings.clear();
    void ring(double since, Spot at, {double wide = 1.3, double lasts = 1.3}) {
      final k = (t - since) / lasts;
      if (k <= 0 || k >= 1) return;
      _rings.add(
        Ring(
          at: Spot(x: at.x, y: _level + 0.01, z: at.z),
          wide: 0.15 + _out.transform(k) * wide,
          seen: 0.75 * (1 - k),
        ),
      );
    }

    for (final since in const [
      0.2,
      0.95,
      1.4,
      _Lake.bites,
      _Lake.bites + 0.2,
    ]) {
      ring(since, _float);
    }
    if (t > _Lake.bites && t < _Lake.races + 2) {
      for (var i = 0; i < 6; i++) {
        ring(_Lake.bites + 0.5 + i * 0.55, _float, wide: 0.7, lasts: 0.8);
      }
    }
    const stoolAt = Spot(x: -4.7, y: _level, z: 2.65);
    ring(_Lake.falls + 0.7, stoolAt, wide: 1.6);
    _splashes[0].fly(t, _Lake.bites + 0.02, _float, up: 2.6, floor: _level);
    _splashes[1].fly(t, _Lake.falls + 0.7, stoolAt, up: 3.4, floor: _level);
    final side = take.chosen == 0 ? -1.0 : 1.0;
    for (var i = 0; i < 3; i++) {
      final at = Spot(x: side * (1.6 - i * 0.8), y: _level, z: 1.6);
      ring(_Lake.tugs + 0.6 + i * 0.1, at, wide: 2);
      _splashes[2 + i].fly(
        t,
        _Lake.tugs + 0.55 + i * 0.1,
        at,
        up: 5,
        floor: _level,
      );
    }
    // The line of who lives in the reeds.
    final apart =
        during(t, _Lake.parts - 0.6, _Lake.parts + 0.3) *
        (1 - during(t, _Lake.above - 0.2, _Lake.above + 0.5));
    for (final (i, clump) in _reeds.indexed) {
      final (x, z, _) = _reedsAt[i];
      final front = z > 0.2;
      clump
        ..stand(
          Spot(x: x, y: _level - 0.05, z: z),
          turn: i * 0.7,
        )
        ..roll =
            sin(life * 1.3 + i) * 0.03 +
            (t > _Lake.pulls && t < _Lake.above ? sin(life * 21 + i) * 0.03 : 0)
        ..x += apart * (i.isEven ? 0.2 : -0.5)
        ..y -= apart * 0.9
        ..z += apart * (front ? 1.3 : -0.9);
    }
    _yourLine.hang(you.tip, _yourHook, slack: t < _Lake.bites ? 0.35 : 0);
    _hisLine
      ..hang(rival.tip, you.trousers)
      ..shown = t > _Lake.parts - 0.5;
    // What is on the hook hides in the reeds, until the camera is among them.
    final hides = t < _Lake.parts - 0.9;
    rival.actor.shown = !hides;
    _yourHook = hides
        ? mixed(
            Spot(x: _bobber.x, y: _bobber.y + 0.2, z: _bobber.z),
            Spot(x: 0.75, y: 0.15 + sin(life * 17) * 0.05, z: 0.75),
            during(t, _Lake.pulls - 0.15, _Lake.pulls + 0.1, _out),
          )
        : rival.trousers;
  }

  // The camera.

  static const pier = Shot(
    eye: Spot(x: -0.2, y: 0.15, z: 6.4),
    look: Spot(x: -2.6, y: 0.55, z: 0.6),
    wide: 0.44,
    high: 0.33,
  );
  static const _start = Shot(
    eye: Spot(x: -5.4, y: 1.5, z: 2.9),
    look: Spot(x: 0.7, y: 0.5, z: 0.7),
    wide: 0.6,
    high: 0.42,
  );
  static const _along = Shot(
    eye: Spot(x: -0.6, y: 0.35, z: 1.3),
    look: Spot(x: 3, y: 0.75, z: 0.85),
    wide: 0.62,
    high: 0.44,
  );
  static const other = Shot(
    eye: Spot(x: 1.05, y: 0.55, z: 3.5),
    look: Spot(x: 3.35, y: 1.05, z: 0.8),
    wide: 0.55,
    high: 0.42,
  );
  static const _both = Shot(
    eye: Spot(x: 0, y: 3.1, z: 11.2),
    look: Spot(x: 0, y: 1.05, z: 0),
    wide: 0.47,
    high: 0.27,
  );

  void _camera(Take take) {
    final t = take.at;
    wideness =
        during(t, _Lake.races - 0.2, _Lake.races + 0.4) *
            (1 - during(t, _Lake.asks - 0.4, _Lake.asks)) +
        during(t, _Lake.flies - 0.3, _Lake.flies + 0.3) *
            (1 - during(t, _Lake.tugs, _Lake.tugs + 0.5));
    final flight = during(t, _Lake.flies, _Lake.lands, Curves.easeInOutSine);
    final side = take.chosen == 0 ? -1.0 : 1.0;
    final prize = Shot(
      eye: Spot(x: side * 3.4, y: 1.4, z: 8.2),
      look: Spot(x: side * 3.4, y: 1.95, z: 0.9),
      wide: 0.38,
      high: 0.33,
    );
    final follows = Shot(
      eye: Spot(x: -side * (3.2 - 6.2 * flight), y: 1.1, z: 8.2),
      look: Spot(
        x: -side * (2.8 - 5.8 * flight),
        y: 1.5 + sin(flight * pi) * 1.3,
        z: 0.9,
      ),
      wide: 0.5,
      high: 0.36,
    );
    var at = Shot.between(
      pier,
      _start,
      during(t, _Lake.races - 0.25, _Lake.races + 0.7),
    );
    at = Shot.between(
      at,
      _along,
      during(t, _Lake.races + 0.6, _Lake.parts - 0.3, Curves.easeInOutQuad),
    );
    at = Shot.between(at, other, during(t, _Lake.parts - 0.2, _Lake.parts + 1));
    at = Shot.between(
      at,
      _both,
      during(t, _Lake.above - 0.2, _Lake.above + 0.6),
    );
    at = Shot.between(
      at,
      follows,
      during(t, _Lake.chosen + 0.1, _Lake.flies + 0.4),
    );
    at = Shot.between(
      at,
      prize,
      during(t, _Lake.lands - 0.3, _Lake.trophy + 0.3),
    );
    final knock =
        shake(t, _Lake.pulls) * 0.03 +
        shake(t, _Lake.lands) * 0.05 +
        shake(t, _Lake.publishes) * 0.03;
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
        _level,
        take.life,
        StoryColors.eveningSun,
        0.5,
        x: 0.6,
        from: -15,
        to: -1.5,
      )
      ..rings(_rings)
      ..blocks(blocks, layer: _piers)
      ..shadows([you.actor, rival.actor, _stool, _bucket])
      ..motes(
        take.life,
        const Spot(x: 0, y: -0.8, z: 0.5),
        StoryColors.warmMote,
        0.7,
        wide: 7,
        count: 24,
      )
      ..players(things);
  }

  @override
  void write(Easel easel, Take take) {
    final t = take.at;
    // Who else edits changes the last word, and it lands again.
    const from = _Lake.lettered - 0.1;
    const until = _Lake.tugs + 0.2;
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
