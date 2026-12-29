part of "../story.dart";

/// A little zombie has his first day as the guard of a gate. It shows a rule of
/// the game that changes, a dialogue with answers, a quest that is remembered, a
/// formula, and a cutscene that is made together.
class LittlestGatekeeper extends Tale {
  const LittlestGatekeeper();

  // When everything happens, in seconds.
  // The curtain before it is open at one, so nothing that counts comes earlier.
  static const raises = 1.05;
  static const strike = 1.6;
  static const shadow = 1.95;
  static const recoil = 2.3;
  static const pipComes = 3.05;
  static const boo = 4.6;
  static const whisper = 5.9;
  static const asks = 7.6;
  static const chosen = 12.2;
  static const scare = 13.1;
  static const escape = 13.4;
  static const ticks = 15.9;
  static const glows = 18.7;
  static const opens = 19.4;
  static const cutscene = 21.1;

  /// The gate opens a little first, and all the way in the cutscene.
  static const rises = 21.9;
  static const double chicken = 24;
  static const flaps = 25.1;
  static const mounts = 26.05;
  static const double lettered = 28;
  static const charge = 30.8;

  @override
  String get name => "The littlest gatekeeper";
  @override
  double get ends => 33;
  @override
  double get rests => 29.4;
  @override
  Curtain get curtain => const FeatherCurtain(from: Spot(x: 1.2, y: 0.9, z: 8));
  @override
  Shot get talks => GateScene.wide;

