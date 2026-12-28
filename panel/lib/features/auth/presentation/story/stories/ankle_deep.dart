part of "../story.dart";

/// Somebody who could be anywhere in the world does not dare to cross a brook of
/// two blocks. It shows that what one player did can change the world for them
/// alone.
class AnkleDeep extends Tale {
  const AnkleDeep();

  // When everything happens, in seconds.
  static const dips = 0.8;
  static const recoil = 1.55;
  static const annComes = 3.3;
  static const looks = 5.1;
  static const gapes = 5.5;
  static const wants = 7.5;
  static const asks = 8.6;
  static const chosen = 13.6;
  static const helps = 14.0;
  static const crosses = 15.7;
  static const across = 17.1;
  static const trusts = 18.5;
  static const picnic = 19.4;
  static const lettered = 21.0;
  static const boComes = 23.4;
  static const splits = 25.6;
  static const squints = 26.4;
  static const boGoes = 28.3;
  static const longs = 30.1;
  static const jumps = 31.0;
  static const panics = 32.2;

  @override
  String get name => "Ankle deep";
  @override
  double get ends => 34;
  @override
  double get rests => 26.9;
  @override
  Curtain get curtain => const PixelCurtain([
    StoryColors.violet,
    StoryColors.violetDark,
    StoryColors.violetLight,
  ]);
  @override
  Shot get talks => MeadowScene.wide;

  @override
  Map<String, double> get moments => const {
    "The beginning": 0,
    "Too deep": recoil,
    "Do not look": looks - 0.3,
    "The answers": asks + 0.4,
    "The way over": helps,
    "The picnic": picnic - 0.4,
    "Bo comes along": boComes + 0.6,
    "Just grass": squints,
    "The dandelion": longs,
  };

  static const _deep = "Too deep.";
  static const _look = "Don't look.";

  @override
  Question get question => const Question(
    ["Lay down dirt!", "Wear a pumpkin!"],
    from: asks,
    until: chosen,
  );

  @override
  List<Line> get lines => const [
    Line(
      _deep,
      from: recoil + 0.5,
      until: annComes + 0.9,
      above: Spot(x: -3.4, y: 3.05, z: 1.4),
    ),
    Line(
      _look,
      from: gapes + 0.35,
      until: wants,
      above: Spot(x: -3.4, y: 3.05, z: 1.4),
    ),
    // Which of the two depends on the answer, and both mean thank you.
    Line(
      "Dry!",
      other: "Nice face.",
      from: across + 0.1,
      until: trusts,
      above: Spot(x: 1.4, y: 3.05, z: 0.9),
    ),
    Line(
      "Just grass.",
      from: squints + 0.1,
      until: boGoes + 0.2,
      above: Spot(x: 0.35, y: 2.2, z: 2.2),
      seen: MeadowScene.party,
    ),
  ];

  @override
  List<From<TypewriterAct>> get acts => const [
    From(0, TypewriterAct.idle),
    From(recoil, TypewriterAct.writing),
    From(annComes, TypewriterAct.idle),
    From(gapes, TypewriterAct.surprised),
    From(wants, TypewriterAct.thinking),
    From(asks, TypewriterAct.pointingRight),
    From(chosen, TypewriterAct.writing),
    From(across, TypewriterAct.idle),
    From(trusts, TypewriterAct.succeeded),
    From(picnic + 0.6, TypewriterAct.proud),
    From(boComes, TypewriterAct.idle),
    From(splits, TypewriterAct.surprised),
    From(squints + 0.6, TypewriterAct.pointingUp),
    From(longs, TypewriterAct.idle),
    From(panics - 0.2, TypewriterAct.hiding),
  ];

  static String _trust(double at) => at >= trusts ? "1" : "0";

