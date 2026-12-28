part of "../story.dart";

/// A little zombie has his first day as the guard of a gate. It shows a rule of
/// the game that changes, a dialogue with answers, a quest that is remembered, a
/// formula, and a cutscene that is made together.
class LittlestGatekeeper extends Tale {
  const LittlestGatekeeper();

  // When everything happens, in seconds.
  static const strike = 0.62;
  static const shadow = 0.95;
  static const recoil = 1.3;
  static const pipComes = 2.1;
  static const boo = 3.7;
  static const whisper = 5.0;
  static const asks = 6.7;
  static const chosen = 11.7;
  static const scare = 12.7;
  static const escape = 12.95;
  static const ticks = 15.3;
  static const glows = 18.2;
  static const opens = 18.9;
  static const cutscene = 20.5;

  /// The gate opens a little first, and all the way in the cutscene.
  static const rises = 21.3;
  static const chicken = 23.4;
  static const flaps = 24.5;
  static const mounts = 25.25;
  static const lettered = 27.0;
  static const charge = 29.7;

  @override
  String get name => "The littlest gatekeeper";
  @override
  double get ends => 32;
  @override
  double get rests => 28.3;
  @override
  Curtain get curtain => const FeatherCurtain();
  @override
  Shot get talks => GateScene.wide;

  @override
  Map<String, double> get moments => const {
    "The beginning": 0,
    "Boo": boo - 0.4,
    "The answers": asks + 0.4,
    "The escape": scare - 0.5,
    "Quest done": ticks - 0.5,
    "The gate": glows,
    "The chicken": rises,
    "The title": lettered + 1.3,
    "The charge": charge - 0.3,
  };

  static const _firstDay = "It's his first day.";

  @override
  Question get question => const Question(
    ["Hide in the cart!", "Build straight up!"],
    from: asks,
    until: chosen,
  );

  @override
  List<Line> get lines => const [
    Line(
      "boo.",
      from: boo,
      until: whisper,
      above: Spot(x: -1.05, y: 1.4, z: 1.8),
    ),
    Line(
      _firstDay,
      from: whisper + 0.25,
      until: chosen,
      above: Spot(x: 3.2, y: 2.25, z: 0.6),
      tail: 0.62,
    ),
    Line(
      "BOO!",
      from: scare,
      until: scare + 1.7,
      above: Spot(x: -1.05, y: 1.7, z: 1.8),
      loud: true,
    ),
  ];

  @override
  Task get task => const Task(
    "Scare a miner",
    icon: "pip front",
    from: ticks - 0.6,
    done: ticks,
    until: cutscene - 0.4,
  );

  @override
  List<From<TypewriterAct>> get acts => const [
    From(0, TypewriterAct.writing),
    From(shadow, TypewriterAct.surprised),
    From(pipComes + 0.3, TypewriterAct.writing),
    From(boo + 0.4, TypewriterAct.idle),
    From(whisper, TypewriterAct.writing),
    From(asks, TypewriterAct.pointingRight),
    From(chosen, TypewriterAct.writing),
    From(scare, TypewriterAct.idle),
    From(ticks, TypewriterAct.succeeded),
    From(glows - 0.4, TypewriterAct.thinking),
    From(opens, TypewriterAct.idle),
    From(cutscene, TypewriterAct.writing),
    From(rises, TypewriterAct.idle),
    From(mounts, TypewriterAct.surprised),
    From(lettered + 0.6, TypewriterAct.proud),
    From(charge + 0.2, TypewriterAct.hiding),
  ];

  @override
  List<From<CardBuilder>> get cards => [
    From(
      0,
      (clock) => _RuleCard(clock, title: "On Block Break", denies: strike),
    ),
    From(
      boo - 0.6,
      (clock) => _DialogueCard(
        clock,
        speaker: "Pip",
        portrait: "pip front",
        text: "boo.",
        said: boo,
      ),
    ),
    From(
      whisper - 0.1,
      (clock) => _OptionsCard(clock, title: _firstDay, question: question),
    ),
    From(chosen + 0.5, (clock) {
      final builds = clock.chosen == 1;
      return _ActionCard(
        clock,
        icon: builds ? Icons.layers_outlined : Icons.directions_run_rounded,
        title: builds ? "Dirt tower" : "Minecart escape",
        name: builds ? "Blocks" : "Vehicle",
        value: (at) => builds ? "${GateScene.blocksAt(at)} / 3" : "Minecart",
        runs: scare,
        done: scare + 1.2,
      );
    }),
    From(
      ticks - 0.6,
      (clock) => _QuestCard(clock, title: task.text, fact: "scares(Pip)"),
    ),
    From(
      glows - 0.4,
      (clock) => _FormulaCard(
        clock,
        title: "Open gate",
        fact: "scares",
        rest: "(Pip) >= ",
        number: "1",
        holds: glows,
        then: "True, so the gate opens",
      ),
    ),
    From(
      cutscene,
      (clock) => _SceneCard(
        clock,
        from: cutscene,
        until: ends,
        keys: const [cutscene + 0.95, chicken - 0.2, lettered, charge],
        second: const _Track(
          "Title",
          label: "Gatekeeper",
          brings: mounts + 0.5,
          lands: lettered,
        ),
      ),
    ),
  ];

