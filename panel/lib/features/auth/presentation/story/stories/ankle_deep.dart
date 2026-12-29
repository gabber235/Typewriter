part of "../story.dart";

/// Somebody who could be anywhere in the world does not dare to cross a brook of
/// two blocks. It shows that what one player did can change the world for them
/// alone.
class AnkleDeep extends Tale {
  const AnkleDeep();

  // When everything happens, in seconds.
  // The curtain before it is open at one, so nothing that counts comes earlier.
  static const longing = 0.9;
  static const dips = 1.85;
  static const recoil = 2.5;
  static const annComes = 3.9;
  static const looks = 5.8;
  static const gapes = 6.3;
  static const wants = 8.0;
  static const asks = 8.9;
  static const chosen = 13.4;
  static const helps = 13.7;
  static const crosses = 15.9;
  static const across = 17.4;
  static const trusts = 18.7;
  static const picnic = 19.7;
  static const lettered = 21.7;
  static const boComes = 23.7;
  static const splits = 25.9;
  static const squints = 27.0;
  static const boGoes = 28.7;
  static const longs = 30.3;
  static const jumps = 31.2;
  static const picks = 32.1;
  static const sinks = 33.0;
  static const panics = 34.2;

  @override
  String get name => "Ankle deep";
  @override
  double get ends => 35.8;
  @override
  double get rests => 28.2;
  @override
  Curtain get curtain => const PixelCurtain([
    StoryColors.violetDark,
    StoryColors.violet,
    StoryColors.violetLight,
  ], from: Spot(x: -3.4, y: 1.7, z: 1.5));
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
    "The dandelion": longs - 0.2,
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
      from: recoil + 0.8,
      until: annComes + 0.9,
      above: Spot(x: -3.4, y: 3.4, z: 1.4),
    ),
    Line(
      _look,
      from: gapes + 0.25,
      until: wants - 0.05,
      above: Spot(x: -3.4, y: 3.75, z: 1.4),
      seen: MeadowScene.scare,
    ),
    // Which of the two depends on the answer, and both mean thank you.
    Line(
      "Dry!",
      other: "Nice face.",
      from: across + 0.1,
      until: trusts,
      above: Spot(x: 1.1, y: 3.45, z: 1.2),
    ),
    Line(
      "Just grass.",
      from: squints + 0.1,
      until: boGoes + 0.1,
      above: Spot(x: 2.9, y: 2.3, z: 1.3),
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
    From(picks, TypewriterAct.proud),
    From(panics - 0.1, TypewriterAct.hiding),
  ];

  static String _trust(double at) => at >= trusts ? "1" : "0";

  @override
  List<From<CardBuilder>> get cards => [
    From(0, _trusted),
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
        done: clock.chosen == 0
            ? MeadowScene.lays.last + 0.1
            : MeadowScene.masked + 0.1,
      ),
    ),
    From(trusts - 0.5, _trusted),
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
        waits: (at) => "Off",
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
    From(jumps + 0.3, _trusted),
  ];

  /// What is kept about both of them, from the beginning to the end.
  static _FieldsCard _trusted(StoryClock clock) => _FieldsCard(
    clock,
    kind: _Kind.stored,
    icon: Icons.favorite_border_rounded,
    title: "trust(player)",
    fields: [
      _Value("Ann", _trust, on: (at) => at >= trusts, portrait: "ann front"),
      _Value("Bo", (at) => "0", on: (at) => false, portrait: "bo front"),
    ],
  );

  @override
  Scene scene(Pixels pixels) => MeadowScene(pixels);
}

typedef _Meadow = AnkleDeep;

class MeadowScene extends Scene {
  MeadowScene(super.pixels) {
    _build();
  }

  @override
  Tale get tale => const AnkleDeep();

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