  @override
  List<From<CardBuilder>> get cards => [
    From(
      0,
      (clock) => _FieldsCard(
        clock,
        kind: _Kind.stored,
        icon: Icons.favorite_border_rounded,
        title: "trust(player)",
        fields: [
          _Value("Ann", (at) => "0", portrait: "ann front"),
          _Value("Bo", (at) => "0", portrait: "bo front"),
        ],
      ),
    ),
    From(
      looks,
      (clock) => _DialogueCard(
        clock,
        speaker: "Loom",
        portrait: "loom portrait",
        text: _look,
        said: gapes + 1,
      ),
    ),
    From(
      wants + 0.3,
      (clock) => _OptionsCard(clock, title: "Help Loom", question: question),
    ),
    From(
      chosen + 0.3,
      (clock) => _ActionCard(
        clock,
        icon: clock.chosen == 0
            ? Icons.layers_outlined
            : Icons.sentiment_very_satisfied_outlined,
        title: clock.chosen == 0 ? "A dry path" : "Pumpkins on",
        name: clock.chosen == 0 ? "Blocks" : "Helmet",
        value: (at) => clock.chosen == 0
            ? "${MeadowScene.blocksAt(at)} / 2"
            : "Carved pumpkin",
        runs: helps,
      ),
    ),
    From(
      trusts - 0.5,
      (clock) => _FieldsCard(
        clock,
        kind: _Kind.stored,
        icon: Icons.favorite_border_rounded,
        title: "trust(player)",
        fields: [
          _Value(
            "Ann",
            _trust,
            on: (at) => at >= trusts,
            portrait: "ann front",
          ),
          _Value("Bo", (at) => "0", portrait: "bo front"),
        ],
      ),
    ),
    From(
      picnic - 0.3,
      (clock) => _FormulaCard(
        clock,
        icon: Icons.auto_stories_outlined,
        title: "Loom's picnic",
        fact: "trust",
        rest: "(player) >= ",
        number: "1",
        holds: picnic + 0.3,
        then: "On for Ann",
        waits: "Off",
      ),
    ),
    From(
      boComes - 0.1,
      (clock) => _FieldsCard(
        clock,
        kind: _Kind.start,
        icon: Icons.auto_stories_outlined,
        title: "Loom's picnic",
        fields: [
          _Value(
            "Ann",
            (at) => "Sees it",
            on: (at) => true,
            portrait: "ann front",
          ),
          _Value(
            "Bo",
            (at) => "Does not",
            on: (at) => false,
            portrait: "bo front",
          ),
        ],
      ),
    ),
  ];

  @override
  Scene scene(Pixels pixels) => MeadowScene(pixels);
}

typedef _Meadow = AnkleDeep;

class MeadowScene extends Scene {
  MeadowScene(super.pixels) {
    _build();
  }

  // The set.

  static const _level = -0.125;
  static final _sun = Lamp.sun(
    const Spot(x: -0.45, y: 0.85, z: 0.5),
    StoryColors.sunLight,
  );
  static const _sky = Sky(
    top: StoryColors.dayTop,
    low: StoryColors.dayLow,
    clouds: 1,
  );

  static const _far = 0;
  static const _ground = 1;
  static const _near = 2;

  @override
  late final Blocks blocks = Blocks(pixels, [_sun]);
  late final Water _water;

  /// Whether the brook runs there: two blocks wide, around an island of three by
  /// three.
  static bool _brook(int x, int z) {
    if (x >= -5 && x < -2 && z >= 0 && z < 3) return false;
    if (x >= -7 && x < 0 && z >= -2 && z < 5) return true;
    if (x >= -7) return z < -1 && (x - 1 - (-2 - z) ~/ 3).abs() < 2 && x > -1;
    return z >= 1 && z < 3;
  }