  @override
  Scene scene(Pixels pixels) => GateScene(pixels);
}

typedef _Beats = LittlestGatekeeper;

class GateScene extends Scene {
  GateScene(super.pixels) {
    _build();
  }

  // The set.

  static const _doorway = Doorway(half: 2);
  static const _lanternLamp = Lamp(
    at: Spot(x: -3.5, y: 0.6, z: 3.5),
    color: StoryColors.lantern,
    reach: 11,
  );
  static const _gateLamp = Lamp(
    at: Spot(x: 0, y: 2.1, z: -3.2),
    color: StoryColors.soul,
    reach: 14,
    behind: _doorway,
  );
  static const _emeraldLamp = Lamp(
    at: Spot(x: 0, y: 2, z: 0.9),
    color: StoryColors.emerald,
    reach: 7,
  );

  static const _chamber = 0;
  static const _front = 1;

  @override
  late final Blocks blocks = Blocks(pixels, const [
    _lanternLamp,
    _gateLamp,
    _emeraldLamp,
  ]);

  void _build() {
    for (var x = -12; x < 13; x++) {
      for (var z = 0; z < 13; z++) {
        // A bed of gravel under the track, with a ragged edge.
        final off = min(z < 4 ? (x - 0.4).abs() : 9, x > 0 ? (z - 3).abs() : 9);
        final gravel = off + _dice(x, z, 3) * 1.4 < 2;
        blocks
          ..set(x, -1, z, gravel ? "gravel" : "stone")
          ..set(x, 8, z, "deepslate");
      }
      for (var y = 0; y < 8; y++) {
        if (x >= -2 && x < 2 && y < 4) continue;
        final hewn = x >= -3 && x < 3 && y < 5;
        for (final z in const [-1, -2]) {
          blocks.set(x, y, z, hewn ? "deepslate bricks" : _rock(x, y, z));
        }
        // Rock comes out of the wall further from the gate.
        final out = max(0, max(-x - 5, x - 5)) * 0.24 + max(0, y - 5) * 0.4;
        for (var z = 0; z < 4; z++) {
          if (x >= -4 && x < 5 && y <= 5) break;
          if (out - z * 0.42 <= _dice(x, y, z + 3) * 0.8 + 0.12) break;
          blocks.set(x, y, z, _rock(x, y, z));
        }
      }
    }
    // The chamber behind the gate.
    for (var z = -11; z < -2; z++) {
      for (var x = -6; x < 6; x++) {
        for (var y = -1; y < 7; y++) {
          final inside = x >= -4 && x < 4 && y >= 0 && y < 6 && z > -11;
          if (!inside) blocks.set(x, y, z, "deepslate");
        }
      }
    }
    for (var x = -2; x < 2; x++) {
      for (final z in const [-1, -2]) {
        blocks.set(x, -1, z, "smooth deepslate");
      }
    }
    // Timber that holds the mine up. Mum hides behind the right one.
    for (var y = 0; y < 6; y++) {
      blocks.set(-6, y, 1, "spruce log");
      if (y > 2) blocks.set(4, y, 1, "spruce log");
    }
    for (var x = -7; x < 6; x++) {
      blocks.set(x, 6, 1, "spruce planks");
    }
    // The track comes out of the gate and bends to the right.
    for (var z = -9; z < 3; z++) {
      blocks.lay(0, 0, z, "rail");
    }
    blocks.lay(0, 0, 3, "rail bend");
    for (var x = 1; x < 13; x++) {
      blocks.lay(x, 0, 3, "rail across");
    }
    blocks.build(
      inside: (0, 1, 3),
      layer: (x, y, z) => z < -2 ? _chamber : _front,
    );
  }

  static String _rock(int x, int y, int z) {
    final high = y + (_dice(x, z, 17) * 2).floor();
    if (const {(-4, 3), (-4, 4), (-5, 4), (3, 5), (5, 3)}.contains((x, y))) {
      return "emerald ore";
    }
    return high > 5 ? "deepslate" : "stone";
  }