  /// The bank that is before the path, seen from where the camera is.
  static const _bankSide = 3;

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
      for (var z = -20; z < 11; z++) {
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
    blocks.birch(-9, 0, -2, high: 7);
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
    for (final (x, z, wide) in const [
      (4.8, 5.8, 2.3),
      (-2.6, 7.2, 2.4),
      (-8.5, 3.0, 2.6),
      (7.5, -2.5, 2.6),
    ]) {
      blocks.shadeOver(x, z, wide, from: _sun);
    }
    blocks.build(
      inside: (0, 3, 6),
      outside: true,
      water: {for (final (x, z) in water) (x, -1, z)},
      layer: (x, y, z) {
        if (z < -7) return _far;
        if (y >= 0) return _near;
        return x >= 0 && z > 0 ? _bankSide : _ground;
      },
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

  /// Who plays, and helps him.
  late final you = Ann(pixels);
  late final bo = armored(pixels);
  late final _path = [
    for (final (x, z) in const [(-0.5, 1.5), (-1.5, 1.5)])
      looseBlock(pixels, "dirt")
        ..x = x
        ..z = z
        ..floor = -9,
  ];
  late final _dry = Skin(pixels["dirt"]);
  late final _drowned = Skin(pixels["dirt wet"], top: pixels["dirt"]);
  late final _dandelion = plant(pixels, "dandelion");
  late final _bloom = bloom(pixels);
  late final _pumpkin = Thing(
    Joint(boxes: [pumpkin(pixels)..shown = true]),
    round: 0,
  );
  late final _motes = [
    for (var i = 0; i < 9; i++) Burst(pixels, "mote", count: 18, shines: 0.8),
  ];
  late final _splashes = [
    for (var i = 0; i < 5; i++) Burst(pixels, "spray", count: 10, shines: 0.2),
  ];
  late final _hearts = Hearts(pixels);
  final _rings = <Ring>[];

  /// What he took from everywhere to sit down with a friend.
  static const _treasures = [
    ("bookshelf", Spot(x: 0.9, y: 0, z: 0.47), 0.4),
    ("melon", Spot(x: 2.9, y: 0, z: 1.25), 0.0),
    ("cake", Spot(x: 2.9, y: 1, z: 1.25), 0.0),
    ("poppy", Spot(x: 2.0, y: 0, z: -0.1), 0.0),
    ("dandelion", Spot(x: 3.7, y: 0, z: 0.1), 0.0),
    ("poppy", Spot(x: 5.4, y: 0, z: 2.5), 0.0),
  ];
  late final _picnic = [
    for (final (name, _, _) in _treasures)
      switch (name) {
        "cake" => cake(pixels),
        "poppy" || "dandelion" => plant(pixels, name),
        _ => looseBlock(pixels, name),
      },
  ];

  /// What Bo stands in without a clue.
  late final table = [_picnic[1], _picnic[2]];

  @override
  List<Thing> get things => [
    ..._picnic,
    _dandelion,
    _bloom,
    _loom.actor,
    you.actor,
    _pumpkin,
    bo,
    ..._splashes,
    ..._motes,
    _hearts,
  ];

  // Where everybody is.

  static const _island = Spot(x: -3.4, y: 0, z: 1.5);
  static const _edge = Spot(x: -2.5, y: 0, z: 1.5);
  static const _bank = Spot(x: 1.1, y: 0, z: 1.36);
  static const _seat = Spot(x: 1.1, y: 0, z: 0.92);
  static const _annStands = Spot(x: 0.65, y: 0, z: 1.9);
  static const _annLays = Spot(x: 0.35, y: 0, z: 1.6);
  static const _annSteps = Spot(x: -0.6, y: 0, z: 1.6);
  static const _annWaits = Spot(x: 2.5, y: 0, z: 2.75);
  static const _annSits = Spot(x: 4.35, y: 0, z: 2.2);
  static const _boStands = Spot(x: 2.9, y: 0, z: 1.25);
  static const _flower = Spot(x: -3.0, y: 0, z: 2.3);

  /// When each block of the path is put down, the near one first, and when it
  /// goes under again.
  static const lays = [_Meadow.helps + 0.55, _Meadow.helps + 1.2];
  static const _drops = [_Meadow.sinks + 0.18, _Meadow.sinks];

  /// When the pumpkin is on.
  static const masked = _Meadow.helps + 0.95;

  static int blocksAt(double t) => lays.where((at) => t >= at).length;

  @override
  void play(Take take) {
    final t = take.at;
    for (final burst in [..._motes, ..._splashes, _hearts]) {
      burst.shown = false;
    }
    _rings.clear();
    light = Light(
      lamps: [_sun],
      strengths: const [1.25],
      air: 0.8,
      tint: StoryColors.dayAir,
    );
    _pathLies(take);
    _loomPlays(take);
    _annPlays(take);
    _boPlays(take);
    for (final (i, (_, at, turn)) in _treasures.indexed) {
      final since = _Meadow.picnic + i * 0.14;
      final comes = during(t, since, since + 0.2, _over);
      _picnic[i]
        ..stand(
          Spot(x: at.x, y: at.y + (1 - comes) * 0.7, z: at.z),
          turn: turn,
        )
        ..floor = at.y
        ..shown = t >= since;
      if (i < 5) {
        _motes[4 + i].rise(
          t,
          since,
          Spot(x: at.x, y: 0.1, z: at.z),
          wide: 0.4,
          tall: 0.9,
        );
      }
    }
    _hearts.rise(
      t,
      _Meadow.trusts,
      Spot(x: _annWaits.x, y: 2.2, z: _annWaits.z),
    );
    _camera(take);
  }

  /// A drop, and the rings that go out from there.
  void _splash(int index, double t, double since, Spot at, {double up = 1.8}) {
    final water = Spot(x: at.x, y: _level, z: at.z);
    _splashes[index].fly(t, since, water, up: up, floor: _level, water: true);
    _rings.addAll(
      Ring.after(
        t,
        since,
        Spot(x: at.x, y: _level + 0.01, z: at.z),
        wide: 0.35 + up * 0.18,
        lasts: 1,
      ),
    );
  }

  void _pathLies(Take take) {
    final t = take.at;
    for (final (i, block) in _path.indexed) {
      // It falls from the hand, and goes down as it came.
      final falls = 1 - during(t, lays[i], lays[i] + 0.12, _in);
      final drops = during(t, _drops[i], _drops[i] + 0.28, _in);
      // Its sides are under water as soon as it lies.
      block.whole.boxes.first.skin = falls > 0 ? _dry : _drowned;
      block
        ..y = -1 + falls * 0.5 - drops * 1.4
        ..shown = take.chosen == 0 && t >= lays[i] && drops < 1;
      if (take.chosen != 0) continue;
      _splash(i, t, lays[i] + 0.1, block.spot, up: 2.2);
      _splash(2 + i, t, _drops[i] + 0.1, block.spot, up: 2.6);
    }
  }

  void _loomPlays(Take take) {
    final t = take.at;
    final loom = _loom.actor;
    _wear(loom, _loom.mask, on: false);
    _loom
      ..block.shown = t < _setsDown
      ..gape(0);
    _bloom
      ..stand(_setAt, turn: -0.8)
      ..shown = t >= _setsDown;
    _dandelion.stand(_flower);
    if (t < _back) {
      _loomDares(take);
      // He turns to them a little before that.
      if (t > _Meadow.trusts - 0.6) _loomSits(take);
    } else {
      _loomRemembers(take);
    }
    _loom.hold();
    loom.show();
  }

  void _loomDares(Take take) {
    final t = take.at;
    final loom = _loom.actor
      ..enter(take, _island, turn: 1.0, pose: Loom.carries, mood: Mood.doubting)
      // The flowers are over there. So is the water.
      ..pose(_Meadow.longing, _Meadow.longing + 0.35, Pose.head(side: 0.45))
      ..pose(_Meadow.longing + 0.55, _Meadow.dips, Pose.head(down: 0.5));
    // One toe, for less than a moment.
    final reaches =
        during(t, _Meadow.dips - 0.15, _Meadow.dips + 0.4) * 0.86 +
        during(t, _Meadow.dips + 0.55, _Meadow.recoil, _in) * 0.14;
    final lunges = reaches * (1 - during(t, _snaps, _snaps + 0.2, _out));
    if (lunges > 0) {
      loom
        ..leftLeg.nod += 0.72 * lunges
        ..plant(loom.leftLeg)
        ..rightLeg.nod -= 0.62 * lunges
        ..body.nod += 0.1 * lunges;
    }
    _splash(4, t, _Meadow.recoil - 0.04, _toe, up: 1.5);
    loom
      ..pose(
        _snaps,
        _snaps + 0.18,
        const Pose(head: Bend(-0.1), body: Bend(-0.2)),
        _out,
      )
      ..pose(_snaps, _snaps + 0.18, Loom.hugs, _out)
      ..feel(_snaps, Mood.scared)
      ..hop(_snaps, _snaps + 0.25, 0.25)
      ..shiver(_snaps + 0.25, _Meadow.annComes + 0.6)
      ..talk(_Meadow.recoil + 0.8, _Meadow.recoil + 1.4)
      ..pose(
        _Meadow.annComes,
        _Meadow.annComes + 0.6,
        const Pose(body: Bend(0), head: Bend(0.1)),
      )
      ..pose(_Meadow.annComes, _Meadow.annComes + 0.6, Loom.carries)
      ..turnTo(_Meadow.annComes + 0.3, _Meadow.annComes + 0.8, 1.2)
      // Nobody should look into his eyes. He shuts them, and then it is late.
      ..feel(_Meadow.gapes - 0.14, const Mood(open: 0))
      ..feel(_Meadow.gapes, const Mood(open: 2, wide: 0, high: 0))
      ..pose(
        _Meadow.gapes,
        _Meadow.gapes + 0.15,
        const Pose(head: Bend(-0.25), body: Bend(-0.14)),
        _out,
      )
      ..pose(_Meadow.gapes, _Meadow.gapes + 0.15, Loom.hugs, _out)
      ..shiver(_Meadow.gapes, _Meadow.gapes + 1)
      ..feel(_Meadow.gapes + 1.3, Mood.doubting)
      // What he wants is on the other side.
      ..pose(
        _Meadow.wants - 0.4,
        _Meadow.wants + 0.2,
        const Pose(head: Bend(0.2, 0.12), body: Bend(0)),
      )
      ..pose(_Meadow.wants - 0.4, _Meadow.wants + 0.2, Loom.carries)
      ..turnTo(_Meadow.wants, _Meadow.wants + 0.5, 1.6);
    final gape = along(t, const [
      (_Meadow.gapes, 0, _even),
      (_Meadow.gapes + 0.15, 1.2, _out),
      (_Meadow.gapes + 0.27, 1, _soft),
      (_Meadow.gapes + 1.0, 1, _even),
      (_Meadow.gapes + 1.3, 0, _soft),
    ]);
    _loom.gape(gape);
    _motes[0].rise(
      t,
      _Meadow.gapes,
      const Spot(x: -3.9, y: 2.1, z: 0.9),
      wide: 0.3,
      tall: 0.7,
    );
    // While he waits for an answer he leans to them, sees the water, and leans
    // back.
    for (var i = 0; i < 3; i++) {
      final from = _Meadow.asks + 0.5 + i * 1.5;
      loom
        ..gesture(
          from,
          from + 0.75,
          const Pose(body: Bend(0.22), head: Bend(-0.15)),
        )
        ..gesture(
          from + 0.6,
          from + 1.4,
          const Pose(body: Bend(-0.06), head: Bend(0.55)),
        );
    }
    if (t < _Meadow.crosses - 1) return;
    take.chosen == 0 ? _prance(t) : _vanish(t);
  }

  /// When the toe comes out of the water again.
  static const _snaps = _Meadow.recoil + 0.07;

  /// Where that is.
  static const _toe = Spot(x: -1.35, y: _level, z: 2.65);

  /// Over the dirt: one careful look, and then nothing can stop him.
  void _prance(double t) {
    const from = _Meadow.crosses;
    const to = _Meadow.across;
    const skips = 3;
    final loom = _loom.actor
      ..turnTo(from - 0.95, from - 0.7, 1.45)
      ..walk(from - 0.9, from - 0.35, _edge, free: false)
      ..pose(from - 0.8, from - 0.5, Pose.head(down: 0.5))
      ..feel(from - 0.3, Mood.laughing)
      ..pose(from - 0.2, from + 0.2, Pose.head())
      // His flower goes first class.
      ..pose(from - 0.3, from + 0.15, Loom.lifts)
      ..move(from, to, _bank, Curves.easeInOutSine);
    // Each skip has a foot on the ground first, and is the highest halfway.
    final goes = during(t, from, to, Curves.easeInOutSine) * skips;
    if (goes > 0 && goes < skips) {
      final part = ((goes % 1 - 0.16) / 0.84).clamp(0.0, 1.0);
      final flies = sin(part * pi);
      final side = goes.floor().isEven ? 1 : -1;
      loom
        ..y += 0.3 * flies
        ..leftLeg.nod += 0.46 * flies * side
        ..rightLeg.nod -= 0.46 * flies * side;
    }
    loom
      ..dip(
        0.15 * bump(t, from - 0.16, from + 0.06) +
            0.14 * bump(t, to - 0.02, to + 0.26),
      )
      ..turnTo(to, to + 0.35, 0.2);
  }

  /// Why walk at all? Gone, and there again with a face like hers.
  void _vanish(double t) {
    const gone = _Meadow.crosses;
    const there = _Meadow.crosses + 0.55;
    final loom = _loom.actor
      ..feel(gone - 0.7, Mood.glad)
      ..pose(gone - 0.7, gone - 0.4, Pose.head(side: -0.3));
    if (t >= gone) {
      final falls = 1 - during(t, there, there + 0.16, _in);
      loom
        ..stand(_bank, turn: 0.2)
        ..pose(0, 0, Pose.head())
        ..y += falls * 0.3
        ..dip(0.14 * bump(t, there + 0.15, there + 0.45))
        ..shown = t >= there;
      _wear(loom, _loom.mask, on: true);
    }
    _motes[1].rise(
      t,
      gone,
      const Spot(x: -3.4, y: 0.2, z: 1.5),
      wide: 0.25,
      tall: 2.8,
    );
    _motes[2].rise(
      t,
      there - 0.03,
      Spot(x: _bank.x, y: 0.2, z: _bank.z),
      wide: 0.25,
      tall: 2.8,
    );
  }

  /// When he lets go of his flower, and where it stays.
  static const _setsDown = _Meadow.trusts + 0.62;
  static const _setAt = Spot(x: 0.48, y: 0, z: 1.86);

  /// He puts down his flower at last, and sits on his books.
  void _loomSits(Take take) {
    final t = take.at;
    const sits = _Meadow.picnic + 0.55;
    final loom = _loom.actor
      ..feel(_Meadow.trusts, Mood.laughing)
      ..turnTo(_Meadow.trusts - 0.45, _Meadow.trusts - 0.1, -0.8)
      ..pose(_Meadow.trusts - 0.2, _Meadow.trusts + 0.15, Loom.carries)
      ..gesture(
        _Meadow.trusts + 0.2,
        _Meadow.trusts + 0.95,
        const Pose(
          body: Bend(1.12),
          head: Bend(-0.4),
          leftArm: Bend(-1.12, -0.045),
          rightArm: Bend(-1.12, 0.045),
        ),
        ease: 0.36,
      )
      ..pose(
        _setsDown + 0.05,
        _setsDown + 0.45,
        const Pose(
          leftArm: Bend(0, -0.08),
          rightArm: Bend(0, 0.08),
          head: Bend(0),
        ),
      )
      ..turnTo(_Meadow.trusts + 1, _Meadow.trusts + 1.3, 0.4)
      ..move(sits - 0.1, sits + 0.35, _seat)
      ..sit(sits, sits + 0.5, 1, legs: -1.01)
      ..pose(
        sits - 0.15,
        sits + 0.25,
        const Pose(leftArm: Bend(-0.95, -0.08), rightArm: Bend(-0.95, 0.08)),
      )
      // Who comes there? He waves, slowly, for his arm is long.
      ..pose(_Meadow.boComes + 0.3, _Meadow.boComes + 0.7, _aside)
      ..pose(_Meadow.splits, _Meadow.splits + 0.4, Pose.head(side: 0.5))
      ..gesture(
        _Meadow.splits + 0.7,
        _Meadow.boGoes + 0.7,
        Pose(rightArm: Bend(-2.6, 0.3 + 0.2 * sin(t * 7))),
        ease: 0.45,
      )
      // There is one flower he does not have yet.
      ..pose(_Meadow.longs, _Meadow.longs + 0.3, Pose.head(side: -0.95))
      ..pose(
        _Meadow.longs + 0.25,
        _Meadow.longs + 0.7,
        const Pose(body: Bend(0, 0, -0.45), head: Bend(0, 0, -0.7)),
      )
      ..feel(_Meadow.longs, Mood.amazed);
    if (take.chosen == 1) _wear(loom, _loom.mask, on: true);
    loom.shown = t < _Meadow.jumps;
    _motes[1].rise(
      t,
      _Meadow.jumps,
      Spot(x: _seat.x, y: 0.4, z: _seat.z),
      wide: 0.25,
      tall: 2,
    );
  }

  static final _aside = Pose.head(side: 0.75);

  /// When he is on the island again.
  static const _back = _Meadow.jumps + 0.35;

  /// He has it, and only then he remembers where he is.
  void _loomRemembers(Take take) {
    final t = take.at;
    const picks = _Meadow.picks;
    final loom = _loom.actor
      ..enter(take, _island, turn: 0.5, mood: Mood.laughing)
      ..y += 0.25 * (1 - during(t, _back, _back + 0.15, _in))
      ..dip(0.12 * bump(t, _back + 0.14, _back + 0.4))
      ..gesture(
        picks - 0.4,
        picks + 0.5,
        const Pose(
          body: Bend(1.05),
          head: Bend(-0.5),
          leftArm: Bend(-0.4, -0.1),
        ),
        ease: 0.36,
      )
      ..reach(picks - 0.4, picks - 0.05, _loom.actor.rightArm, _stem)
      ..pose(picks + 0.1, picks + 0.5, const Pose(rightArm: Bend(-2.1, 0.12)))
      ..pose(picks + 0.15, picks + 0.5, Pose.head(side: 0.25, down: -0.2))
      ..feel(picks + 0.1, Mood.glad)
      // What was that sound?
      ..pose(
        _Meadow.sinks + 0.25,
        _Meadow.sinks + 0.55,
        Pose.head(side: 0.55, down: 0.6),
      )
      ..feel(_Meadow.sinks + 0.25, Mood.calm)
      ..feel(_Meadow.panics - 0.2, Mood.scared)
      ..pose(
        _Meadow.panics,
        _Meadow.panics + 0.14,
        const Pose(
          head: Bend(-0.1),
          body: Bend(-0.2),
          leftArm: Bend(-2.2, -0.2),
          rightArm: Bend(-2.75, 0.12),
        ),
        _out,
      )
      ..hop(_Meadow.panics, _Meadow.panics + 0.25, 0.25)
      ..turnTo(_Meadow.panics, _Meadow.panics + 0.3, 0.3)
      ..shiver(_Meadow.panics + 0.1, double.infinity);
    // It leaves the ground in the moment the hand is there.
    if (t >= picks) {
      final hand = loom.on(loom.rightArm, 1, -29);
      _dandelion.stand(
        Spot(x: hand.x, y: hand.y - 0.12, z: hand.z),
        turn: loom.turn,
      );
    }
    _motes[2].rise(
      t,
      _back,
      const Spot(x: -3.4, y: 0.2, z: 1.5),
      wide: 0.25,
      tall: 2.8,
    );
  }

  static final _stem = Spot(x: _flower.x, y: 0.2, z: _flower.z);

  void _annPlays(Take take) {
    final t = take.at;
    final ann = you.actor
      ..enter(take, const Spot(x: 7.2, y: 0, z: 3.4), mood: Mood.glad)
      ..walk(_Meadow.annComes - 0.3, _Meadow.looks - 0.1, _annStands)
      ..turnTo(_Meadow.looks - 0.1, _Meadow.looks + 0.2, -1.35)
      ..pose(_Meadow.looks, _Meadow.looks + 0.3, Pose.head(down: -0.45))
      ..feel(_Meadow.looks, Mood.amazed)
      ..feel(_Meadow.gapes, Mood.scared)
      ..pose(
        _Meadow.gapes + 0.15,
        _Meadow.gapes + 0.3,
        Pose.head(down: 0.65),
        _out,
      )
      ..turnTo(_Meadow.wants, _Meadow.wants + 0.5, -0.7)
      ..pose(_Meadow.wants, _Meadow.wants + 0.4, Pose.head())
      ..feel(_Meadow.wants, Mood.doubting)
      // The water, then who wants to get over it, then who can help.
      ..pose(
        _Meadow.asks + 0.8,
        _Meadow.asks + 1.1,
        Pose.head(side: -0.5, down: 0.4),
      )
      ..pose(
        _Meadow.asks + 1.9,
        _Meadow.asks + 2.2,
        Pose.head(side: -0.5, down: -0.25),
      )
      ..pose(_Meadow.asks + 3, _Meadow.asks + 3.4, Pose.head(side: 0.75))
      ..glance(_Meadow.asks + 0.8, side: -1)
      ..glance(_Meadow.asks + 3)
      ..feel(_Meadow.chosen, Mood.glad);
    you.dirt.shown = false;
    _pumpkin.shown = false;
    _wear(ann, you.mask, on: false);
    take.chosen == 0 ? _annBuilds(t) : _annMasks(t);
    const walks = _Meadow.crosses - 0.75;
    const sits = _Meadow.picnic + 1.55;
    ann
      ..walk(walks, walks + 0.95, _annWaits)
      ..turnTo(walks + 0.95, walks + 1.3, -1.1);
    if (take.chosen == 1) {
      // Where is he?
      ann
        ..pose(
          _Meadow.crosses + 0.1,
          _Meadow.crosses + 0.25,
          Pose.head(side: -0.5),
        )
        ..pose(
          _Meadow.crosses + 0.32,
          _Meadow.crosses + 0.5,
          Pose.head(side: 0.5),
        );
    }
    ann
      ..turnTo(_Meadow.across - 0.2, _Meadow.across + 0.1, -0.5)
      ..pose(_Meadow.across, _Meadow.across + 0.3, Pose.head(down: -0.3))
      ..gesture(_Meadow.across + 0.4, _Meadow.trusts + 0.5, Pose.cheers)
      ..feel(_Meadow.across, Mood.laughing)
      ..feel(_Meadow.picnic, Mood.amazed)
      // Around the table, with one look at the cake.
      ..turnTo(_Meadow.picnic + 0.1, _Meadow.picnic + 0.3, 1.0)
      ..walk(_Meadow.picnic + 0.3, sits - 0.3, _annSits)
      ..turnTo(sits - 0.35, sits - 0.1, -0.75)
      ..pose(sits - 0.3, sits - 0.1, Pose.head(down: 0.3))
      ..sit(sits, sits + 0.4, 0, legs: -1.55)
      ..pose(sits + 0.2, sits + 0.5, Pose.head())
      ..feel(sits + 0.3, Mood.glad)
      ..pose(_Meadow.boComes + 0.5, _Meadow.splits, Pose.head(side: -0.35))
      ..feel(_Meadow.splits, Mood.laughing)
      ..gesture(
        _Meadow.splits + 0.5,
        _Meadow.boGoes + 0.6,
        Pose(rightArm: Bend(-2.6, 0.3 + 0.25 * sin(t * 11))),
      )
      ..pose(
        _Meadow.jumps + 0.1,
        _Meadow.jumps + 0.4,
        Pose.head(side: -0.6, down: -0.1),
      )
      ..feel(_Meadow.jumps, Mood.amazed)
      ..feel(_Meadow.picks + 0.3, Mood.glad)
      ..show();
  }

  /// Puts down two blocks, the second one from on top of the first.
  void _annBuilds(double t) {
    final ann = you.actor
      ..walk(_Meadow.helps - 0.35, _Meadow.helps + 0.05, _annLays)
      ..turnTo(_Meadow.helps, _Meadow.helps + 0.2, -pi / 2)
      ..walk(lays.first + 0.15, lays.last - 0.25, _annSteps, free: false)
      // Before the chest, clear of the legs that walk.
      ..pose(
        _Meadow.helps - 0.35,
        _Meadow.helps - 0.2,
        const Pose(rightArm: Bend(-0.75)),
      );
    for (final at in lays) {
      ann
        ..gesture(
          at - 0.24,
          at + 0.24,
          const Pose(body: Bend(0.55), head: Bend(0.15)),
          ease: 0.18,
        )
        // Up, and then down over the water. The arm hangs from a body that
        // bends, so it has to stay well ahead of it.
        ..gesture(
          at - 0.3,
          at - 0.02,
          const Pose(rightArm: Bend(-1.35)),
          ease: 0.14,
        )
        ..gesture(
          at - 0.14,
          at + 0.24,
          const Pose(rightArm: Bend(-1.1)),
          ease: 0.12,
        )
        ..dip(0.2 * bump(t, at - 0.24, at + 0.24));
    }
    ann.pose(
      lays.last + 0.1,
      lays.last + 0.35,
      const Pose(rightArm: Bend(0, 0.05)),
    );
    you.dirt.shown =
        t > _Meadow.helps - 0.25 && t < lays.first ||
        t > lays.first + 0.2 && t < lays.last;
  }

  /// Brings the pumpkin around from behind her back, holds it before her face,
  /// and puts it on with both hands.
  void _annMasks(double t) {
    const from = _Meadow.helps;
    final ann = you.actor;
    final worn = t >= masked;
    final ahead = along(t, const [
      (from, -0.42, _soft),
      (from + 0.3, 0.55, _soft),
      (from + 0.55, 0.55, _even),
      (from + 0.8, 0, _soft),
    ]);
    final side = bump(t, from, from + 0.3) * 0.62;
    final high = along(t, const [
      (from, 0.85, _soft),
      (from + 0.3, 0.95, _soft),
      (from + 0.65, 2.06, _soft),
      (from + 0.8, 2.02, _even),
      (masked, 1.5, _in),
    ]);
    ann
      ..turnTo(from - 0.2, from + 0.1, -0.35)
      ..pose(from, from + 0.2, Pose.head());
    final turn = ann.turn;
    final middle = Spot(
      x: ann.x + sin(turn) * ahead + cos(turn) * side,
      y: high,
      z: ann.z + cos(turn) * ahead - sin(turn) * side,
    );
    for (final (arm, out) in [(ann.leftArm, -1), (ann.rightArm, 1)]) {
      ann
        ..reach(
          from,
          from + 0.2,
          arm,
          Spot(
            x: middle.x + cos(turn) * 0.42 * out,
            y: middle.y + 0.2,
            z: middle.z - sin(turn) * 0.42 * out,
          ),
        )
        ..pose(
          masked + 0.08,
          masked + 0.35,
          const Pose(leftArm: Bend(0, -0.17), rightArm: Bend(0, 0.17)),
        );
    }
    _pumpkin
      ..stand(middle, turn: turn)
      ..floor = 0
      ..shown = t > from && !worn;
    ann
      ..head.nod += 0.12 * bump(t, masked - 0.04, masked + 0.2)
      ..dip(0.05 * bump(t, masked - 0.02, masked + 0.18));
    _wear(ann, you.mask, on: worn);
  }

  /// Right into the table, without a clue. For Bo there is only grass.
  void _boPlays(Take take) {
    final t = take.at;
    const stops = _Meadow.squints - 0.3;
    bo
      ..enter(take, const Spot(x: 8.6, y: 0, z: -1.2), mood: Mood.proud)
      ..walk(_Meadow.boComes, stops, _boStands)
      ..turnTo(stops, stops + 0.3, 0.25)
      // Too fast to stop at once.
      ..pose(stops - 0.1, stops + 0.1, const Pose(body: Bend(0.14)), _out)
      ..pose(stops + 0.1, stops + 0.45, const Pose(body: Bend(0)))
      ..pose(
        _Meadow.squints - 0.2,
        _Meadow.squints + 0.1,
        const Pose(rightArm: Bend(-2.3, -0.3), body: Bend(0.12)),
      )
      ..pose(
        _Meadow.squints - 0.2,
        _Meadow.squints + 0.1,
        Pose.head(side: -0.5, down: 0.1),
      )
      ..feel(_Meadow.squints - 0.1, Mood.doubting)
      ..talk(_Meadow.squints + 0.1, _Meadow.squints + 0.9)
      ..pose(
        _Meadow.squints + 0.7,
        _Meadow.squints + 1.1,
        Pose.head(side: 0.5, down: 0.35),
      )
      ..pose(
        _Meadow.boGoes - 0.4,
        _Meadow.boGoes - 0.15,
        const Pose(
          body: Bend(0),
          head: Bend(0, 0.14),
          rightArm: Bend(-0.6, 0.6),
          leftArm: Bend(-0.6, -0.6),
        ),
      )
      ..pose(_Meadow.boGoes, _Meadow.boGoes + 0.25, Pose.rests)
      ..walk(
        _Meadow.boGoes,
        _Meadow.longs + 1.2,
        const Spot(x: 9.2, y: 0, z: -1.6),
      )
      ..shown = t > _Meadow.boComes && t < _Meadow.longs + 1.2
      ..show();
  }

  // The camera.

  @override
  double titled(Take take) =>
      take.at > _Meadow.lettered && take.at < _Meadow.boComes - 0.4 ? 0.3 : 0;

  @override
  List<Thing> whoMatters(Take take) {
    final t = take.at;
    return [
      _loom.actor,
      if (t > _Meadow.annComes + 0.9 && t < _Meadow.picks - 0.3) you.actor,
      if (t > _Meadow.squints - 0.7 && t < _Meadow.boGoes + 0.1) bo,
    ];
  }

  static const wide = Shot(
    eye: Spot(x: 0.9, y: 3.1, z: 10.9),
    look: Spot(x: -0.7, y: 1.35, z: 0.8),
    wide: 0.46,
    high: 0.3,
  );
  static const _dares = Shot(
    eye: Spot(x: -0.6, y: 1.3, z: 7.4),
    look: Spot(x: -2.5, y: 1.4, z: 1.4),
    wide: 0.36,
    high: 0.32,
  );

  /// On him while he shows what his jaw can do, over the shoulder of Ann.
  static const scare = Shot(
    eye: Spot(x: 0.35, y: 2.4, z: 8),
    look: Spot(x: -1.7, y: 2.2, z: 1.5),
    wide: 0.38,
    high: 0.3,
  );
  static const party = Shot(
    eye: Spot(x: 3.6, y: 2.2, z: 9.5),
    look: Spot(x: 2.3, y: 1.65, z: 0.8),
    wide: 0.42,
    high: 0.3,
  );

  /// With room for what he lifts over his head.
  static const _lifted = Shot(
    eye: Spot(x: 0.9, y: 3.2, z: 10.9),
    look: Spot(x: -0.6, y: 2.3, z: 0.8),
    wide: 0.53,
    high: 0.37,
  );

  /// Only he and what he cannot get over.
  static const _alone = Shot(
    eye: Spot(x: -0.4, y: 1.7, z: 8.8),
    look: Spot(x: -2.2, y: 2, z: 1.4),
    wide: 0.36,
    high: 0.34,
  );

  void _camera(Take take) {
    final t = take.at;
    wideness =
        during(t, _Meadow.picnic + 0.6, _Meadow.picnic + 1.1) *
        (1 - during(t, _Meadow.boComes - 0.3, _Meadow.boComes + 0.1));
    var at = _dares;
    for (final (from, to, shot) in [
      (_Meadow.recoil + 0.25, _Meadow.recoil + 1.05, wide),
      (_Meadow.gapes - 0.25, _Meadow.gapes + 0.15, scare),
      (_Meadow.wants - 0.3, _Meadow.wants + 0.6, wide),
      if (take.chosen == 0) ...[
        (_Meadow.crosses - 0.8, _Meadow.crosses + 0.2, _lifted),
        (_Meadow.trusts - 0.2, _Meadow.trusts + 0.5, wide),
      ],
      (_Meadow.picnic - 0.2, _Meadow.picnic + 1.4, party),
      (_Meadow.jumps - 0.2, _Meadow.jumps + 0.5, wide),
      (_Meadow.picks - 0.3, _Meadow.picks + 0.9, _alone),
    ]) {
      at = Shot.between(at, shot, during(t, from, to));
    }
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

  /// How much of the table only shimmers. For Bo there is none, so they stand
  /// wholly inside of it, and it lets them through before they are there.
  static double shimmersAt(double t) =>
      during(t, _Meadow.squints - 1.55, _Meadow.squints - 1.22) *
      (1 - during(t, _Meadow.boGoes + 0.78, _Meadow.boGoes + 1.1));

  @override
  void paint(Easel easel, Take take) {
    final t = take.at;
    easel
      ..sky(_sky, take.life)
      ..blocks(blocks, layer: _far)
      ..haze(StoryColors.dayLow, 0.16)
      ..blocks(blocks, layer: _ground)
      ..players(_path)
      ..blocks(blocks, layer: _bankSide)
      ..water(
        _water,
        take.life,
        dry: {
          for (final block in _path)
            if (block.shown && block.y > -1.1)
              (block.x.floor(), block.z.floor()),
        },
      )
      ..blocks(blocks, layer: _near)
      ..rings(_rings)
      ..motes(
        take.life,
        const Spot(x: 2.5, y: 0.2, z: 1.8),
        StoryColors.violetLight,
        0.8 * during(t, _Meadow.picnic, _Meadow.picnic + 0.4),
        wide: 2.6,
      );
    final passes = shimmersAt(t);
    easel.shadows(things);
    if (passes == 0) {
      easel.players(things);
    } else {
      easel
        ..players([
          for (final thing in things)
            if (!table.contains(thing)) thing,
        ])
        ..players(table, seen: 1 - 0.45 * passes);
    }
    easel.glow(
      const Spot(x: 2.7, y: 1, z: 1.25),
      2.6,
      StoryColors.violet,
      (0.12 + 0.12 * passes) * during(t, _Meadow.picnic, _Meadow.picnic + 0.4),
    );
  }

  @override
  void write(Easel easel, Take take) => easel.title(
    "PICNIC",
    above: "LOOM'S",
    at: take.at,
    from: _Meadow.lettered - 0.1,
    until: _Meadow.boComes - 0.2,
    color: StoryColors.violetLight,
    high: 0.2,
  );
}