  void _build() {
    final water = <(int, int)>[];
    for (var x = -20; x < 21; x++) {
      for (var z = -20; z < 9; z++) {
        final hill = z < -8
            ? ((-8 - z) * 0.3 +
                      _spots((x + 32) & 15, (z + 32) & 15, 4, 4, 501) * 2.4 -
                      0.8)
                  .floor()
                  .clamp(0, 5)
            : 0;
        if (hill == 0 && _brook(x, z)) {
          water.add((x, z));
          blocks
            ..set(x, -2, z, _dice(x, z, 502) > 0.35 ? "sand" : "gravel")
            ..set(x, -3, z, "dirt");
          continue;
        }
        for (var y = -2; y < hill; y++) {
          blocks.set(x, y, z, y == hill - 1 ? "grass" : "dirt");
        }
        if (hill == 0) blocks.set(x, -1, z, "grass");
        // Nothing grows where they sit, nor right before the camera.
        final kept = x >= -5 && x < 6 && z >= -1 && z < 4 || z > 4;
        final grows = _dice(x, z, 503);
        if (kept) continue;
        if (grows > 0.8) {
          blocks.grow(x, hill, z, "tuft of grass");
        } else if (grows > 0.76) {
          blocks.grow(x, hill, z, grows > 0.78 ? "poppy" : "dandelion");
        }
      }
    }
    // The flowers he looks at.
    for (final (x, z) in const [(1, -1), (3, -2), (5, 0), (4, -1), (0, -3)]) {
      blocks.grow(x, 0, z, "poppy");
    }
    blocks.birch(-5, 0, 0);
    for (final (x, z, high) in const [
      (-13, -9, 7),
      (12, -10, 7),
      (7, -14, 6),
    ]) {
      blocks.birch(x, _top(x, z), z, high: high);
    }
    for (final (x, z) in const [(-8, -14), (16, -13), (-17, -13), (2, -17)]) {
      blocks.spruce(x, _top(x, z), z, high: 8);
    }
    blocks.build(
      inside: (0, 3, 6),
      outside: true,
      layer: (x, y, z) => z < -7 ? _far : (y < 0 ? _ground : _near),
    );
    _water = Water(water, level: _level, clear: 0.42);
  }

  int _top(int x, int z) {
    var y = 8;
    while (y > -3 && !blocks._has(x, y - 1, z)) {
      y--;
    }
    return y;
  }

  // The cast.

  late final _loom = Loom(pixels);
  late final _ann = Ann(pixels);
  late final _bo = armored(pixels);
  late final _path = [
    for (final (x, z) in const [(-1.5, 1.5), (-0.5, 1.5)])
      looseBlock(pixels, "dirt")
        ..x = x
        ..y = -1
        ..z = z
        ..floor = -9,
  ];
  late final _dandelion = plant(pixels, "dandelion")
    ..stand(const Spot(x: -3.1, y: 0, z: 2.3));
  late final _motes = [
    for (var i = 0; i < 9; i++) Burst(pixels, "mote", count: 18, shines: 0.8),
  ];
  late final _splashes = [
    for (var i = 0; i < 4; i++) Burst(pixels, "spray", count: 10, shines: 0.2),
  ];
  late final _hearts = Hearts(pixels);

  /// What he took from everywhere to sit down with a friend.
  static const _treasures = [
    ("melon", Spot(x: 2.5, y: 0, z: 1.5)),
    ("bookshelf", Spot(x: 1.1, y: 0, z: 0.4)),
    ("cake", Spot(x: 2.5, y: 1, z: 1.5)),
    ("poppy", Spot(x: 3.9, y: 0, z: 0.4)),
    ("dandelion", Spot(x: 1.5, y: 0, z: 2.5)),
    ("poppy", Spot(x: 4.4, y: 0, z: 2.3)),
  ];
  late final _picnic = [
    for (final (name, _) in _treasures)
      switch (name) {
        "cake" => cake(pixels),
        "poppy" || "dandelion" => plant(pixels, name),
        _ => looseBlock(pixels, name),
      },
  ];

  @override
  List<Thing> get things => [
    _dandelion,
    _loom.actor,
    _ann.actor,
    _bo,
    ..._splashes,
    ..._motes,
    _hearts,
  ];

  // Where everybody is.