  late final _miner = Miner(pixels);
  late final player = _miner.actor;
  late final pip = babyZombie(pixels);
  late final mum = zombieMum(pixels);
  late final chicken = Chicken(pixels);
  late final _cart = minecart(pixels);
  late final _lantern = lantern(pixels);
  late final _emerald = Box(0, 16, 8, 32, 32, 2, pixels.all("emerald blocks"));
  late final _door = Thing(
    Joint(boxes: [Box(0, 0, 0, 64, 64, 16, pixels.all("door")), _emerald]),
    round: 0,
  )..z = -0.7;
  late final _set = [
    _lantern,
    _cart,
    for (final (block, x, y, z) in const [
      ("barrel", -1.5, 0.0, 3.5),
      ("barrel", -1.5, 1.0, 3.5),
      ("barrel", -4.5, 0.0, 4.5),
      ("spruce log", 4.5, 0.0, 1.5),
      ("spruce log", 4.5, 1.0, 1.5),
      ("spruce log", 4.5, 2.0, 1.5),
    ])
      looseBlock(pixels, block)
        ..x = x
        ..y = y
        ..z = z
        ..floor = y > 0 ? -9 : 0,
  ];
  late final _tower = [
    for (var i = 0; i < 5; i++)
      looseBlock(pixels, "dirt")
        ..x = _towerAt.x
        ..y = i.toDouble()
        ..z = _towerAt.z
        ..floor = i > 0 ? -9 : 0,
  ];
  late final _chips = Burst(pixels, "emerald block", count: 11, shines: 0.5);
  late final _dust = [
    for (var i = 0; i < 4; i++) Burst(pixels, "gravel", count: 14),
  ];
  late final _hearts = Hearts(pixels);

  @override
  List<Thing> get things => [
    ..._set,
    ..._tower,
    _chips,
    ..._dust,
    _hearts,
    player,
    mum,
    pip,
    chicken,
  ];

  // Where everybody goes.

  static const _strikesFrom = Spot(x: 0.95, y: 0, z: 0.95);
  static const _playerHome = Spot(x: 0.95, y: 0, z: 1.75);
  static const _pipHides = Spot(x: -2.35, y: 0, z: 2.5);
  static const _pipStands = Spot(x: -1.15, y: 0, z: 1.8);
  static const _mumHides = Spot(x: 4.5, y: 0, z: 0.55);
  static const _mumPeeks = Spot(x: 3.45, y: 0, z: 0.6);
  static const _mumStands = Spot(x: 3.1, y: 0, z: 0.75);
  static const _cartHome = Spot(x: 2.5, y: 0, z: 3.5);
  static const _towerAt = Spot(x: 2.5, y: 0, z: 1.5);

  static const double _toWall = pi + 0.75;
  static const double _toPip = -1.25;
  static const double _toUs = 0.25;

  @override
  void play(Take take) {
    final t = take.at;
    for (final thing in [_chips, _hearts, ..._dust]) {
      thing.shown = false;
    }
    _gate(take);
    _play(take);
    take.chosen == 1 ? _climb(take) : _dive(take);
    player.show();
    _chick(t);
    _scare(take);
    _mumPlays(take);
    _camera(take);
  }

  // The player.

  void _play(Take take) {
    final p = player
      ..enter(
        take,
        _strikesFrom,
        turn: _toWall,
        pose: const Pose(rightArm: Bend(-1.9), head: Bend(-0.15)),
      );
    final t = take.at;
    _miner.pickaxe.shown = true;
    // The swing, which bounces off.
    p
      ..pose(0, _Beats.strike - 0.24, const Pose(rightArm: Bend(-2.9)), _out)
      ..pose(
        _Beats.strike - 0.2,
        _Beats.strike,
        const Pose(rightArm: Bend(-1.15)),
        _in,
      )
      ..pose(
        _Beats.strike,
        _Beats.strike + 0.16,
        const Pose(rightArm: Bend(-2.2)),
        _out,
      )
      ..hop(_Beats.strike - 0.3, _Beats.strike + 0.18, 0.3)
      // First the head sees the shadow, then the rest turns around.
      ..pose(
        _Beats.shadow + 0.1,
        _Beats.recoil,
        const Pose(head: Bend(-0.3, 0, -0.9)),
        _out,
      )
      ..feel(_Beats.shadow + 0.15, Mood.scared)
      ..move(_Beats.recoil, _Beats.recoil + 0.3, _playerHome, _out)
      ..hop(_Beats.recoil, _Beats.recoil + 0.3, 0.4)
      ..turnTo(_Beats.recoil, _Beats.recoil + 0.25, _toPip)
      ..pose(_Beats.recoil, _Beats.recoil + 0.16, Pose.guards, _out)
      ..pose(
        _Beats.recoil,
        _Beats.recoil + 0.25,
        const Pose(head: Bend(-0.2)),
        _out,
      )
      ..shiver(_Beats.recoil + 0.2, _Beats.boo - 0.4)
      // The little one is not so bad.
      ..pose(_Beats.boo - 0.5, _Beats.boo + 0.4, Pose.rests)
      ..pose(_Beats.boo - 0.5, _Beats.boo + 0.4, const Pose(head: Bend(0.22)))
      ..feel(_Beats.boo - 0.4, Mood.doubting)
      ..feel(_Beats.boo + 0.9, Mood.calm)
      // Looks at Mum when she whispers, and at us before the answer.
      ..turnTo(_Beats.whisper + 0.1, _Beats.whisper + 0.45, 0.95)
      ..pose(_Beats.whisper + 0.1, _Beats.whisper + 0.45, Pose.head(side: 0.85))
      ..feel(_Beats.whisper + 0.5, Mood.amazed)
      ..turnTo(_Beats.asks - 0.5, _Beats.asks - 0.1, _toUs)
      ..pose(_Beats.asks - 0.5, _Beats.asks - 0.1, Pose.head())
      ..feel(_Beats.asks - 0.3, Mood.glad)
      ..glance(_Beats.asks + 1.2, side: -1)
      ..glance(_Beats.asks + 2.4)
      ..turnTo(_Beats.chosen + 0.1, _Beats.chosen + 0.5, _toPip)
      ..feel(_Beats.scare, Mood.scared);
    if (t >= _Beats.escape + 0.28) _miner.pickaxe.shown = false;
  }