  @override
  Map<String, double> get moments => const {
    "The beginning": 0,
    "The strike": strike - 0.4,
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
      above: Spot(x: -0.75, y: 1.5, z: 2.3),
    ),
    Line(
      _firstDay,
      from: whisper + 0.25,
      until: chosen,
      above: Spot(x: 3.4, y: 2.3, z: 0.6),
      tail: 0.62,
    ),
    Line(
      "BOO!",
      from: scare,
      until: scare + 1.3,
      above: Spot(x: -0.75, y: 1.9, z: 2.3),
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
        value: (at) =>
            builds ? "${min(GateScene.blocksAt(at), 3)} / 3" : "Minecart",
        runs: scare,
        done: clock.chosen == 1 ? GateScene.places.last : GateScene.lands,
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

  @override
  Tale get tale => const LittlestGatekeeper();

  // The set.

  static const _doorway = Doorway(half: 2, high: 4);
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
    }
    for (var x = -7; x < 6; x++) {
      // A part of it broke off, above where somebody could build a tower.
      if (x < 1 || x > 2) blocks.set(x, 6, 1, "spruce planks");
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

  late final miner = Miner(pixels);
  late final player = miner.actor;
  late final pip = babyZombie(pixels);
  late final mum = zombieMum(pixels);
  late final chicken = Chicken(pixels);
  late final cart = minecart(pixels);

  /// What the player throws away, and what stays there until the end.
  late final _thrown = Thing(
    Joint(boxes: [Box(0, -8, 0, 16, 16, 1, pixels.all("pickaxe"), item: true)]),
    round: 0,
  );
  late final _lantern = Lantern(pixels);
  late final _emerald = Box(0, 16, 8, 32, 32, 2, pixels.all("emerald blocks"));
  late final _door = Thing(
    Joint(boxes: [Box(0, 0, 0, 64, 64, 16, pixels.all("door")), _emerald]),
    round: 0,
  )..z = -0.7;
  late final _set = [
    _lantern,
    cart,
    for (final (block, x, y, z) in const [
      ("barrel", -1.5, 0.0, 3.5),
      ("barrel", -1.5, 1.0, 3.5),
      ("barrel", -4.5, 0.0, 4.5),
      ("spruce log", 4.5, 0.0, 1.5),
      ("spruce log", 4.5, 1.0, 1.5),
      ("spruce log", 4.5, 2.0, 1.5),
      ("spruce log", 4.5, 3.0, 1.5),
      ("spruce log", 4.5, 4.0, 1.5),
      ("spruce log", 4.5, 5.0, 1.5),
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
  late final _crumbs = [
    for (var i = 0; i < 5; i++) Burst(pixels, "dirt", count: 8),
  ];
  late final _hearts = Hearts(pixels);

  @override
  List<Thing> get things => [
    ..._set,
    ..._tower,
    _chips,
    ..._dust,
    ..._crumbs,
    _hearts,
    _thrown,
    player,
    mum,
    pip,
    chicken,
  ];

  // Where everybody goes.

  static const _playerWaits = Spot(x: 0.7, y: 0, z: 1.3);
  static const _strikesFrom = Spot(x: 0.8, y: 0, z: 0.36);
  static const _playerHome = Spot(x: 0.95, y: 0, z: 1.75);
  static const _pipHides = Spot(x: -2.5, y: 0, z: 1.9);
  static const _pipStands = Spot(x: -0.75, y: 0, z: 2.3);
  static const _mumHides = Spot(x: 5, y: 0, z: 0.35);
  static const _mumPeeks = Spot(x: 3.35, y: 0, z: 0.55);

  /// Beside whoever is in the cart, for who looks from the front.
  static const _mumStands = Spot(x: 4, y: 0, z: 0.3);
  static const _cartHome = Spot(x: 2.5, y: 0, z: 3.5);
  static const _towerAt = Spot(x: 1.9, y: 0, z: 1.5);

  static const double _toWall = pi + 0.85;

  /// To the little one, with a face that can still be seen.
  static const double _toPip = -0.6;
  static const double _toUs = 0.25;

  @override
  void play(Take take) {
    final t = take.at;
    for (final thing in [_chips, _hearts, ..._dust, ..._crumbs]) {
      thing.shown = false;
    }
    _gate(take);
    _play(take);
    _throw(t);
    take.chosen == 1 ? _climb(take) : _dive(take);
    player.show();
    _chick(take);
    _scare(take);
    _mumPlays(take);
    _camera(take);
  }

  // The player.

  static const _low = Pose(rightArm: Bend(-0.9));

  void _play(Take take) {
    final t = take.at;
    const strike = _Beats.strike;
    const recoil = _Beats.recoil;
    player
      ..enter(take, _playerWaits, turn: _toWall, pose: _low, mood: Mood.glad)
      // One big swing, which goes with the whole body, and bounces off.
      ..pose(
        _Beats.raises,
        strike - 0.18,
        const Pose(
          rightArm: Bend(-2.95),
          leftArm: Bend(-0.5, -0.1),
          body: Bend(-0.14),
          head: Bend(-0.05),
        ),
        _out,
      )
      ..move(strike - 0.2, strike, _strikesFrom, _in)
      ..pose(
        strike - 0.1,
        strike,
        const Pose(
          rightArm: Bend(-1.32),
          leftArm: Bend(0.4, -0.1),
          body: Bend(0.24),
          head: Bend(-0.2),
          leftLeg: Bend(-0.35),
          rightLeg: Bend(0.35),
        ),
        _in,
      )
      ..pose(
        strike + 0.05,
        strike + 0.17,
        const Pose(
          rightArm: Bend(-2.6),
          leftArm: Bend(-0.3, -0.3),
          body: Bend(-0.15),
          leftLeg: Bend(0),
          rightLeg: Bend(0),
        ),
        _out,
      )
      ..move(strike + 0.05, strike + 0.25, _playerWaits, _out)
      ..pose(
        strike + 0.3,
        recoil,
        const Pose(rightArm: Bend(-1), body: Bend(0)),
      )
      // First the head sees the shadow, then the rest turns around.
      ..pose(
        _Beats.shadow + 0.12,
        recoil - 0.05,
        const Pose(head: Bend(-0.35, 0, -0.5)),
        _out,
      )
      ..feel(_Beats.shadow + 0.15, Mood.scared)
      ..move(recoil, recoil + 0.3, _playerHome, _out)
      ..hop(recoil, recoil + 0.3, 0.35)
      ..turnTo(recoil, recoil + 0.3, _toPip)
      ..pose(recoil, recoil + 0.16, Pose.guards, _out)
      ..pose(recoil, recoil + 0.25, Pose.head(down: -0.1), _out)
      ..shiver(recoil + 0.2, _Beats.boo - 0.4)
      // The little one is not so bad.
      ..pose(_Beats.boo - 0.5, _Beats.boo + 0.3, Pose.rests)
      ..pose(_Beats.boo - 0.5, _Beats.boo + 0.3, Pose.head(down: 0.24))
      ..feel(_Beats.boo - 0.4, Mood.doubting)
      ..feel(_Beats.boo + 0.9, Mood.glad)
      // Looks at Mum when she whispers.
      ..turnTo(_Beats.whisper + 0.1, _Beats.whisper + 0.45, 0.95)
      ..pose(_Beats.whisper + 0.1, _Beats.whisper + 0.45, Pose.head(side: 0.7))
      ..feel(_Beats.whisper + 0.4, Mood.amazed)
      ..turnTo(_Beats.asks - 0.5, _Beats.asks - 0.1, _toUs)
      ..pose(_Beats.asks - 0.5, _Beats.asks - 0.1, Pose.head())
      ..feel(_Beats.asks - 0.3, Mood.glad)
      // Into the cart? Or up?
      ..feel(_Beats.asks + 1, Mood.doubting)
      ..pose(
        _Beats.asks + 1,
        _Beats.asks + 1.3,
        Pose.head(side: 0.35, down: 0.45),
      )
      ..pose(
        _Beats.asks + 2.1,
        _Beats.asks + 2.4,
        Pose.head(side: 0.4, down: -0.5),
      )
      ..pose(_Beats.asks + 3.2, _Beats.asks + 3.5, Pose.head(side: -0.1))
      ..feel(_Beats.asks + 3.2, Mood.glad)
      ..turnTo(_Beats.chosen + 0.1, _Beats.chosen + 0.5, _toPip)
      ..pose(_Beats.chosen + 0.1, _Beats.chosen + 0.5, Pose.head(down: 0.2))
      ..feel(_Beats.scare, Mood.scared)
      ..pose(
        _Beats.scare,
        _Beats.scare + 0.12,
        const Pose(body: Bend(-0.16), head: Bend(-0.2)),
        _out,
      );
    // In the cart they come up from below, in every other place they do not.
    player.leftArm.y = player.rightArm.y = 10;
    miner.pickaxe.shown = t < _throws;
    miner.dirt.shown = false;
  }

  /// When the pickaxe leaves the hand, on the way up.
  static const _throws = _Beats.escape + 0.12;
  static const double _landed = _throws + 0.74;
  static const _drops = Spot(x: -0.25, y: 0.06, z: 3.6);

  void _throw(double t) {
    final flies = during(t, _throws, _landed, _even);
    final at = mixed(const Spot(x: 1.35, y: 2.5, z: 1.8), _drops, flies);
    _thrown
      ..stand(
        Spot(x: at.x, y: at.y + 4 * 1.3 * flies * (1 - flies), z: at.z),
        turn: 0.7,
      )
      // Around twice, and flat on the ground at the end.
      ..whole.nod = pi / 2 + (1 - flies) * 4 * pi
      ..shown = t >= _throws;
    _dust[3].puff(t, _landed, Spot(x: _drops.x, y: 0, z: _drops.z));
  }

  /// When the player is in the cart, upside down.
  static const lands = _Beats.escape + 1;

  /// When the head comes over the edge again.
  static const _peeks = _Beats.ticks + 0.75;

  /// Plays along, and hides in the cart with the boots out.
  void _dive(Take take) {
    final t = take.at;
    const jumps = _Beats.escape + 0.3;
    const leaves = _Beats.ticks + 0.1;
    const pushes = _Beats.charge + 0.45;
    final goes = during(t, pushes, pushes + 1.7, Curves.easeInQuad);
    final ride = 0.12 * bump(t, lands - 0.05, lands + 0.35) + 8 * goes;
    // It rattles over every sleeper.
    final rattles = goes > 0 ? sin(ride * 2 * pi * 2.5).abs() * 0.02 : 0.0;
    final jolt = -0.08 * bump(t, pushes - 0.03, pushes + 0.3);
    cart
      ..stand(_cartHome, turn: pi / 2)
      ..x = _cartHome.x + ride
      ..y = rattles
      ..whole.nod =
          (shake(t, lands, speed: 24, lasts: 0.8) +
                  shake(t, leaves + 0.3, speed: 17, lasts: 0.8)) *
              0.05 +
          jolt;
    if (t < _Beats.escape) return;
    final p = player
      ..turnTo(_Beats.escape - 0.05, _Beats.escape + 0.2, 0.9)
      ..pose(_Beats.escape, _Beats.escape + 0.14, Pose.cheers, _out)
      ..pose(
        _Beats.escape,
        _Beats.escape + 0.14,
        const Pose(body: Bend(0), head: Bend(-0.1)),
      );
    if (t < jumps) {
      p
        ..hop(_Beats.escape, _Beats.escape + 0.2, 0.16)
        ..dip(0.09 * during(t, jumps - 0.12, jumps, _out));
      return;
    }
    if (t < leaves) return _headFirst(t, jumps, ride);
    if (t < _peeks) return _flip(t, leaves, ride);
    _peek(take, ride, pushes);
  }

  /// How high the middle of somebody is who stands on their head in the cart.
  static const double _onHead = 1.4;

  /// Where the middle of somebody is who sits in the cart, from its middle. The
  /// legs just fit along it.
  static const _seat = Spot(x: 4.5 / 16, y: 10 / 16, z: 0);

  /// Over in one bow, around the middle of the body, with the arms ahead as who
  /// dives, and then on their head with the boots out.
  void _headFirst(double t, double jumps, double ride) {
    const middle = 1.0;
    final fly = during(t, jumps, lands, _even);
    final over = during(t, jumps + 0.08, lands - 0.08, Curves.easeInOutSine);
    final kicks = t > lands
        ? sin((t - lands) * 14) * 0.3 * (1 - during(t, lands, lands + 1.3))
        : 0.0;
    final p = player
      // Along the cart, where there is room for legs.
      ..turnTo(jumps, lands - 0.1, pi / 2, steps: false);
    p
      ..tumble(
        Spot(
          x: _mix(
            p.x,
            _cartHome.x + ride,
            during(t, jumps, lands - 0.12, _even),
          ),
          y: 4 * 1.2 * fly * (1 - fly) + _mix(middle, _onHead, fly),
          z: _mix(p.z, _cartHome.z, fly),
        ),
        over * pi,
        half: middle,
      )
      ..pose(
        jumps + 0.02,
        jumps + 0.24,
        const Pose(
          leftArm: Bend(-3.05, -0.05),
          rightArm: Bend(-3.05, 0.05),
          head: Bend(0.12),
        ),
      )
      ..pose(
        jumps,
        lands,
        const Pose(leftLeg: Bend(0.25, -0.06), rightLeg: Bend(-0.25, 0.06)),
      )
      // There is only room for the head, so the arms go over the edge.
      ..pose(lands - 0.3, lands - 0.12, _onEdge)
      ..pose(
        lands,
        lands + 0.05,
        Pose(leftLeg: Bend(kicks, -0.06), rightLeg: Bend(-kicks, 0.06)),
      );
  }

  static const _onEdge = Pose(
    leftArm: Bend(0, -1.62),
    rightArm: Bend(0, 1.62),
    head: Bend(0),
  );

  /// One push with the arms, over sideways, and down on their seat.
  void _flip(double t, double leaves, double ride) {
    final flight = during(t, leaves + 0.1, _peeks, _even);
    final over = during(t, leaves + 0.1, _peeks - 0.2, Curves.easeInOutSine);
    final tilt = pi * (1 - over);
    final middle = Spot(
      x: _cartHome.x + ride + _seat.x * flight,
      y:
          _mix(_onHead, _seat.y, flight) +
          4 * 1.15 * flight * (1 - flight) -
          0.05 * bump(t, leaves, leaves + 0.12),
      z: _cartHome.z,
    );
    player
      ..stand(
        Spot(x: middle.x, y: middle.y - cos(tilt), z: middle.z + sin(tilt)),
        turn: -pi / 2,
      )
      ..whole.roll = tilt
      ..pose(0, 0, _onEdge)
      ..pose(0, 0, const Pose(leftLeg: Bend(0), rightLeg: Bend(0)))
      ..pose(leaves + 0.1, leaves + 0.3, _tucked)
      ..pose(_peeks - 0.25, _peeks, _ducks);
  }

  static const _tucked = Pose(
    leftArm: Bend(-2.4, -0.3),
    rightArm: Bend(-2.4, 0.3),
    leftLeg: Bend(-pi / 2),
    rightLeg: Bend(-pi / 2),
  );

  /// As low as there is room for.
  static const _ducks = Pose(
    leftArm: Bend(-2.45),
    rightArm: Bend(-2.45),
    body: Bend(0.75),
    head: Bend(-0.55),
  );

  /// Sits there. The eyes first, then one hand after the other on the end of the
  /// cart, and later in real fear.
  void _peek(Take take, double ride, double pushes) {
    final t = take.at;
    final rises = during(t, _peeks + 0.25, _peeks + 0.6, _soft);
    final p = player
      ..stand(
        Spot(x: _cartHome.x + ride + _seat.x, y: _seat.y - 1, z: _cartHome.z),
        turn: -pi / 2,
      )
      ..pose(0, 0, Pose.rests)
      ..pose(0, 0, _tucked)
      ..pose(0, 0, _ducks)
      ..feel(_peeks, Mood.amazed)
      ..feel(_peeks + 0.9, Mood.glad)
      ..pose(
        _peeks + 0.25,
        _peeks + 0.6,
        const Pose(body: Bend(0.1), head: Bend(0)),
      )
      ..pose(_peeks + 0.35, _peeks + 0.6, Pose.head(side: -0.45), _soft)
      ..pose(_peeks + 0.9, _peeks + 1.2, Pose.head(side: 0.2))
      ..pose(_Beats.cutscene, _Beats.cutscene + 0.4, Pose.head())
      ..feel(_Beats.flaps + 0.6, Mood.amazed)
      ..feel(_Beats.charge + 0.05, Mood.scared)
      ..pose(
        _Beats.charge + 0.05,
        _Beats.charge + 0.15,
        Pose.head(side: -0.3, down: -0.15),
        _out,
      )
      // Back, and then away from there with everything they have.
      ..pose(_Beats.charge + 0.2, pushes - 0.05, const Pose(body: Bend(-0.12)))
      ..pose(pushes - 0.05, pushes + 0.1, const Pose(body: Bend(0.4)), _out)
      ..pose(pushes + 0.5, pushes + 0.8, const Pose(body: Bend(0.15)));
    // They look the other way than the cart, and tip along with it.
    p.whole.nod = -cart.whole.nod;
    // The feet stay along the cart, and the rest turns to us and to the gate.
    final turns = _mix(
      1.2,
      0.85,
      during(t, _Beats.flaps + 0.6, _Beats.mounts + 0.4),
    );
    p.body.turn = turns * 0.45 * rises;
    p.head.turn += turns * (0.25 + 0.3 * rises);
    p.shiver(_Beats.charge + 0.1, _Beats.charge + 3);
    for (final (arm, side, at) in [
      (p.leftArm, -1.0, _peeks + 0.3),
      (p.rightArm, 1.0, _peeks + 0.46),
    ]) {
      p.reach(
        at + 0.12,
        at + 0.24,
        arm,
        Spot(
          x: _cartHome.x + ride - 9 / 16,
          y: 0.9,
          z: _cartHome.z + side * 0.3,
        ),
        _in,
      );
    }
    p.wave(_peeks + 1.4, _peeks + 2.5);
  }

  /// When each block of the tower is put down. The last one before the quest is
  /// done takes some courage.
  static const places = [
    _Beats.escape + 0.5,
    _Beats.escape + 0.92,
    lands + 0.6,
  ];
  static const _again = [_Beats.charge + 0.55, _Beats.charge + 0.9];

  static const _all = [...places, ..._again];

  /// How many blocks of the tower are there.
  static int blocksAt(double t) => _all.where((at) => t >= at).length;

  /// Builds straight up, and has a seat there.
  void _climb(Take take) {
    final t = take.at;
    cart
      ..stand(_cartHome, turn: pi / 2)
      ..whole.nod = 0;
    for (final (i, block) in _tower.indexed) {
      // It settles where it is put.
      final comes = during(t, _all[i], _all[i] + 0.08, _out);
      block
        ..whole.resize(_mix(0.8, 1, comes))
        ..roll = i == 2 ? shake(t, _all[i], speed: 22, lasts: 0.7) * 0.05 : 0
        ..shown = t >= _all[i];
      _crumbs[i].puff(
        t,
        _all[i],
        Spot(x: _towerAt.x, y: i.toDouble(), z: _towerAt.z),
        gap: 0.45,
      );
    }
    if (t < _Beats.escape) return;
    const builds = Pose(
      rightArm: Bend(-0.75),
      leftArm: Bend(-2.6, -0.4),
      head: Bend(0.55),
      body: Bend(0.08),
    );
    final p = player
      ..move(_Beats.escape, _Beats.escape + 0.26, _towerAt)
      ..hop(_Beats.escape, _Beats.escape + 0.26, 0.25)
      ..turnTo(_Beats.escape, _Beats.escape + 0.3, -0.35)
      ..pose(_Beats.escape, _Beats.escape + 0.12, Pose.cheers, _out)
      ..pose(_Beats.escape + 0.2, _Beats.escape + 0.36, builds);
    const sits = _Beats.ticks + 0.35;
    const again = _Beats.charge + 0.15;
    // To the edge first, and then down on it.
    final edge =
        during(t, sits, sits + 0.2) *
        (1 - during(t, again + 0.14, again + 0.3));
    final down =
        during(t, sits + 0.16, sits + 0.4) *
        (1 - during(t, again, again + 0.18, _out));
    final swings = down * min(1, max(0, t - sits - 0.6));
    p
      ..pose(sits, sits + 0.3, const Pose(body: Bend(0), head: Bend(0.15)))
      ..feel(_Beats.ticks, Mood.glad)
      ..turnTo(sits, sits + 0.2, 0)
      ..z += edge * 0.63
      ..y -= down * 0.625
      ..pose(
        sits + 0.16,
        sits + 0.4,
        Pose(
          leftArm: const Bend(-0.12, -0.26),
          rightArm: const Bend(-0.12, 0.26),
          leftLeg: Bend(-0.45 + 0.35 * swings * sin(t * 6.9)),
          rightLeg: Bend(-0.45 + 0.35 * swings * sin(t * 5.8 + 2)),
        ),
      )
      ..wave(_Beats.ticks + 1.4, _Beats.ticks + 2.5)
      ..pose(
        _Beats.flaps + 0.6,
        _Beats.mounts + 0.3,
        Pose.head(side: -0.3, down: 0.4),
      )
      ..feel(_Beats.flaps + 0.6, Mood.amazed)
      ..pose(again, again + 0.2, Pose.rests)
      ..pose(again + 0.1, again + 0.3, builds)
      ..feel(_Beats.charge, Mood.scared);
    for (final at in _all) {
      p
        ..y += during(t, at - 0.2, at, _out)
        ..hop(at - 0.2, at + 0.12, 0.14)
        // Back with the block, and down with it under the boots.
        ..gesture(
          at - 0.3,
          at - 0.06,
          const Pose(rightArm: Bend(-1.7)),
          ease: 0.12,
        )
        ..gesture(
          at - 0.1,
          at + 0.12,
          const Pose(rightArm: Bend(0.1, 0.1)),
          ease: 0.1,
        );
    }
    miner.dirt.shown =
        t > _Beats.escape + 0.24 && t < places.first ||
        t > places[0] + 0.14 && t < places[1] ||
        t > places[1] + 0.2 && t < places[2] ||
        t > again + 0.2 && t < _again[0] ||
        t > _again[0] + 0.12 && t < _again[1];
  }

  // Pip.

  void _scare(Take take) {
    final t = take.at;
    if (t > _Beats.chicken) return _ride(take);
    const asks = _Beats.asks;
    final joy =
        during(t, _Beats.ticks, _Beats.ticks + 0.1) *
        (1 - during(t, _Beats.glows - 0.3, _Beats.glows));
    pip
      // Behind the barrels he makes his shadow as large as he can.
      ..enter(take, _pipHides, turn: 2.45, pose: Pose.cheers, mood: Mood.fierce)
      ..pose(_Beats.pipComes - 0.2, _Beats.pipComes + 0.15, Pose.undead)
      ..feel(_Beats.pipComes, Mood.calm)
      ..walk(_Beats.pipComes, _Beats.boo - 0.3, _pipStands, free: false)
      ..turnTo(_Beats.boo - 0.35, _Beats.boo - 0.1, 1.1)
      ..talk(_Beats.boo, _Beats.boo + 0.3)
      ..feel(_Beats.boo + 0.5, Mood.glad)
      // Practises for us, away from them.
      ..turnTo(_Beats.whisper + 0.5, _Beats.whisper + 0.9, -0.3)
      ..feel(_Beats.whisper + 0.9, Mood.fierce)
      ..gesture(asks - 0.7, asks + 0.2, Pose.cheers)
      ..gesture(asks + 0.5, asks + 1.3, Pose.cheers)
      // Was that it? He looks at Mum, and she shows him how.
      ..turnTo(asks + 1.45, asks + 1.7, 0.95)
      ..feel(asks + 1.4, Mood.doubting)
      ..feel(asks + 2.6, Mood.amazed)
      ..turnTo(asks + 2.9, asks + 3.2, -0.3)
      ..feel(asks + 3.1, Mood.fierce)
      ..gesture(asks + 3.3, asks + 4.3, Pose.arms(-3, 0.35), ease: 0.14)
      ..hop(asks + 3.3, asks + 3.55, 0.12)
      ..turnTo(_Beats.scare - 0.4, _Beats.scare - 0.1, 1.1)
      ..dip(0.1 * bump(t, _Beats.scare - 0.3, _Beats.scare - 0.04))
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
    const leaps = _Beats.mounts - 0.36;
    pip
      ..enter(take, const Spot(x: -2.9, y: 0, z: -2.75), pose: Pose.undead)
      ..walk(
        _Beats.flaps - 0.1,
        leaps - 0.12,
        const Spot(x: -0.95, y: 0, z: -2.65),
        free: false,
      )
      ..dip(0.1 * bump(t, leaps - 0.14, leaps + 0.04));
    final back = chicken.spot;
    final seat = Spot(
      x: back.x,
      y: back.y + chicken.whole.y / 16 + 0.36,
      z: back.z - 0.2,
    );
    final charges = t > _Beats.charge ? (sin(t * 26) * 0.1).abs() : 0.0;
    pip
      ..feel(_Beats.flaps, Mood.amazed)
      ..move(leaps, _Beats.mounts, seat, _even)
      ..hop(leaps, _Beats.mounts, 0.55)
      ..turnTo(leaps, _Beats.mounts, chicken.turn, steps: false)
      ..pose(
        leaps,
        _Beats.mounts - 0.1,
        const Pose(leftLeg: Bend(-0.2, -0.75), rightLeg: Bend(-0.2, 0.75)),
      )
      ..pose(
        _Beats.mounts - 0.14,
        _Beats.mounts,
        const Pose(leftLeg: Bend(-1.35, -0.5), rightLeg: Bend(-1.35, 0.5)),
      )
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
    const whisper = _Beats.whisper;
    const asks = _Beats.asks;
    mum
      ..enter(take, _mumHides, turn: -0.5)
      // Around the log with the head first, and then the rest.
      ..pose(
        whisper - 0.35,
        whisper - 0.1,
        const Pose(body: Bend(0, 0.22), head: Bend(0, 0.1, -0.2)),
      )
      ..walk(whisper - 0.2, whisper + 0.25, _mumPeeks)
      ..turnTo(whisper + 0.25, whisper + 0.4, -0.5)
      // A hand beside her mouth.
      ..pose(
        whisper + 0.1,
        whisper + 0.35,
        const Pose(
          rightArm: Bend(-2.2, 0.15),
          leftArm: Bend(0, -0.05),
          head: Bend(0.1, 0.12, -0.2),
          body: Bend(0, 0.06),
        ),
      )
      ..talk(whisper + 0.25, whisper + 1.5)
      ..pose(asks - 0.2, asks + 0.2, Pose.rests)
      ..pose(asks - 0.2, asks + 0.2, Pose.head(side: -0.45))
      ..feel(asks, Mood.glad)
      // Like this.
      ..gesture(asks + 1.8, asks + 2.7, Pose.arms(-2.6, 0.3))
      ..feel(asks + 1.8, Mood.fierce)
      ..feel(asks + 2.75, Mood.glad)
      // So proud, with both hands on her heart.
      ..walk(_Beats.escape, _Beats.escape + 0.45, _mumHides)
      ..walk(_Beats.ticks + 0.35, _Beats.ticks + 0.85, _mumStands)
      ..turnTo(_Beats.ticks + 0.85, _Beats.ticks + 1.05, -0.45)
      ..pose(
        _Beats.ticks + 0.65,
        _Beats.ticks + 1,
        const Pose(
          leftArm: Bend(-1.25, 0.6),
          rightArm: Bend(-1.25, -0.6),
          head: Bend(0, -0.14),
        ),
      )
      ..feel(_Beats.ticks + 0.4, Mood.glad)
      ..turnTo(_Beats.glows + 0.15, _Beats.glows + 0.5, -2.2)
      ..feel(_Beats.glows, Mood.amazed)
      ..turnTo(_Beats.mounts, _Beats.lettered - 0.8, -0.55)
      ..feel(_Beats.lettered - 1, Mood.laughing)
      ..feel(_Beats.charge + 0.2, Mood.scared)
      ..pose(_Beats.charge + 0.15, _Beats.charge + 0.3, Pose.rests)
      ..walk(_Beats.charge + 0.35, _Beats.charge + 0.75, _mumHides)
      ..show();
    _hearts.rise(t, _Beats.ticks + 1, const Spot(x: 4, y: 2.25, z: 0.4));
  }

  // The chicken.

  void _chick(Take take) {
    final t = take.at;
    const charge = _Beats.charge;
    final trots = during(
      t,
      _Beats.mounts + 0.4,
      _Beats.lettered - 0.1,
      Curves.easeInOut,
    );
    // As far as the lens, which the beak then fills until the feathers do.
    final runs = during(
      min(t, charge + 1.38),
      charge,
      charge + 1.7,
      Curves.easeInQuad,
    );
    final windsUp = bump(t, charge - 0.4, charge + 0.1);
    final flaps =
        during(t, _Beats.flaps, _Beats.flaps + 0.08) *
        (1 - during(t, _Beats.mounts + 0.3, _Beats.mounts + 0.7));
    chicken
      ..enter(
        Spot(
          // Right into the camera.
          x: 0.5 + 0.7 * min(1, runs * 1.4),
          y: 0,
          z:
              _mix(-2.6, 2.3, trots) -
              windsUp * 0.35 +
              runs * (take.chosen == 1 ? 11 : 8.7),
        ),
      )
      ..whole.y +=
          bump(t, _Beats.flaps, _Beats.flaps + 0.3) * 3 -
          bump(t, _Beats.mounts, _Beats.mounts + 0.3) * 1.5
      // Impatient, behind the door.
      ..tap(
        bump(t, _Beats.opens + 0.75, _Beats.opens + 0.9) +
            bump(t, _Beats.opens + 0.95, _Beats.opens + 1.1),
      )
      ..lightClaws(
        0.55 *
            during(t, _Beats.opens, _Beats.opens + 0.3) *
            (1 - during(t, _Beats.chicken - 0.8, _Beats.chicken - 0.2)),
      );
    final goes =
        bump(t, _Beats.mounts + 0.35, _Beats.lettered) +
        during(t, charge - 0.05, charge + 0.1);
    if (goes > 0) chicken.step(trots * 14 + runs * 30, goes);
    chicken
      ..flap(t, max(flaps, during(t, charge, charge + 0.2)))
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
      (_Beats.opens + 0.3, 0.94, _out),
      (_Beats.opens + 0.45, 0.9, _soft),
      (_Beats.rises, 0.9, _soft),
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
    _lantern
      ..burn(take.life)
      ..stand(const Spot(x: -3.5, y: 0, z: 3.5));
    for (final block in _tower) {
      block.shown = false;
    }
    _chips.fly(t, _Beats.strike, const Spot(x: -0.3, y: 1.4, z: 0), up: 3);
    for (final (i, (since, from, wide)) in const [
      (_Beats.opens, Spot(x: 0, y: 0, z: 0.1), 1.3),
      (_Beats.rises, Spot(x: 0, y: 0, z: 0.1), 1.3),
      (_Beats.recoil + 0.3, _playerHome, 0.2),
    ].indexed) {
      _dust[i].puff(t, since, from, gap: wide);
    }
  }

  // The camera.

  @override
  double titled(Take take) =>
      take.at > _Beats.lettered && take.at < _Beats.charge ? 0.3 : 0;

  @override
  List<Thing> whoMatters(Take take) {
    final t = take.at;
    if (t > _Beats.cutscene) {
      return [
        if (t > _Beats.chicken - 0.2 && t < _Beats.charge) ...[
          chicken,
          if (t > _Beats.flaps + 0.35) pip,
          if (t > _Beats.lettered - 0.2) player,
        ],
      ];
    }
    return [
      player,
      if (t > _Beats.pipComes + 0.4) pip,
      if (t > _Beats.whisper + 0.25 && t < _Beats.escape ||
          t > _Beats.ticks + 0.85)
        mum,
    ];
  }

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

  /// With room for who comes to the chicken.
  static const _both = Shot(
    eye: Spot(x: 0.35, y: 1.05, z: 0.75),
    look: Spot(x: -0.1, y: 0.95, z: -2.6),
    wide: 0.44,
    high: 0.34,
  );
  static const _hero = Shot(
    eye: Spot(x: 1.2, y: 0.8, z: 9.8),
    look: Spot(x: 1, y: 1.95, z: 0),
    wide: 0.42,
    high: 0.32,
  );

  /// With who sits on the tower.
  static const _tall = Shot(
    eye: Spot(x: 1.2, y: 1.3, z: 12),
    look: Spot(x: 1, y: 3.5, z: 0),
    wide: 0.42,
    high: 0.4,
  );

  void _camera(Take take) {
    final t = take.at;
    const charge = _Beats.charge;
    wideness =
        during(t, _Beats.cutscene - 0.1, _Beats.cutscene + 0.6) *
        (1 - during(t, charge + 1.4, charge + 1.6));
    final arrives = during(
      t,
      _Beats.cutscene,
      _Beats.cutscene + 0.95,
      Curves.easeInOutSine,
    );
    var at = Shot.between(wide, _before, arrives);
    for (final (from, to, shot) in [
      (_Beats.rises + 0.55, _Beats.chicken - 0.2, _close),
      // Back a little first, so the leap is seen, and then all the way.
      (_Beats.flaps - 0.05, _Beats.flaps + 0.45, _both),
      (
        _Beats.mounts + 0.3,
        _Beats.lettered - 0.1,
        take.chosen == 1 ? _tall : _hero,
      ),
    ]) {
      at = Shot.between(at, shot, during(t, from, to));
    }
    // On the title the camera keeps going closer, ever so slowly.
    final nears =
        during(t, _Beats.lettered, charge + 0.6, Curves.easeInOutSine) * 0.6;
    final knock =
        shake(t, _Beats.strike, lasts: 0.35) * 0.05 +
        shake(t, _Beats.opens) * 0.04 +
        shake(t, _Beats.lettered + 0.1) * 0.06 +
        (t > charge ? sin(t * 40) * 0.025 : 0);
    // Slow air in the hands of who holds the camera, but never in the pause.
    final still =
        during(t, _Beats.cutscene + 1, _Beats.chicken - 0.2) *
        (1 - during(t, _Beats.mounts, _Beats.lettered));
    final slow = 0.05 * (1 - still);
    // Further back for who builds straight up, once everybody has shouted.
    final climbs = take.chosen == 1
        ? during(t, _Beats.escape + 0.7, _Beats.escape + 1.7) * (1 - arrives)
        : 0.0;
    shot = Shot(
      eye: Spot(
        x: at.eye.x + sin(take.life * 0.31) * slow * 2,
        y: at.eye.y + knock + sin(take.life * 0.43) * slow,
        z: at.eye.z - nears + climbs * 1.9,
      ),
      look: Spot(
        x: at.look.x,
        y: at.look.y + knock * 0.6 + climbs * 0.6,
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
      )
      ..wallShadow(
        pip,
        _lanternLamp,
        recess: _doorway,
        deep: 0.2,
        rises: during(t, _Beats.shadow, _Beats.shadow + 0.35, _out),
        strength: 1 - during(t, _Beats.opens, _Beats.cutscene),
        // The whole of it has to be in the picture.
        most: 3.1,
        // With every step there is less to be afraid of.
        near: during(t, _Beats.pipComes, _Beats.boo - 0.5, Curves.easeOutSine),
      )
      ..shadows(before)
      ..players(before)
      ..glow(_lanternLamp.at, 2.4, StoryColors.lanternGlow, 0.24)
      ..glow(
        Spot(x: 0, y: 2 + light.open, z: 0),
        2.2,
        StoryColors.emeraldGlow,
        0.25 * light.strengths[2],
      );
  }

  @override
  void write(Easel easel, Take take) => easel.title(
    "GATEKEEPER",
    above: "THE",
    at: take.at,
    from: _Beats.lettered - 0.1,
    // Who builds on goes right through where it is.
    until: _Beats.charge + (take.chosen == 1 ? 0.35 : 1.2),
  );
}