  static const _island = Spot(x: -3.4, y: 0, z: 1.5);
  static const _edge = Spot(x: -2.75, y: 0, z: 1.5);
  static const _bank = Spot(x: 1.4, y: 0, z: 1.0);
  static const _seat = Spot(x: 1.1, y: 0, z: 0.55);
  static const _annStands = Spot(x: 0.65, y: 0, z: 1.9);
  static const _annSits = Spot(x: 3.75, y: 0, z: 1.3);

  /// When each block of the path is put down.
  static const _lays = [_Meadow.helps + 0.35, _Meadow.helps + 0.85];

  static int blocksAt(double t) => _lays.where((at) => t >= at).length;

  @override
  void play(Take take) {
    final t = take.at;
    for (final burst in [..._motes, ..._splashes]) {
      burst.rest();
    }
    light = Light(
      lamps: [_sun],
      strengths: const [1.05],
      tint: StoryColors.dayAir,
    );
    _loomPlays(take);
    _annPlays(take);
    _boPlays(take);
    for (final (i, block) in _path.indexed) {
      block.shown = take.chosen == 0 && t >= _lays[i];
    }
    _dandelion.shown = t < _Meadow.jumps + 0.55;
    for (final (i, (_, at)) in _treasures.indexed) {
      final since = _Meadow.picnic + i * 0.14;
      final comes = during(t, since, since + 0.2, _over);
      _picnic[i]
        ..stand(Spot(x: at.x, y: at.y + (1 - comes) * 0.7, z: at.z))
        ..floor = at.y > 0 ? -9 : 0
        ..shown = t >= since && t < _Meadow.panics + 0.9;
      if (i < 5) {
        _motes[4 + i].fly(
          t,
          since,
          Spot(x: at.x, y: 0.1, z: at.z),
          wide: 0.4,
          tall: 0.9,
        );
      }
    }
    _hearts.rise(t, _Meadow.trusts, const Spot(x: 0.65, y: 2.2, z: 1.9));
    _camera(take);
  }