  /// Plays along, and hides in the cart with the boots out.
  void _dive(Take take) {
    final t = take.at;
    const jumps = _Beats.escape + 0.28;
    const lands = _Beats.escape + 0.98;
    const up = _Beats.ticks + 0.5;
    final ride =
        0.12 * bump(t, _Beats.escape + 0.9, _Beats.escape + 1.3) +
        7 * during(t, _Beats.charge + 0.45, _Beats.charge + 1.9, _in);
    _cart
      ..stand(_cartHome, turn: pi / 2)
      ..x = _cartHome.x + ride
      ..y = 0.03 * bump(t, _Beats.charge + 0.3, _Beats.charge + 0.42)
      ..roll = shake(t, lands, speed: 24, lasts: 0.8) * 0.05;
    final p = player;
    if (t < _Beats.escape) return;
    p
      ..hop(_Beats.escape, jumps, 0.25)
      ..turnTo(_Beats.escape, _Beats.escape + 0.2, 0.75)
      ..pose(_Beats.escape, _Beats.escape + 0.2, Pose.cheers, _out);
    if (t < jumps) return;
    if (t < up) {
      // Over in one bow. They turn around their middle, not their feet.
      final fly = during(t, jumps, lands, _even);
      final over = during(t, jumps + 0.12, lands - 0.02) * 3.05;
      final sinks = during(t, up - 0.3, up - 0.05, _in);
      const middle = 1.0;
      final bow = sin(over) * middle;
      final kicks = t > lands
          ? sin((t - lands) * 22) * 0.5 * (1 - during(t, lands, lands + 1))
          : 0.0;
      p
        ..x = _mix(p.x, _cartHome.x + ride, fly) - bow * sin(p.turn)
        ..z = _mix(p.z, _cartHome.z, fly) - bow * cos(p.turn)
        ..y =
            sin(fly * pi) * 1.1 +
            _mix(middle, 0.78, fly) -
            cos(over) * middle -
            sinks * 0.95
        ..pose(
          jumps,
          lands,
          const Pose(leftLeg: Bend(0.4), rightLeg: Bend(-0.4)),
        )
        ..pose(
          lands,
          lands + 0.05,
          Pose(leftLeg: Bend(kicks), rightLeg: Bend(-kicks)),
        );
      p.whole.nod = over;
      if (t > lands) {
        // What is under the rim cannot be seen, and has no room there.
        p.head.shown = p.leftArm.shown = p.rightArm.shown = false;
      }
      return;
    }
    // Up again, with only the face over the edge, and later in real fear.
    final fear = during(t, _Beats.charge + 0.1, _Beats.charge + 0.35, _out);
    final peeks = during(t, up, up + 0.45, _over);
    p
      ..x = _cartHome.x + ride
      ..z = _cartHome.z
      ..y = _mix(-1.5, -0.6, peeks) + 0.02 * sin(take.life * 2.1) + fear * 0.12
      ..turn = -0.5
      ..pose(0, 0, Pose.arms(-1.25, 0.1))
      ..feel(up, Mood.glad)
      ..wave(up + 0.7, up + 1.9)
      ..turnTo(_Beats.flaps + 0.6, _Beats.mounts + 0.4, -0.9)
      ..feel(_Beats.flaps + 0.6, Mood.amazed)
      ..feel(_Beats.charge + 0.05, Mood.scared)
      ..shiver(_Beats.charge + 0.1, _Beats.charge + 3);
    p.leftLeg.shown = p.rightLeg.shown = false;
    p.body.boxes.first.shown = peeks > 0.9;
  }