  void _loomPlays(Take take) {
    final t = take.at;
    final loom = _loom.actor;
    final masked = take.chosen == 1 && t > _Meadow.crosses + 0.5;
    const back = _Meadow.jumps + 0.25;
    loom
      ..enter(
        take,
        _island,
        turn: 0.85,
        pose: Loom.carries,
        mood: Mood.doubting,
      )
      ..move(0.2, 0.7, _edge)
      // One toe, for less than a moment.
      ..pose(
        _Meadow.dips,
        _Meadow.dips + 0.55,
        const Pose(rightLeg: Bend(-0.62), head: Bend(0.5), body: Bend(0.08)),
      )
      ..pose(
        _Meadow.recoil,
        _Meadow.recoil + 0.15,
        const Pose(
          rightLeg: Bend(0.1),
          head: Bend(-0.1),
          body: Bend(-0.2),
          leftArm: Bend(-1.05, 0.15),
          rightArm: Bend(-1.05, -0.15),
        ),
        _out,
      )
      ..feel(_Meadow.recoil, Mood.scared)
      ..move(_Meadow.recoil, _Meadow.recoil + 0.25, _island, _out)
      ..hop(_Meadow.recoil, _Meadow.recoil + 0.25, 0.25)
      ..shiver(_Meadow.recoil + 0.25, _Meadow.annComes + 0.6)
      ..talk(_Meadow.recoil + 0.5, _Meadow.recoil + 1.2)
      ..pose(
        _Meadow.annComes,
        _Meadow.annComes + 0.6,
        const Pose(rightLeg: Bend(0), body: Bend(0), head: Bend(0.1)),
      )
      ..pose(_Meadow.annComes, _Meadow.annComes + 0.6, Loom.carries)
      ..turnTo(_Meadow.annComes + 0.3, _Meadow.annComes + 0.8, 1.2)
      // Nobody should look into his eyes.
      ..feel(_Meadow.gapes, const Mood(open: 2, wide: 0, high: 0))
      ..pose(
        _Meadow.gapes,
        _Meadow.gapes + 0.1,
        const Pose(head: Bend(-0.25), body: Bend(-0.1)),
        _out,
      )
      ..shiver(_Meadow.gapes, _Meadow.gapes + 1)
      ..feel(_Meadow.gapes + 1.3, Mood.doubting)
      // What he wants is on the other side.
      ..turnTo(_Meadow.wants, _Meadow.wants + 0.5, 1.75)
      ..pose(
        _Meadow.wants - 0.4,
        _Meadow.wants + 0.2,
        const Pose(head: Bend(0.2, 0.12), body: Bend(0)),
      )
      ..turnTo(_Meadow.asks + 0.6, _Meadow.asks + 1.1, 0.8)
      ..pose(_Meadow.asks + 0.6, _Meadow.asks + 1.1, Pose.head(down: 0.15));
    final gape =
        during(t, _Meadow.gapes, _Meadow.gapes + 0.08) *
        (1 - during(t, _Meadow.gapes + 1.1, _Meadow.gapes + 1.35));
    _wear(loom, _loom.mask, on: masked);
    _loom.gape(gape);
    _motes[0].fly(
      t,
      _Meadow.gapes,
      const Spot(x: -3.3, y: 2.2, z: 1.6),
      wide: 0.4,
      tall: 0.7,
    );
    _splashes[0].fly(
      t,
      _Meadow.dips + 0.5,
      const Spot(x: -1.95, y: _level, z: 1.9),
      up: 1.6,
      floor: _level,
    );
    if (t >= _Meadow.crosses - 0.9 && t < _Meadow.jumps) {
      take.chosen == 0 ? _prance(t) : _vanish(t);
    }
    // He puts down his flower at last, and sits on his books.
    _loom.block.shown = t < _Meadow.trusts || t > back + 0.1;
    const sits = _Meadow.picnic + 0.5;
    if (t < _Meadow.trusts) {
      loom.show();
      return;
    }
    if (t < back) {
      final seated = during(t, sits, sits + 0.45);
      loom
        ..pose(_Meadow.trusts, _Meadow.trusts + 0.3, Pose.rests)
        ..turnTo(_Meadow.trusts, _Meadow.trusts + 0.4, 0.5)
        ..move(sits - 0.2, sits + 0.3, _seat)
        ..feel(_Meadow.trusts, Mood.laughing)
        ..pose(sits, sits + 0.45, Pose.sits)
        ..pose(
          sits,
          sits + 0.45,
          const Pose(leftArm: Bend(-0.5, -0.05), rightArm: Bend(-0.5, 0.05)),
        )
        ..turnTo(_Meadow.boComes, _Meadow.boComes + 0.5, 0.75)
        ..gesture(
          _Meadow.splits + 0.7,
          _Meadow.boGoes + 0.6,
          Pose(rightArm: Bend(-2.6, 0.3 + 0.25 * sin(t * 11))),
        )
        ..turnTo(_Meadow.longs, _Meadow.longs + 0.3, -1.1)
        ..feel(_Meadow.longs, Mood.amazed)
        ..y -= seated * 0.82;
      if (t > _Meadow.jumps) loom.shown = false;
      _motes[1].fly(
        t,
        _Meadow.jumps,
        Spot(x: _seat.x, y: 1.2, z: _seat.z),
        wide: 0.3,
        tall: 1.8,
      );
      loom.show();
      return;
    }
    // On the island again, and only then he remembers.
    _wear(loom, _loom.mask, on: false);
    loom
      ..enter(take, _island, turn: 0.5, pose: Loom.carries, mood: Mood.laughing)
      ..pose(back + 0.3, back + 0.7, const Pose(head: Bend(0.45, 0, 0.4)))
      ..feel(back + 0.6, Mood.calm)
      ..feel(_Meadow.panics - 0.25, Mood.scared)
      ..pose(
        _Meadow.panics,
        _Meadow.panics + 0.12,
        const Pose(
          head: Bend(-0.1),
          body: Bend(-0.2),
          leftArm: Bend(-1.05, 0.15),
          rightArm: Bend(-1.05, -0.15),
        ),
        _out,
      )
      ..hop(_Meadow.panics, _Meadow.panics + 0.25, 0.25)
      ..turnTo(_Meadow.panics, _Meadow.panics + 0.3, 0.85)
      ..shiver(_Meadow.panics + 0.1, _Meadow.panics + 3)
      ..show();
    _loom.gape(0);
    _motes[2].fly(
      t,
      back,
      const Spot(x: -3.4, y: 1.2, z: 1.5),
      wide: 0.3,
      tall: 1.8,
    );
  }

  /// Over the dirt: one careful toe, and then nothing can stop him.
  void _prance(double t) {
    const tests = _Meadow.crosses - 0.7;
    final goes = during(t, _Meadow.crosses, _Meadow.across, _even);
    final steps = sin(goes * pi * 6);
    final prances = goes > 0 && goes < 1 ? 1.0 : 0.0;
    _loom.actor
      ..turnTo(tests - 0.2, tests, pi / 2)
      ..move(tests - 0.2, tests, _edge)
      ..pose(tests, tests + 0.25, const Pose(rightLeg: Bend(-0.5)))
      ..pose(tests, tests + 0.25, Pose.head(down: 0.5))
      ..pose(_Meadow.crosses - 0.1, _Meadow.crosses, Pose.rests)
      ..feel(_Meadow.crosses - 0.2, Mood.laughing)
      ..pose(
        _Meadow.crosses - 0.1,
        _Meadow.crosses + 0.1,
        const Pose(leftArm: Bend(-0.9, 0.1), rightArm: Bend(-2.9, 0.4)),
      )
      ..move(_Meadow.crosses, _Meadow.across, _bank, _even)
      ..y += steps.abs() * 0.35
      ..leftLeg.nod += steps * 0.7 * prances
      ..rightLeg.nod -= steps * 0.7 * prances
      ..turnTo(_Meadow.across, _Meadow.across + 0.3, 0.35);
  }

  /// Why walk at all? Gone, and there again with a face like hers.
  void _vanish(double t) {
    const gone = _Meadow.crosses;
    const there = _Meadow.crosses + 0.75;
    _loom.actor.shown = t < gone || t > there;
    if (t > gone) {
      _loom.actor
        ..stand(_bank, turn: 0.35)
        ..hop(there, there + 0.3, 0.2);
    }
    _motes[1].fly(
      t,
      gone,
      const Spot(x: -3.4, y: 1.4, z: 1.5),
      wide: 0.3,
      tall: 1.8,
    );
    _motes[2].fly(
      t,
      there,
      Spot(x: _bank.x, y: 1.4, z: _bank.z),
      wide: 0.3,
      tall: 1.8,
    );
  }