  /// When each block of the tower is put down.
  static double _places(int block) => block < 3
      ? _Beats.escape + 0.34 + block * 0.3
      : _Beats.charge + 0.42 + (block - 3) * 0.3;

  /// How many blocks of the tower are there.
  static int blocksAt(double t) =>
      [0, 1, 2].where((block) => t >= _places(block)).length;

  /// Builds straight up, and has a seat there.
  void _climb(Take take) {
    final t = take.at;
    _cart.stand(_cartHome, turn: pi / 2);
    for (final (i, block) in _tower.indexed) {
      block.shown = t >= _places(i);
    }
    final p = player;
    if (t < _Beats.escape) return;
    p
      ..move(_Beats.escape, _Beats.escape + 0.26, _towerAt)
      ..hop(_Beats.escape, _Beats.escape + 0.26, 0.3)
      ..turnTo(_Beats.escape, _Beats.escape + 0.3, -0.5)
      // Looks down at the block that goes under the feet.
      ..pose(
        _Beats.escape,
        _Beats.escape + 0.2,
        const Pose(
          rightArm: Bend(-0.7),
          leftArm: Bend(-2.6, -0.4),
          head: Bend(0.5),
        ),
      );
    for (var i = 0; i < 5; i++) {
      final at = _places(i);
      p
        ..y += during(t, at - 0.16, at, _out)
        ..hop(at - 0.16, at + 0.2, 0.16);
    }
    const sits = _Beats.ticks + 0.1;
    const again = _Beats.charge + 0.1;
    final seated =
        during(t, sits, sits + 0.3) * (1 - during(t, again, again + 0.2));
    p
      ..y -= seated * 0.62
      ..z += seated * 0.3
      ..pose(sits, sits + 0.3, Pose.sits)
      ..pose(
        sits,
        sits + 0.3,
        const Pose(
          leftArm: Bend(-0.2, -0.2),
          rightArm: Bend(-0.2, 0.2),
          head: Bend(0.2),
        ),
      )
      ..turnTo(sits, sits + 0.3, -0.25)
      ..feel(_Beats.ticks, Mood.glad)
      ..wave(_Beats.ticks + 0.9, _Beats.ticks + 2.1)
      ..pose(
        _Beats.flaps + 0.6,
        _Beats.mounts + 0.3,
        const Pose(head: Bend(0.4)),
      )
      ..feel(_Beats.flaps + 0.6, Mood.amazed)
      ..pose(again, again + 0.2, Pose.rests)
      ..pose(
        again,
        again + 0.2,
        const Pose(
          rightArm: Bend(-0.7),
          leftArm: Bend(-2.6, -0.4),
          head: Bend(0.5),
        ),
      )
      ..feel(_Beats.charge, Mood.scared);
  }

  // Pip.

  void _scare(Take take) {
    final t = take.at;
    if (t > _Beats.chicken) return _ride(take);
    final joy =
        during(t, _Beats.ticks, _Beats.ticks + 0.1) *
        (1 - during(t, _Beats.glows - 0.3, _Beats.glows));
    pip
      // Behind the barrels he makes his shadow as large as he can.
      ..enter(take, _pipHides, turn: 2.45, pose: Pose.cheers, mood: Mood.fierce)
      ..pose(_Beats.pipComes - 0.2, _Beats.pipComes + 0.15, Pose.undead)
      ..feel(_Beats.pipComes, Mood.calm)
      ..walk(_Beats.pipComes, _Beats.boo - 0.3, _pipStands, free: false)
      ..turnTo(_Beats.boo - 0.35, _Beats.boo - 0.1, 0.9)
      ..talk(_Beats.boo, _Beats.boo + 0.3)
      ..feel(_Beats.boo + 0.5, Mood.glad)
      // Practises with his back to them.
      ..turnTo(_Beats.whisper + 0.5, _Beats.whisper + 0.9, -0.6)
      ..feel(_Beats.whisper + 0.9, Mood.fierce);
    for (var i = 0; i < 3; i++) {
      final from = _Beats.whisper + 1.2 + i * 1.9;
      pip.gesture(from, from + 1.1, Pose.cheers);
    }
    pip
      ..turnTo(_Beats.scare - 0.4, _Beats.scare - 0.1, 0.9)
      ..pose(_Beats.scare - 0.1, _Beats.scare + 0.08, Pose.cheers, _out)
      ..hop(_Beats.scare - 0.06, _Beats.scare + 0.28, 0.4)
      ..feel(_Beats.scare - 0.05, Mood.fierce)
      // At first he cannot believe it. Then he jumps.
      ..pose(_Beats.scare + 1.5, _Beats.scare + 1.9, Pose.arms(-0.5))
      ..feel(_Beats.scare + 1.5, Mood.amazed)
      ..turnTo(_Beats.scare + 1.9, _Beats.ticks, _toUs + 0.2)
      ..pose(_Beats.ticks - 0.05, _Beats.ticks + 0.1, Pose.cheers, _out)
      ..feel(_Beats.ticks, Mood.laughing)
      ..turnTo(_Beats.glows + 0.1, _Beats.glows + 0.45, 2.75)
      ..pose(_Beats.glows - 0.2, _Beats.glows + 0.2, Pose.undead);
    pip.y += (sin((t - _Beats.ticks) * 8.4).abs() * joy) * 0.6;
    pip.show();
  }

  /// Comes to look at the chicken, and is on it before he knows.
  void _ride(Take take) {
    final t = take.at;
    const leaps = _Beats.mounts - 0.32;
    pip
      ..enter(take, const Spot(x: 3.4, y: 0, z: -3.5), pose: Pose.undead)
      ..walk(
        _Beats.flaps - 0.05,
        leaps - 0.03,
        const Spot(x: 1.65, y: 0, z: -2.9),
        free: false,
      );
    final back = chicken.spot;
    final seat = Spot(
      x: back.x,
      y: back.y + chicken.whole.y / 16 + 0.36,
      z: back.z - 0.08,
    );
    final charges = t > _Beats.charge ? (sin(t * 26) * 0.1).abs() : 0.0;
    pip
      ..feel(_Beats.flaps, Mood.amazed)
      ..move(leaps, _Beats.mounts, seat, _even)
      ..hop(leaps, _Beats.mounts, 0.2)
      ..turnTo(leaps, _Beats.mounts, chicken.turn)
      ..pose(leaps, _Beats.mounts, Pose.sits)
      ..feel(_Beats.mounts, Mood.scared)
      // First he holds on, then he finds out what he is now.
      ..pose(_Beats.lettered - 0.35, _Beats.lettered, Pose.cheers, _over)
      ..feel(_Beats.lettered - 0.2, Mood.proud)
      ..feel(_Beats.charge, Mood.laughing);
    pip
      ..y += charges
      ..roll = shake(t, _Beats.mounts, speed: 15, lasts: 1.1) * 0.3
      ..shown = t > _Beats.flaps - 0.1
      ..show();
  }

  // Mum.

  void _mumPlays(Take take) {
    final t = take.at;
    mum
      ..enter(take, _mumHides, turn: -0.5)
      ..move(_Beats.whisper - 0.1, _Beats.whisper + 0.3, _mumPeeks)
      // A hand beside her mouth.
      ..pose(
        _Beats.whisper - 0.1,
        _Beats.whisper + 0.3,
        const Pose(
          rightArm: Bend(-2.2, 0.15),
          head: Bend(0.1, 0.12, -0.2),
          body: Bend(0, 0.06),
        ),
      )
      ..talk(_Beats.whisper + 0.25, _Beats.whisper + 1.5)
      ..move(_Beats.escape, _Beats.escape + 0.3, _mumHides)
      // So proud, with both hands on her heart.
      ..move(_Beats.ticks + 0.35, _Beats.ticks + 0.75, _mumStands)
      ..pose(_Beats.ticks + 0.35, _Beats.ticks + 0.75, Pose.rests)
      ..pose(
        _Beats.ticks + 0.35,
        _Beats.ticks + 0.75,
        const Pose(
          leftArm: Bend(-1.25, 0.6),
          rightArm: Bend(-1.25, -0.6),
          head: Bend(0, -0.14),
        ),
      )
      ..feel(_Beats.ticks + 0.4, Mood.glad)
      ..turnTo(_Beats.glows + 0.15, _Beats.glows + 0.5, -2.2)
      ..feel(_Beats.glows, Mood.amazed)
      ..turnTo(_Beats.mounts, _Beats.lettered - 0.5, -0.7)
      ..feel(_Beats.lettered, Mood.laughing)
      ..feel(_Beats.charge + 0.2, Mood.scared)
      ..move(_Beats.charge + 0.35, _Beats.charge + 0.7, _mumHides, _in)
      ..show();
    _hearts.rise(t, _Beats.ticks + 0.9, const Spot(x: 3.0, y: 2.25, z: 1.0));
  }

  // The chicken.