  void _annPlays(Take take) {
    final t = take.at;
    final ann = _ann.actor
      ..enter(take, const Spot(x: 7.2, y: 0, z: 3.4), mood: Mood.glad)
      ..walk(_Meadow.annComes, _Meadow.looks - 0.1, _annStands)
      ..turnTo(_Meadow.looks - 0.2, _Meadow.looks + 0.1, -1.35)
      ..pose(_Meadow.looks, _Meadow.looks + 0.3, Pose.head(down: -0.45))
      ..feel(_Meadow.looks, Mood.amazed)
      ..feel(_Meadow.gapes, Mood.scared)
      ..pose(
        _Meadow.gapes + 0.15,
        _Meadow.gapes + 0.3,
        Pose.head(down: 0.65),
        _out,
      )
      ..turnTo(_Meadow.wants + 0.1, _Meadow.wants + 0.5, -0.6)
      ..pose(_Meadow.wants, _Meadow.wants + 0.4, Pose.head())
      ..feel(_Meadow.wants, Mood.doubting)
      ..glance(_Meadow.asks + 0.8, side: -1)
      ..glance(_Meadow.asks + 2.2)
      ..feel(_Meadow.chosen, Mood.glad);
    _ann.dirt.shown =
        take.chosen == 0 && t > _Meadow.chosen + 0.1 && t < _lays.last;
    _wear(
      ann,
      _ann.mask,
      on:
          take.chosen == 1 &&
          t > _Meadow.helps + 0.3 &&
          t < _Meadow.panics + 0.9,
    );
    if (take.chosen == 0) {
      ann.turnTo(_Meadow.chosen, _Meadow.chosen + 0.3, -1.7);
      for (final at in _lays) {
        ann.gesture(
          at - 0.25,
          at + 0.2,
          const Pose(rightArm: Bend(-1.1), body: Bend(0.3)),
          ease: 0.15,
        );
      }
    } else {
      // Both hands go up to put it on.
      ann.gesture(
        _Meadow.helps - 0.1,
        _Meadow.helps + 0.7,
        Pose.arms(-2.75, -0.25),
      );
      _motes[3].fly(
        t,
        _Meadow.helps + 0.3,
        Spot(x: _annStands.x, y: 1.7, z: _annStands.z),
      );
    }
    const sits = _Meadow.picnic + 0.4;
    final seated = during(t, sits + 0.7, sits + 1);
    ann
      ..turnTo(_Meadow.across - 0.3, _Meadow.across, 0.75)
      ..pose(_Meadow.across, _Meadow.across + 0.3, Pose.head(down: -0.3))
      ..gesture(_Meadow.across + 0.4, _Meadow.trusts + 0.5, Pose.cheers)
      ..feel(_Meadow.across, Mood.laughing)
      ..feel(_Meadow.picnic, Mood.amazed)
      // Around the table.
      ..walk(sits, sits + 0.45, const Spot(x: 2.5, y: 0, z: 2.75))
      ..walk(sits + 0.4, sits + 0.8, _annSits)
      ..turnTo(sits + 0.6, sits + 0.9, -0.55)
      ..pose(sits + 0.7, sits + 1, Pose.sits)
      ..pose(sits + 0.7, sits + 1, Pose.head())
      ..feel(sits + 0.9, Mood.glad)
      ..y -= seated * 0.62
      ..feel(_Meadow.splits, Mood.laughing)
      ..gesture(
        _Meadow.splits + 0.5,
        _Meadow.boGoes + 0.6,
        Pose(rightArm: Bend(-2.6, 0.3 + 0.25 * sin(t * 12))),
      )
      ..turnTo(_Meadow.jumps, _Meadow.jumps + 0.4, -1.2)
      ..feel(_Meadow.jumps, Mood.amazed)
      ..show();
  }

  /// Right through the table, without a clue.
  void _boPlays(Take take) {
    final t = take.at;
    _bo
      ..enter(take, const Spot(x: 9.2, y: 0, z: 1.55), mood: Mood.proud)
      ..walk(
        _Meadow.boComes,
        _Meadow.squints - 0.1,
        const Spot(x: 0.35, y: 0, z: 2.1),
      )
      ..turnTo(_Meadow.squints - 0.2, _Meadow.squints + 0.1, 0.9)
      ..pose(
        _Meadow.squints - 0.1,
        _Meadow.squints + 0.2,
        const Pose(head: Bend(0.35), rightArm: Bend(-2.3, -0.35)),
      )
      ..feel(_Meadow.squints - 0.1, Mood.doubting)
      ..talk(_Meadow.squints + 0.1, _Meadow.squints + 0.9)
      ..pose(
        _Meadow.boGoes - 0.4,
        _Meadow.boGoes - 0.1,
        const Pose(
          head: Bend(0, 0.12),
          rightArm: Bend(-0.6, 0.6),
          leftArm: Bend(-0.6, -0.6),
        ),
      )
      ..pose(_Meadow.boGoes, _Meadow.boGoes + 0.25, Pose.rests)
      ..walk(
        _Meadow.boGoes,
        _Meadow.longs + 0.5,
        const Spot(x: 5.4, y: 0, z: 7.4),
      )
      ..shown = t > _Meadow.boComes && t < _Meadow.longs + 0.5
      ..show();
  }

  // The camera.

  static const wide = Shot(
    eye: Spot(x: 0.9, y: 3.1, z: 10.9),
    look: Spot(x: -0.7, y: 1.35, z: 0.8),
    wide: 0.46,
    high: 0.3,
  );
  static const _toe = Shot(
    eye: Spot(x: -0.6, y: 1.15, z: 7.2),
    look: Spot(x: -2.6, y: 1.35, z: 1.2),
    wide: 0.36,
    high: 0.32,
  );
  static const party = Shot(
    eye: Spot(x: 3.5, y: 2.05, z: 8.8),
    look: Spot(x: 2.05, y: 1.5, z: 0.8),
    wide: 0.42,
    high: 0.29,
  );

  void _camera(Take take) {
    final t = take.at;
    wideness =
        during(t, _Meadow.picnic - 0.5, _Meadow.picnic) *
        (1 - during(t, _Meadow.boComes - 0.3, _Meadow.boComes + 0.1));
    var at = Shot.between(
      _toe,
      wide,
      during(t, _Meadow.recoil + 0.1, _Meadow.recoil + 0.9),
    );
    at = Shot.between(
      at,
      party,
      during(t, _Meadow.picnic - 0.4, _Meadow.picnic + 1.2),
    );
    at = Shot.between(
      at,
      wide,
      during(t, _Meadow.jumps - 0.3, _Meadow.jumps + 0.35),
    );
    at = Shot.between(
      at,
      _toe,
      during(t, _Meadow.panics - 0.6, _Meadow.panics + 0.4),
    );
    final knock =
        shake(t, _Meadow.gapes) * 0.05 + shake(t, _Meadow.lettered) * 0.03;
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
    final t = take.at;
    easel
      ..sky(_sky, take.life)
      ..blocks(blocks, layer: _far)
      ..haze(StoryColors.dayLow, 0.16)
      ..blocks(blocks, layer: _ground)
      ..players(_path)
      ..water(
        _water,
        take.life,
        dry: {
          for (final block in _path)
            if (block.shown) (block.x.floor(), block.z.floor()),
        },
      )
      ..blocks(blocks, layer: _near);
    // For Bo there is no table, so he is wholly inside of it. While he is, it
    // only shimmers, over him.
    final passes = bump(t, _Meadow.splits - 0.75, _Meadow.squints + 0.1);
    final crowd = things;
    if (passes == 0) {
      easel
        ..shadows([..._picnic, ...crowd])
        ..players([..._picnic, ...crowd]);
    } else {
      final others = [
        for (final thing in crowd)
          if (thing != _bo) thing,
      ];
      easel
        ..shadows([..._picnic, ...crowd])
        ..players([..._picnic, ...others])
        ..players([_bo])
        ..players(_picnic.where((thing) => thing.z > 1), seen: 0.62);
    }
    if (t > _Meadow.picnic && t < _Meadow.panics + 0.9) {
      easel
        ..glow(
          const Spot(x: 2.5, y: 1, z: 1.5),
          2.6,
          StoryColors.violet,
          0.12 + 0.2 * passes,
        )
        ..motes(
          take.life,
          const Spot(x: 2.5, y: 0.2, z: 1.8),
          StoryColors.violetLight,
          0.8 + passes,
          wide: 2.6,
        );
    }
  }

  @override
  void write(Easel easel, Take take) => easel.title(
    "PICNIC",
    above: "LOOM'S",
    at: take.at,
    from: _Meadow.lettered - 0.1,
    until: _Meadow.boComes - 0.2,
    color: StoryColors.violetLight,
    high: 0.13,
  );
}