  void _chick(double t) {
    final trots = during(
      t,
      _Beats.mounts + 0.35,
      _Beats.lettered - 0.1,
      Curves.easeInOut,
    );
    final runs = during(
      t,
      _Beats.charge,
      _Beats.charge + 1.75,
      Curves.easeInQuad,
    );
    final windsUp = bump(t, _Beats.charge - 0.4, _Beats.charge + 0.1);
    final flaps =
        during(t, _Beats.flaps, _Beats.flaps + 0.08) *
        (1 - during(t, _Beats.mounts + 0.25, _Beats.mounts + 0.6));
    chicken
      ..enter(
        Spot(
          x: 0.5 + 0.35 * runs,
          y: 0,
          z: _mix(-2.6, 2.3, trots) - windsUp * 0.35 + runs * 7.4,
        ),
      )
      ..whole.y += bump(t, _Beats.flaps, _Beats.flaps + 0.3) * 3
      ..step(
        trots * 14 + runs * 26,
        bump(t, _Beats.mounts + 0.3, _Beats.lettered) +
            during(t, _Beats.charge - 0.05, _Beats.charge + 0.1),
      )
      ..flap(t, max(flaps, during(t, _Beats.charge, _Beats.charge + 0.2)))
      ..head.roll =
          0.42 *
          during(t, _Beats.chicken, _Beats.chicken + 0.18, _over) *
          (1 - during(t, _Beats.flaps, _Beats.flaps + 0.08))
      ..head.nod = 0.3 * windsUp;
  }

  // The gate and its light.

  void _gate(Take take) {
    final t = take.at;
    final up = along(t, const [
      (_Beats.opens, 0, _soft),
      (_Beats.opens + 0.3, 0.6, _over),
      (_Beats.opens + 0.45, 0.5, _soft),
      (_Beats.rises, 0.5, _soft),
      (_Beats.rises + 1.5, 4.2, Curves.easeInOutQuad),
      (_Beats.rises + 1.65, 4.05, _out),
    ]);
    _door
      ..y = up
      ..x =
          shake(t, _Beats.strike, lasts: 0.3) * 0.03 +
          (t > _Beats.rises && t < _Beats.rises + 1.5
              ? sin(t * 61) * 0.02
              : 0) +
          shake(t, _Beats.opens, lasts: 0.6) * 0.03;
    final glow = along(t, const [
      (_Beats.strike, 0.1, _soft),
      (_Beats.strike + 0.05, 0.8, _out),
      (_Beats.strike + 0.6, 0.1, _soft),
      (_Beats.glows, 0.1, _soft),
      (_Beats.glows + 0.4, 1.3, _over),
      (_Beats.rises, 0.9, _soft),
      (_Beats.rises + 1.3, 0, _soft),
    ]);
    _emerald.shines = (0.2 + glow * 0.7).clamp(0, 1);
    final flicker =
        0.97 + 0.02 * sin(take.life * 9.1) + 0.015 * sin(take.life * 23.7);
    // Before the cutscene the lantern leaves the stage to the gate.
    final dims = 1 - 0.45 * during(t, _Beats.opens, _Beats.cutscene);
    light = Light(
      lamps: const [_lanternLamp, _gateLamp, _emeraldLamp],
      strengths: [
        2.7 * flicker * dims,
        1.5 * during(t, _Beats.opens, _Beats.opens + 0.8, _out),
        glow,
      ],
      open: up,
      air: 1 - 0.15 * during(t, _Beats.opens, _Beats.cutscene),
      fill: 1 + 0.6 * during(t, _Beats.chicken - 0.8, _Beats.chicken - 0.2),
    );
    _lantern.stand(const Spot(x: -3.5, y: 0, z: 3.5));
    for (final block in _tower) {
      block.shown = false;
    }
    _chips.fly(t, _Beats.strike, const Spot(x: 0.3, y: 1.9, z: 0.3), up: 3);
    for (final (i, (since, from, wide)) in const [
      (_Beats.opens, Spot(x: 0, y: 0, z: 0.1), 1.7),
      (_Beats.rises, Spot(x: 0, y: 0, z: 0.1), 1.7),
      (_Beats.rises + 1.5, Spot(x: 0, y: 3.9, z: 0.1), 1.6),
      (_Beats.recoil + 0.3, _playerHome, 0.2),
    ].indexed) {
      _dust[i].puff(t, since, from, gap: wide);
    }
  }

  // The camera.

  /// How the mine is seen while everybody plays in it.
  static const wide = Shot(
    eye: Spot(x: 3.4, y: 3.1, z: 10.9),
    look: Spot(x: -0.15, y: 1.9, z: 1.2),
    wide: 0.42,
    high: 0.27,
  );
  static const _before = Shot(
    eye: Spot(x: 0.75, y: 0.6, z: 6.6),
    look: Spot(x: 0.1, y: 1.6, z: -3),
    wide: 0.42,
    high: 0.32,
  );
  static const _close = Shot(
    eye: Spot(x: 0.75, y: 0.62, z: -0.4),
    look: Spot(x: 0.5, y: 0.6, z: -2.6),
    wide: 0.33,
    high: 0.29,
  );
  static const _hero = Shot(
    eye: Spot(x: 1.2, y: 0.8, z: 9.8),
    look: Spot(x: 0.8, y: 1.9, z: 0),
    wide: 0.42,
    high: 0.32,
  );

  void _camera(Take take) {
    final t = take.at;
    wideness =
        during(t, _Beats.cutscene - 0.1, _Beats.cutscene + 0.6) *
        (1 - during(t, _Beats.charge + 1.7, _Beats.charge + 1.95));
    final arrives = during(
      t,
      _Beats.cutscene,
      _Beats.cutscene + 0.95,
      Curves.easeInOutSine,
    );
    final pushes = during(t, _Beats.rises + 0.55, _Beats.chicken - 0.2);
    final backs = during(t, _Beats.mounts - 0.2, _Beats.lettered - 0.1);
    var at = Shot.between(wide, _before, arrives);
    at = Shot.between(at, _close, pushes);
    at = Shot.between(at, _hero, backs);
    // On the title the camera keeps going closer, ever so slowly.
    final nears =
        during(t, _Beats.lettered, _Beats.charge + 0.6, Curves.easeInOutSine) *
        0.6;
    final knock =
        shake(t, _Beats.strike, lasts: 0.35) * 0.05 +
        shake(t, _Beats.opens) * 0.04 +
        shake(t, _Beats.lettered + 0.1) * 0.06 +
        (t > _Beats.charge ? sin(t * 40) * 0.025 : 0);
    // Slow air in the hands of who holds the camera, but never in the pause.
    final still =
        during(t, _Beats.cutscene + 1, _Beats.chicken - 0.2) *
        (1 - during(t, _Beats.mounts, _Beats.lettered));
    final slow = 0.05 * (1 - still);
    // Further back for who builds straight up.
    final climbs = take.chosen == 1
        ? during(t, _Beats.escape, _Beats.escape + 1.1) * (1 - arrives)
        : 0.0;
    shot = Shot(
      eye: Spot(
        x: at.eye.x + sin(take.life * 0.31) * slow * 2,
        y: at.eye.y + knock + sin(take.life * 0.43) * slow,
        z: at.eye.z - nears + climbs * 1.9,
      ),
      look: Spot(
        x: at.look.x,
        y: at.look.y + knock * 0.6 + climbs * 0.35,
        z: at.look.z,
      ),
      wide: at.wide,
      high: at.high,
    );
  }

  @override
  void paint(Easel easel, Take take) {
    final t = take.at;
    final behind = [
      for (final thing in [chicken, pip])
        if (thing.shown && thing.z < -2) thing,
    ];
    final gate = light.strengths[1];
    if (light.open > 0) {
      // Until the camera is close, who is in there is only a shape.
      final seen =
          0.1 + 0.9 * during(t, _Beats.chicken - 0.75, _Beats.chicken - 0.2);
      easel
        ..blocks(blocks, layer: _chamber)
        ..glow(
          const Spot(x: 0, y: 2.4, z: -9.4),
          6.5,
          StoryColors.soulGlow,
          0.2 * gate,
        )
        ..shadows(behind)
        ..players(behind, share: seen);
    }
    easel
      ..players([_door])
      ..blocks(blocks, layer: _front);
    if (light.open > 0) {
      easel.shaft(
        2,
        min(4, light.open),
        StoryColors.soulGlow,
        0.12 * gate * min(1, light.open / 4),
      );
    }
    final before = [
      for (final thing in things)
        if (!behind.contains(thing)) thing,
    ];
    easel
      ..wallShadow(
        pip,
        _lanternLamp,
        strength:
            during(t, _Beats.shadow - 0.25, _Beats.shadow + 0.25, _out) *
            (1 - during(t, _Beats.opens, _Beats.cutscene)),
        // The whole of it has to be in the picture.
        most: 3.1,
      )
      ..shadows(before)
      ..players(before)
      ..glow(_lanternLamp.at, 2.4, StoryColors.lanternGlow, 0.24)
      ..glow(
        Spot(x: 0, y: 2 + light.open, z: 0),
        2.2,
        StoryColors.emeraldGlow,
        0.25 * light.strengths[2],
      )
      ..motes(
        take.life,
        const Spot(x: -3, y: 0.3, z: 3),
        StoryColors.warmMote,
        1,
      )
      ..motes(
        take.life,
        const Spot(x: 0.2, y: 0.3, z: 2.2),
        StoryColors.coldMote,
        gate * light.open / 4,
      );
  }

  @override
  void write(Easel easel, Take take) => easel.title(
    "GATEKEEPER",
    above: "THE",
    at: take.at,
    from: _Beats.lettered - 0.1,
    until: _Beats.charge + 1.2,
  );
}
