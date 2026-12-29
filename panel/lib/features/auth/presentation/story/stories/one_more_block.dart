part of "../story.dart";

/// It is late, something with green eyes is in the air, and the night only ends
/// when everybody sleeps. One of the two has a chest to sort first. It shows a
/// rule that waits for a whole group, and what a group has together.
class OneMoreBlock extends Tale {
  const OneMoreBlock();

  // When everything happens, in seconds.
  static const dives = 2.9;
  static const calls = 4.6;
  static const answers = 6.0;
  static const asks = 7.8;
  static const chosen = 12.8;
  static const throws = 13.3;
  static const lands = 13.95;
  static const slams = 14.45;
  static const inBed = 15.1;
  static const double sleeps = 15.9;
  static const cutscene = 16.8;
  static const rises = 17.4;
  static const shocked = 18.9;
  static const burns = 19.5;
  static const lettered = 20.6;
  static const morning = 22.8;
  static const counts = 23.8;
  static const hops = 26.4;
  static const sorts = 28.0;
  static const digs = 28.5;
  static const sets = 28.4;
  static const night = 30.3;

  @override
  String get name => "One more block";
  @override
  double get ends => 32;
  @override
  double get rests => 21.4;
  @override
  Curtain get curtain =>
      const RisingCurtain("red wool", crest: "white wool", wave: 0.35);
  @override
  Shot get talks => HillScene.wide;

  @override
  Map<String, double> get moments => const {
    "The beginning": 0,
    "The dive": dives,
    "Sorting dirt": answers,
    "The answers": asks + 0.4,
    "Into bed": throws,
    "Everybody sleeps": sleeps - 0.3,
    "The sun": rises,
    "The surprise": shocked,
    "Dawn": lettered + 0.6,
    "The morning": morning,
    "The next block": sorts - 0.4,
  };

  @override
  Question get question => const Question(
    ["Throw a snowball!", "Toss a diamond!"],
    from: asks,
    until: chosen,
  );

  @override
  List<Line> get lines => const [
    Line(
      "Get in bed!",
      from: calls,
      until: answers - 0.05,
      above: Spot(x: -3.15, y: 1.8, z: 1.2),
      tail: 0.35,
    ),
    Line(
      "One sec. Sorting dirt.",
      from: answers,
      until: chosen,
      above: Spot(x: 2.85, y: 2.2, z: 0.65),
      tail: 0.7,
    ),
    Line(
      "Rude.",
      other: "Mine!",
      from: inBed + 0.4,
      until: cutscene - 0.05,
      above: Spot(x: 0.1, y: 1.35, z: 0.5),
    ),
  ];

  @override
  Task get task => const Task(
    "Nights survived",
    icon: "bed icon",
    from: counts - 0.6,
    done: counts,
    until: hops + 0.4,
  );

  @override
  List<From<TypewriterAct>> get acts => const [
    From(0, TypewriterAct.idle),
    From(dives, TypewriterAct.surprised),
    From(calls, TypewriterAct.writing),
    From(answers + 1.2, TypewriterAct.thinking),
    From(asks, TypewriterAct.pointingRight),
    From(chosen, TypewriterAct.idle),
    From(sleeps, TypewriterAct.succeeded),
    From(cutscene, TypewriterAct.writing),
    From(shocked, TypewriterAct.surprised),
    From(lettered, TypewriterAct.proud),
    From(counts, TypewriterAct.succeeded),
    From(sorts, TypewriterAct.thinking),
    From(night, TypewriterAct.hiding),
  ];

  @override
  List<From<CardBuilder>> get cards => [
    From(0, _dawn),
    From(
      calls - 0.2,
      (clock) => _DialogueCard(
        clock,
        speaker: "Toby",
        portrait: "toby front",
        text: "Get in bed!",
        said: calls + 0.8,
      ),
    ),
    From(
      asks - 1,
      (clock) => _OptionsCard(clock, title: "Wake up call", question: question),
    ),
    From(
      chosen + 0.1,
      (clock) => _ActionCard(
        clock,
        icon: clock.chosen == 0
            ? Icons.ac_unit_rounded
            : Icons.diamond_outlined,
        title: clock.chosen == 0 ? "Throw" : "Toss",
        name: "Item",
        value: (at) => clock.chosen == 0 ? "Snowball" : "Diamond",
        runs: throws,
        done: lands,
      ),
    ),
    From(inBed - 0.3, _dawn),
    From(
      cutscene,
      (clock) => _SceneCard(
        clock,
        from: cutscene,
        until: morning + 0.2,
        keys: const [cutscene + 0.4, rises + 1.1, burns + 0.7],
        second: const _Track(
          "Sun",
          label: "Sunrise",
          brings: cutscene + 0.05,
          lands: rises,
        ),
      ),
    ),
    From(
      counts - 0.7,
      (clock) => _FieldsCard(
        clock,
        kind: _Kind.stored,
        icon: Icons.groups_outlined,
        title: "nights(party)",
        fields: [
          _Value(
            "Survived",
            (at) => at >= counts ? "1" : "0",
            on: (at) => at >= counts,
          ),
          _Value("Kept for", (at) => "Toby, Nora"),
        ],
      ),
    ),
    From(
      hops + 0.6,
      (clock) => _dawn(
        clock,
        holds: ends + 1,
        waits: (at) => at < night ? "0 of 2 in bed" : "1 of 2 in bed",
      ),
    ),
  ];

  /// The rule that waits for the whole group. At the end of a night it holds.
  static _FormulaCard _dawn(
    StoryClock clock, {
    double holds = sleeps,
    String Function(double at) waits = _oneWaits,
  }) => _FormulaCard(
    clock,
    icon: Icons.bedtime_outlined,
    title: "Dawn",
    fact: "party",
    rest: ".all",
    number: "(sleeping)",
    holds: holds,
    then: "2 of 2, so dawn breaks",
    waits: waits,
  );

  static String _oneWaits(double at) => "1 of 2 in bed";

  @override
  Scene scene(Pixels pixels) => HillScene(pixels);
}

typedef _Hill = OneMoreBlock;

class HillScene extends Scene {
  HillScene(super.pixels) {
    _build();
  }

  @override
  Tale get tale => const OneMoreBlock();

  // The set.

  static const _lanternLamp = Lamp(
    at: Spot(x: -1.15, y: 1.3, z: 1.1),
    color: StoryColors.campLantern,
    reach: 7.6,
  );
  static final _moon = Lamp.sun(
    const Spot(x: 0.5, y: 0.8, z: 0.5),
    StoryColors.moon,
  );
  static final _sun = Lamp.sun(
    const Spot(x: -0.7, y: 0.42, z: 0.62),
    StoryColors.morningLight,
  );
  static const _nightSky = Sky(
    top: StoryColors.nightTop,
    low: StoryColors.nightLow,
    stars: 1,
    sunColor: StoryColors.eveningSun,
    cloudColor: StoryColors.nightLow,
  );
  static const _dawnSky = Sky(
    top: StoryColors.eveningTop,
    low: StoryColors.eveningLow,
    sunColor: StoryColors.eveningSun,
    clouds: 0.8,
    cloudColor: StoryColors.eveningCloud,
  );
  static const _daySky = Sky(
    top: StoryColors.dayTop,
    low: StoryColors.dayLow,
    clouds: 1,
  );

  static const _far = 0;
  static const _near = 1;

  @override
  late final Blocks blocks = Blocks(pixels, [_lanternLamp, _moon, _sun]);

  void _build() {
    for (var x = -22; x < 23; x++) {
      for (var z = -24; z < 9; z++) {
        // The top of a hill. Around it the land goes down, and further away
        // there are other hills.
        final off = max(0.0, sqrt(x * x * 0.62 + (z - 1) * (z - 1)) - 5.4);
        final rough = _spots((x + 32) & 15, (z + 32) & 15, 4, 4, 601);
        var high = -(off * 0.75 + rough * min(off, 1.6)).floor();
        if (z < -9) {
          high = max(high, (-7 + rough * 5 + (-9 - z) * 0.18).floor());
        }
        high = max(high, -8);
        for (var y = high - 3; y < high; y++) {
          blocks.set(x, y, z, y == high - 1 ? "grass" : "dirt");
        }
        final camp = x > -6 && x < 6 && z > -1 && z < 4;
        final grows = _dice(x, z, 602);
        if (!camp && grows > 0.84) {
          blocks.grow(x, high, z, grows > 0.97 ? "poppy" : "tuft of grass");
        }
      }
    }
    blocks.spruce(4, _top(4, -4), -4, high: 8);
    for (final (x, z, high) in const [
      (-9, -4, 7),
      (-13, -13, 9),
      (-5, -16, 8),
      (9, -12, 8),
      (15, -15, 9),
      (12, -5, 7),
    ]) {
      blocks.spruce(x, _top(x, z), z, high: high);
    }
    for (final (x, z, wide) in const [(-3.4, 5.2, 2.2), (3.8, 4.6, 2.4)]) {
      blocks.shadeOver(x, z, wide, from: _sun, high: 5);
    }
    blocks.build(
      inside: (0, 4, 3),
      outside: true,
      layer: (x, y, z) => z < -8 ? _far : _near,
    );
  }

  int _top(int x, int z) {
    var y = 4;
    while (y > -12 && !blocks._has(x, y - 1, z)) {
      y--;
    }
    return y;
  }

  // The cast.

  late final toby = sleeper(pixels);
  late final _sorter = Sorter(pixels);
  late final nora = _sorter.actor;
  late final hisBed = Bed(pixels);
  late final herBed = Bed(pixels);
  late final _chest = Chest(pixels);
  late final _lantern = Lantern(pixels);
  late final _post = Thing(
    Joint(boxes: [Box(0, 0, 0, 4, 16, 4, pixels.all("spruce planks"))]),
    round: 0.2,
  );
  late final _swooper = Swooper(pixels);
  late final _snowball = _item("snowball", 8, 8);
  late final _diamond = _item("diamond", 12, 10, shines: 0.4);
  late final _block = Thing(
    Joint(boxes: [Box(0, -4, 0, 8, 8, 8, pixels.small("dirt"))]),
    round: 0.2,
  );
  late final _snow = Burst(pixels, "snow", count: 16, shines: 0.3);
  late final _crumbs = Burst(pixels, "snow", count: 7, shines: 0.3);
  late final _dust = Burst(pixels, "dirt", count: 8);
  late final _flames = [
    for (var i = 0; i < 4; i++) Burst(pixels, "flame", count: 14, shines: 1),
  ];
  late final _smoke = [
    for (var i = 0; i < 5; i++) Burst(pixels, "smoke", count: 12),
  ];

  /// Something to throw, as small as it is in a hand.
  Thing _item(String name, double wide, double high, {double shines = 0}) =>
      Thing(
        Joint(
          boxes: [
            Box(
              0,
              -high / 2,
              0,
              wide,
              high,
              1,
              pixels.all(name),
              item: true,
              shines: shines,
            ),
          ],
        ),
        round: 0.12,
      );

  /// How small the drawing of what goes with an answer is in his hand.
  static double _small(int answer) => answer == 0 ? 0.62 : 0.52;

  List<Burst> get _bursts => [_snow, _crumbs, _dust, ..._flames, ..._smoke];

  @override
  List<Thing> get things => [
    hisBed,
    herBed,
    _chest,
    _post,
    _lantern,
    toby,
    nora,
    _swooper,
    _snowball,
    _diamond,
    _block,
    ..._bursts,
  ];

  // Where everybody is.

  static const _bed = Spot(x: -2.7, y: 0, z: 1.2);
  static const _otherBed = Spot(x: 0.7, y: 0, z: 0.5);
  static const _chestAt = Spot(x: 3.9, y: 0, z: 0.45);
  static const _sorting = Spot(x: 2.85, y: 0, z: 0.65);

  /// Right behind the feet of her bed, where she falls and gets up.
  static const _behindBed = Spot(x: 2.2, y: 0, z: 0.55);

  /// Along which she looks into the chest.
  static const _toChest = 1.6;

  /// How far it is day, from the night to noon.
  static double _day(double t) =>
      during(t, _Hill.rises, _Hill.rises + 1.5, Curves.easeOutSine) *
      (1 - during(t, _Hill.sets, _Hill.night, Curves.easeInSine));

  @override
  void play(Take take) {
    final t = take.at;
    for (final burst in _bursts) {
      burst.rest();
    }
    final day = _day(t);
    final flicker =
        0.97 + 0.02 * sin(take.life * 9.1) + 0.015 * sin(take.life * 23.7);
    light = Light(
      lamps: [_lanternLamp, _moon, _sun],
      strengths: [
        1.75 * flicker * (1 - day * 0.8),
        0.4 * (1 - day),
        1.35 * day,
      ],
      air: _mix(0.62, 0.78, day),
      tint: Color.lerp(StoryColors.nightAir, StoryColors.dayAir, day)!,
      fill: 1.1 + 0.3 * (1 - day),
    );
    hisBed
      ..stand(_bed)
      ..give(
        bump(t, _Hill.morning + 0.1, _Hill.morning + 0.35) * 0.5 +
            _bounces(t, _Hill.night + 0.1),
      );
    herBed
      ..stand(_otherBed)
      ..give(_bounces(t, _Hill.inBed));
    // Its lid falls when the block does, and goes up with her hand.
    _chest
      ..stand(_chestAt, turn: -1.35)
      ..open(
        1 -
            (during(t, _Hill.slams, _Hill.slams + 0.12, _in) -
                    0.12 * bump(t, _Hill.slams + 0.12, _Hill.slams + 0.3)) *
                (1 - during(t, _Hill.sorts, _Hill.sorts + 0.35, _over)),
      );
    const post = Spot(x: -1.15, y: 0, z: 0.9);
    _post.stand(post);
    _lantern
      ..burn(take.life)
      ..stand(Spot(x: post.x, y: 1, z: post.z))
      ..floor = -9;
    if (t > _Hill.throws) _aim(take);
    _swoop(take);
    _sleep(take);
    _sort(take);
    _throw(take);
    _camera(take);
  }

  /// A bed that goes down once and comes a little over where it was.
  static double _bounces(double t, double lands) =>
      bump(t, lands - 0.02, lands + 0.2) -
      0.35 * bump(t, lands + 0.2, lands + 0.38);

  /// Where what is thrown leaves the hand, where it hits, and where she lets go
  /// of the block. They follow from how both of them stand at those moments.
  late Spot _leaves;
  late Spot _hits;
  late Spot _drops;

  void _aim(Take take) {
    _sleep(Take(at: _Hill.throws, life: take.life, chosen: take.chosen));
    _leaves = _handWith(take.chosen);
    _sort(Take(at: _Hill.lands, life: take.life, chosen: take.chosen));
    _hits = nora.on(nora.head, 0, 4, 4.5);
    _drops = nora.on(_sorter.dirt);
  }

  // Toby.

  /// Where he holds what goes with an answer: the snowball in the hand on our
  /// side, and the diamond in the other one.
  Spot _handWith(int answer) {
    final arm = answer == 0 ? toby.leftArm : toby.rightArm;
    return toby.on(arm, arm.boxes.first.x, -12);
  }

  void _sleep(Take take) {
    final t = take.at;
    const calls = _Hill.calls;
    const asks = _Hill.asks;
    const throws = _Hill.throws;
    const night = _Hill.night;
    const morning = _Hill.morning;
    // How far he sits up.
    final up = along(t, const [
      (calls - 0.1, 0, _even),
      (calls + 0.25, 0.66, _over),
      (_Hill.answers + 0.3, 0.66, _even),
      (_Hill.answers + 0.8, 0, _in),
      (asks - 0.25, 0, _even),
      (asks + 0.25, 1, _over),
      (_Hill.chosen + 0.1, 1, _even),
      (_Hill.chosen + 0.35, 0.86, _out),
      (throws - 0.12, 0.86, _even),
      (throws + 0.04, 1.14, _in),
      (throws + 0.4, 1, _soft),
      (_Hill.inBed + 0.25, 1, _even),
      (_Hill.inBed + 0.7, 0, _in),
      (morning, 0, _even),
      (morning + 0.45, 1, _over),
      (night - 0.12, 1.06, _even),
      (night + 0.12, 0, _in),
    ]);
    // The blanket over his nose, or over all of him.
    final over = along(t, const [
      (1.7, 0, _even),
      (2.1, 2.7, _out),
      (_Hill.dives + 0.42, 2.7, _even),
      (_Hill.dives + 0.55, 9, _out),
      (_Hill.dives + 1.2, 9, _even),
      (_Hill.dives + 1.4, 2.7, _out),
      (calls - 0.2, 2.7, _even),
      (calls - 0.1, 0, _out),
      (_Hill.shocked - 0.45, 0, _even),
      (_Hill.shocked - 0.2, 2.7, _out),
      (_Hill.burns + 0.6, 2.7, _even),
      (_Hill.burns + 0.9, 0, _out),
      (night + 0.12, 0, _even),
      (night + 0.3, 2.7, _out),
    ]);
    final sits = min(1.0, up);
    // On what goes around up there.
    final flyer = _swooper.spot;
    final sees = _swooper.shown && t < _Hill.dives + 2 || t > night;
    final jabs = max(0.0, sin((t - calls) * 11)) * (t < calls + 1 ? 1 : 0);
    toby.enter(take, _bed, mood: Mood.scared);
    toby
      ..feel(_Hill.calls - 0.1, Mood.fierce)
      ..feel(_Hill.answers + 0.4, Mood.doubting)
      ..feel(asks, Mood.calm)
      ..feel(_Hill.chosen, Mood.fierce)
      ..feel(_Hill.lands + 0.1, Mood.laughing)
      ..feel(_Hill.inBed + 0.5, Mood.glad)
      ..feel(_Hill.sleeps - 0.05, const Mood(open: 0))
      ..feel(_Hill.shocked - 0.45, Mood.scared)
      ..feel(_Hill.burns + 0.5, Mood.amazed)
      ..feel(_Hill.burns + 1, Mood.glad)
      ..feel(morning + 0.5, const Mood(open: 0, wide: 2, high: 3))
      ..feel(morning + 1.3, Mood.glad)
      ..feel(_Hill.digs + 0.5, Mood.doubting)
      ..feel(_Hill.sets + 1.2, Mood.scared)
      ..talk(calls, calls + 0.9)
      // In bed the face to us, and to her when it is about her.
      ..pose(-1, 0, Pose.head(side: -1.05))
      ..pose(calls - 0.1, calls + 0.15, Pose.head(side: -0.35, down: -0.1))
      ..pose(_Hill.answers + 0.4, _Hill.answers + 0.8, Pose.head(side: -1.05))
      // With some force at the bed that nobody is in.
      ..pose(
        calls - 0.05,
        calls + 0.2,
        Pose(leftArm: Bend(-sits * pi / 2 - 0.3 - 0.35 * jabs, 0.04)),
        _out,
      )
      ..pose(
        _Hill.answers + 0.1,
        _Hill.answers + 0.4,
        const Pose(leftArm: Bend(0, -0.05)),
      );
    // One in each hand, and which one will it be.
    final weighs = sin((t - asks) * 2.6);
    toby
      ..pose(
        asks - 0.1,
        asks + 0.35,
        Pose(
          leftArm: Bend(-1.2 - 0.45 * max(0, weighs), -0.2),
          rightArm: Bend(-1.2 - 0.45 * max(0, -weighs), 0.35),
          head: Bend(0.12, 0, -0.4 - 0.55 * weighs),
        ),
      )
      ..glance(asks + 0.4, side: -weighs.sign);
    _winds(t, take.chosen);
    toby
      ..pose(
        throws + 0.4,
        throws + 0.6,
        Pose(
          leftArm: const Bend(-0.4, -0.05),
          rightArm: const Bend(-0.4, 0.05),
          head: Pose.head(side: -0.1).head,
        ),
      )
      ..gesture(
        _Hill.lands + 0.1,
        _Hill.inBed + 0.15,
        Pose.arms(-2.8 + 0.2 * sin(t * 16), 0.3),
        ease: 0.2,
      )
      ..pose(
        _Hill.inBed + 0.2,
        _Hill.inBed + 0.6,
        Pose(
          leftArm: const Bend(0),
          rightArm: const Bend(0),
          head: Pose.head(side: -1.05).head,
        ),
      )
      // Both arms up, and a yawn as long as the night.
      ..pose(
        morning + 0.1,
        morning + 0.6,
        Pose(
          leftArm: const Bend(-3.65, -0.2),
          rightArm: const Bend(-2.75, 0.2),
          head: Pose.head(side: -0.9, down: -0.3).head,
        ),
      )
      ..pose(
        morning + 1.3,
        morning + 1.7,
        Pose(
          leftArm: const Bend(-0.5, -0.05),
          rightArm: const Bend(-0.5, 0.05),
          head: Pose.head(side: -0.9).head,
        ),
        _in,
      )
      ..pose(morning + 2.1, morning + 2.4, Pose.head(side: -0.15))
      ..pose(morning + 3.2, morning + 3.5, Pose.head(side: -0.8))
      ..pose(_Hill.hops + 0.4, _Hill.hops + 0.7, Pose.head(side: -0.1))
      ..pose(_Hill.sets + 1, _Hill.sets + 1.3, Pose.head(side: -1, down: -0.3))
      ..pose(
        night - 0.25,
        night + 0.1,
        Pose(
          leftArm: const Bend(0),
          rightArm: const Bend(0),
          head: Pose.head(side: -1.05).head,
        ),
      );
    if (t > _Hill.shocked - 0.2 && t < _Hill.burns + 0.4) {
      toby.head.turn += sin(take.life * 40) * 0.025;
    }
    if (sees) {
      toby.glance(
        -1,
        side: ((flyer.x - _bed.x) / 2).clamp(-1, 1).toDouble(),
        up: 1,
      );
    }
    // The arms go up together with the blanket that is on them.
    hisBed
      ..cover(_mix(Bed.chin, Bed.hips, during(sits, 0, 0.6, _even)), over: over)
      ..lay(toby, up: up)
      ..tuck(toby);
    toby.head.shown = over < 8.5;
    toby.show();
  }

  /// The arm with what was chosen goes far back, waits there, and throws. The
  /// other one puts away what was not.
  void _winds(double t, int chosen) {
    const throws = _Hill.throws;
    final side = chosen == 0 ? -1.0 : 1.0;
    final arm = chosen == 0 ? toby.leftArm : toby.rightArm;
    final other = chosen == 0 ? toby.rightArm : toby.leftArm;
    void bends(Joint joint, double from, double to, double nod, Curve curve) {
      final k = during(t, from, to, curve);
      joint
        ..nod = _mix(joint.nod, nod, k)
        ..roll = _mix(joint.roll, side * 0.08, k);
    }

    bends(other, _Hill.chosen, _Hill.chosen + 0.25, -0.15, _soft);
    bends(arm, _Hill.chosen + 0.08, _Hill.chosen + 0.34, -3.75, _out);
    bends(arm, throws - 0.12, throws, -2.35, _in);
    bends(arm, throws, throws + 0.22, -0.8, _out);
    toby
      ..pose(_Hill.chosen, _Hill.chosen + 0.2, Pose.head(side: -0.12))
      ..glance(_Hill.chosen);
  }

  // Nora.

  /// How far she is with both hands in the chest, for a look that begins then.
  static double _looks(double t, double from) =>
      during(t, from, from + 0.4) * (1 - during(t, from + 0.85, from + 1.3));

  void _sort(Take take) {
    final t = take.at;
    final hit = take.chosen == 0;
    const answers = _Hill.answers;
    const lands = _Hill.lands;
    const hops = _Hill.hops;
    const digs = _Hill.digs;
    Bed.free(nora);
    herBed.cover(_blanketOfHers(t));
    nora
      ..enter(
        take,
        _sorting,
        turn: _toChest,
        pose: const Pose(
          rightArm: Bend(-0.95, -0.28),
          leftArm: Bend(-0.85, 0.4),
          head: Bend(0.3, 0, -0.25),
        ),
      )
      // It is a good one, from this side too.
      ..gesture(2.8, 4.1, _holdsUp(t), ease: 0.35)
      ..turnTo(_Hill.calls + 0.35, _Hill.calls + 0.85, -0.95)
      ..pose(_Hill.calls + 0.35, _Hill.calls + 0.8, Pose.head())
      ..feel(_Hill.calls + 0.35, Mood.doubting)
      ..talk(answers, answers + 1.2)
      ..gesture(answers + 0.1, answers + 1.2, _shows)
      ..turnTo(answers + 1.2, answers + 1.7, _toChest)
      ..pose(answers + 1.2, answers + 1.6, Pose.head(side: -0.25, down: 0.3))
      ..feel(answers + 1.4, Mood.calm)
      ..gesture(_Hill.asks + 2.6, _Hill.asks + 4.2, _holdsUp(t), ease: 0.35)
      // Something comes.
      ..turnTo(_Hill.throws + 0.2, _Hill.throws + 0.5, -1.25)
      ..pose(_Hill.throws + 0.2, _Hill.throws + 0.45, Pose.head())
      ..feel(_Hill.throws + 0.3, Mood.amazed);
    // Puts it in, and takes the very same one out again.
    var dips = 0.0;
    var inside = 0.0;
    for (final from in const [1.1, _Hill.asks + 0.7, digs]) {
      dips += _looks(t, from);
      inside +=
          during(t, from + 0.3, from + 0.42, _in) *
          (1 - during(t, from + 0.75, from + 0.9, _out));
    }
    if (t > _Hill.throws && t < hops) dips = inside = 0;
    if (t > lands) _goesDown(t, hit);
    if (t > hops - 0.2) _getsUp(t, hit);
    nora
      ..body.nod += 0.42 * dips
      ..head.nod += 0.1 * dips
      ..leftArm.nod -= 0.1 * dips
      ..rightArm.nod -= 0.1 * dips
      ..dip(0.1 * dips);
    final holds = t <= lands || t > digs + 0.6;
    _sorter.dirt
      ..shown = holds
      ..resize(1 - inside)
      ..turn = sin(t * 1.3) * 0.25;
    for (final patch in _sorter.snow) {
      patch.shown = hit && t > lands && t < hops + 0.75;
    }
    nora.show();
  }

  static Pose _holdsUp(double t) => Pose(
    rightArm: const Bend(-1.45, -0.28),
    leftArm: const Bend(-1.35, 0.4),
    head: Bend(-0.05, 0.28 * sin(t * 2.4), -0.3),
  );
  static const _shows = Pose(
    rightArm: Bend(-1.25, -0.2),
    leftArm: Bend(-0.9, 0.4),
  );

  /// From the chest to her bed: hit and flat on her face, or with a leap after
  /// what shines.
  void _goesDown(double t, bool hit) {
    const lands = _Hill.lands;
    const inBed = _Hill.inBed;
    const morning = _Hill.morning;
    const west = -pi / 2;
    if (hit) {
      final back = during(t, lands + 0.05, lands + 0.28, _out);
      final comes = during(t, _Hill.slams + 0.05, inBed - 0.3, _even);
      final steps = sin(comes * 3 * pi);
      nora
        ..feel(lands, const Mood(open: 0, high: 2))
        ..feel(lands + 0.45, Mood.amazed)
        ..x = _mix(_mix(_sorting.x, 3.2, back), _behindBed.x, comes)
        ..head.nod -= 0.75 * bump(t, lands, lands + 0.4)
        ..body.nod -=
            0.28 * back * (1 - during(t, _Hill.slams, _Hill.slams + 0.2))
        ..leftLeg.nod -= 0.5 * bump(t, lands + 0.05, lands + 0.3)
        ..pose(
          lands,
          lands + 0.2,
          Pose.arms(-1.7 + 0.5 * sin(t * 17), 0.7),
          _out,
        )
        ..turnTo(_Hill.slams, _Hill.slams + 0.2, west)
        ..leftLeg.nod += 0.45 * steps
        ..rightLeg.nod -= 0.45 * steps
        ..pose(inBed - 0.6, inBed - 0.37, Pose.arms(0));
    } else {
      nora
        ..turnTo(lands, lands + 0.3, west)
        // It is really what it looks like.
        ..pose(lands + 0.05, lands + 0.25, Pose.head(down: 0.45))
        ..pose(lands, lands + 0.25, Pose.arms(-0.7, 0.5), _out)
        ..x -= 0.45 * during(t, lands + 0.3, lands + 0.6)
        ..dip(0.3 * bump(t, lands + 0.38, lands + 0.65))
        ..body.nod += 0.45 * bump(t, lands + 0.38, lands + 0.65)
        ..pose(lands + 0.55, lands + 0.75, _leaps, _out);
    }
    if (hit && t > inBed - 0.36) {
      nora.pose(0, 0.1, Pose.arms(0));
      _tips(during(t, inBed - 0.36, inBed, Curves.easeInQuad));
    } else if (!hit && t > lands + 0.65) {
      final flies = during(t, lands + 0.65, inBed, _even);
      final at = mixed(
        Spot(x: _sorting.x - 0.45, y: 0.95, z: _sorting.z),
        _inHerBed,
        flies,
      );
      nora
        ..turn = west
        ..tumble(
          Spot(x: at.x, y: at.y + 4 * 0.4 * flies * (1 - flies), z: at.z),
          pi / 2 * _out.transform(min(1, flies * 1.5)),
        );
    }
    nora
      ..feel(inBed, hit ? const Mood(open: 0) : Mood.laughing)
      ..feel(inBed + 0.35, hit ? _cross : Mood.laughing)
      ..feel(_Hill.sleeps, const Mood(open: 0))
      ..feel(_Hill.shocked - 0.1, Mood.amazed)
      ..feel(_Hill.burns + 1.2, hit ? _cross : Mood.glad)
      ..feel(morning + 1, hit ? _cross : Mood.laughing);
    if (t < inBed) return;
    nora
      ..head.nod = 0
      ..head.turn =
          1.45 *
          during(t, inBed + 0.2, inBed + 0.42) *
          (1 - (hit ? 2 * during(t, morning + 2.5, morning + 2.9) : 0))
      ..head.roll = 0
      ..body.nod = 0;
    if (!hit) {
      _bringsIn(nora.rightArm, during(t, inBed + 0.05, inBed + 0.35));
      _bringsIn(nora.leftArm, during(t, _Hill.hops - 0.35, _Hill.hops));
    }
    herBed.lay(nora, prone: true);
    nora.y += 0.12 * bump(t, inBed + 0.03, inBed + 0.24);
    herBed.tuck(nora);
  }

  static const _cross = Mood(brows: Brows.angry);

  /// Her middle when she lies.
  Spot get _inHerBed =>
      Spot(x: _otherBed.x + 0.05, y: (herBed.top + 2) / 16, z: _otherBed.z);

  /// Tips over the end of her bed, as stiff as a plank, from her feet behind it
  /// at zero to flat in it at one. The middle lags behind, or her shins would go
  /// through the end of it.
  void _tips(double k) {
    const from = _behindBed;
    final to = _inHerBed;
    nora
      ..turn = -pi / 2
      ..tumble(
        Spot(
          x: _mix(from.x, to.x, pow(k, 1.3).toDouble()),
          y: _mix(0.95, to.y, k) + 0.4 * k * (1 - k),
          z: _mix(from.z, to.z, k),
        ),
        pi / 2 * k,
      );
  }

  /// Flat through the air, with the far arm on around the pillow.
  static const _leaps = Pose(
    leftArm: Bend(-3.2, -0.05),
    rightArm: Bend(-3.2, 0.05),
    head: Bend(-0.4),
  );

  /// Brings an arm that is on the pillow back to her side, over her back since
  /// there is a bed below.
  static void _bringsIn(Joint arm, double k) =>
      arm.nod = k == 1 ? 0 : _mix(arm.nod, -2 * pi, k);

  /// Where the hem of her blanket is. It lies at her feet until she is under
  /// it.
  static double _blanketOfHers(double t) => along(t, const [
    (_Hill.inBed + 0.35, Bed.feet, _even),
    (_Hill.inBed + 0.75, -6.5, _soft),
    (_Hill.hops - 0.3, -6.5, _even),
    (_Hill.hops - 0.02, Bed.feet, _soft),
  ]);

  void _getsUp(double t, bool hit) {
    const hops = _Hill.hops;
    const sorts = _Hill.sorts;
    nora.feel(hops, hit ? _cross : Mood.glad);
    if (t > hops) {
      // Off her hands and back over her feet, behind the bed.
      Bed.free(nora);
      nora
        ..pose(0, 0.1, Pose.rests)
        ..gesture(hops + 0.12, hops + 0.55, Pose.arms(-0.9, 0.1), ease: 0.2);
      _tips(1 - during(t, hops, hops + 0.5, Curves.easeInOutSine));
      nora.dip(0.2 * bump(t, hops + 0.42, hops + 0.75));
      if (hit) {
        // Off with it.
        final shakes = bump(t, hops + 0.55, hops + 0.95);
        nora.head.turn += 0.6 * shakes * sin((t - hops) * 28);
      }
      nora
        ..walk(hops + 0.95, sorts - 0.15, _sorting)
        ..turnTo(sorts - 0.15, sorts, _toChest)
        ..feel(sorts, Mood.glad)
        ..reach(sorts - 0.2, sorts, nora.leftArm, _chest.latch)
        ..pose(
          sorts + 0.35,
          _Hill.digs + 0.3,
          const Pose(
            rightArm: Bend(-0.95, -0.28),
            leftArm: Bend(-0.85, 0.4),
            head: Bend(0.3, 0, -0.25),
          ),
        )
        ..feel(_Hill.digs + 1, Mood.calm);
    }
  }

  // What Toby throws.

  void _throw(Take take) {
    final t = take.at;
    final hit = take.chosen == 0;
    const throws = _Hill.throws;
    const lands = _Hill.lands;
    _snowball.shown = _diamond.shown = _block.shown = false;
    // In his hands, until one of them is gone.
    final has = during(t, _Hill.asks + 0.1, _Hill.asks + 0.35, _over);
    for (final (answer, thing) in [_snowball, _diamond].indexed) {
      final mine = answer == take.chosen;
      final left = mine
          ? 1.0
          : 1 - during(t, _Hill.chosen + 0.1, _Hill.chosen + 0.25);
      if (has == 0 || left == 0 || t > throws) continue;
      thing
        ..stand(_handWith(answer))
        ..floor = -9
        ..whole.resize(_small(answer) * has * left)
        ..shown = true;
    }
    if (t <= throws) return;
    final flies = during(t, throws, lands, _even);
    if (hit) {
      final at = mixed(_leaves, t < lands ? _hits : _leaves, flies);
      _snowball
        ..stand(
          Spot(x: at.x, y: at.y + 4 * 0.45 * flies * (1 - flies), z: at.z),
        )
        ..roll = -t * 9
        ..whole.resize(_small(0))
        ..shown = t < lands;
      if (t < lands + 1.5) _snow.fly(t, lands, _hits, up: 1.6);
      _crumbs.fly(
        t,
        _Hill.hops + 0.75,
        const Spot(x: 1.9, y: 1.75, z: 0.65),
        up: 0.8,
      );
    } else {
      _diamondGoes(take, flies);
    }
    // Up out of her hands and back where it came from.
    final drops = during(t, lands, _Hill.slams, _even);
    if (t > lands && drops < 1) {
      final at = mixed(
        _drops,
        const Spot(x: 4.05, y: 0.75, z: 0.45),
        // Up first, and then over her.
        during(drops, 0.05, 0.75, Curves.easeInOutSine),
      );
      _block
        ..stand(
          Spot(x: at.x, y: at.y + 4 * 1.7 * drops * (1 - drops), z: at.z),
          turn: drops * 4,
        )
        ..whole.nod = drops * 5
        ..whole.resize(1 - 0.5 * during(drops, 0.85, 1))
        ..shown = true;
    }
    _dust.puff(t, _Hill.slams + 0.1, const Spot(x: 3.6, y: 0.6, z: 0.6));
  }

  /// Onto the pillow, where it bounces twice, and then it is hers.
  void _diamondGoes(Take take, double flies) {
    final t = take.at;
    const lands = _Hill.lands;
    const hops = _Hill.hops;
    final rest = Spot(
      x: _otherBed.x - 0.5,
      y: herBed.top / 16 + 0.16,
      z: _otherBed.z + 0.39,
    );
    final at = mixed(_leaves, rest, flies);
    final bounces =
        0.25 * bump(t, lands, lands + 0.24) +
        0.1 * bump(t, lands + 0.24, lands + 0.38);
    _diamond
      ..stand(
        Spot(
          x: at.x,
          y: at.y + 4 * 0.75 * flies * (1 - flies) + bounces,
          z: at.z,
        ),
        turn: (1 - during(t, lands, lands + 0.4)) * (t - lands) * 8,
      )
      ..floor = 9 / 16
      ..whole.resize(_small(1))
      ..shown = true;
    if (t < hops) return;
    // She takes it along, and it goes with the rest.
    final hand = nora.on(nora.leftArm, -1, -12);
    final at2 = mixed(rest, hand, during(t, hops + 0.1, hops + 0.35));
    final kept = during(t, _Hill.digs + 0.3, _Hill.digs + 0.42);
    _diamond
      ..stand(at2)
      ..floor = 0
      ..whole.resize(_small(1) * (1 - kept))
      ..shown = kept < 1;
  }

  // What comes for them.

  /// Before the face of who is in bed.
  static const _nose = Spot(x: -2.05, y: 1.7, z: 1.15);

  /// Around and around over the camp, by the time that never stops.
  static Spot _circles(double life) => Spot(
    x: -1.7 + cos(life * 0.95 - 0.4) * 2.9,
    y: 3.75 + sin(life * 1.9) * 0.25,
    z: 0.2 + sin(life * 0.95 - 0.4) * 1.3,
  );

  /// Where it is. It dives over a bed, comes back for who is in it, and flees
  /// from the light until the next night.
  static Spot _flies(double t, double life) {
    const dives = _Hill.dives;
    const burns = _Hill.burns;
    final circle = _circles(life);
    if (t > _Hill.night - 0.1) {
      return mixed(
        const Spot(x: -7.5, y: 5.6, z: -1.5),
        circle,
        during(t, _Hill.night - 0.1, _Hill.night + 1.3, _out),
      );
    }
    final goes = 2 * during(t, dives, dives + 1.5, Curves.easeInOutSine) - 1;
    final low = Spot(
      x: -3.45 + 4.2 * goes,
      y: 1.62 + 2.6 * goes * goes,
      z: 1.2,
    );
    final diving =
        during(t, dives - 0.7, dives + 0.25, Curves.easeInOutSine) *
        (1 - during(t, dives + 1.2, dives + 2.3, Curves.easeInOutSine));
    final comes = during(
      t,
      _Hill.cutscene - 0.1,
      _Hill.shocked - 0.2,
      Curves.easeInOutSine,
    );
    final at = mixed(mixed(circle, low, diving), _nose, comes);
    return mixed(
      at,
      const Spot(x: -8, y: 6, z: -0.5),
      during(t, burns + 0.12, burns + 1.15, Curves.easeInOutSine),
    );
  }

  void _swoop(Take take) {
    final t = take.at;
    const burns = _Hill.burns;
    const step = 0.04;
    final at = _flies(t, take.life);
    final before = _flies(t - step, take.life - step);
    final after = _flies(t + step, take.life + step);
    final later = _flies(t + 3 * step, take.life + 3 * step);
    final way = atan2(after.x - before.x, after.z - before.z);
    final next = atan2(later.x - after.x, later.z - after.z);
    final far = sqrt(pow(after.x - before.x, 2) + pow(after.z - before.z, 2));
    // Over the bed it hangs still and stares.
    final hangs =
        during(t, _Hill.shocked - 0.7, _Hill.shocked - 0.1) *
        (1 - during(t, burns + 0.12, burns + 0.3));
    final frozen =
        during(t, _Hill.shocked - 0.05, _Hill.shocked + 0.05) *
        (1 - during(t, burns + 0.1, burns + 0.15));
    final falls = atan2(before.y - after.y, max(far, 0.05));
    final banks = ((next - way + pi) % (2 * pi) - pi) * 1.2;
    final flees = during(t, burns + 0.1, burns + 0.25);
    _swooper
      ..stand(at, turn: Actor._toward(way, -pi / 2 + 0.7, hangs))
      ..roll =
          _mix(banks.clamp(-0.5, 0.5), -0.3, hangs) +
          shake(t, burns, speed: 12, lasts: 0.6) * 0.4
      ..beat(
        t > burns ? t * 17 : take.life * 5,
        much: (1 - frozen) * (1 + flees * 0.6),
        swept: (falls * 1.2).clamp(0, 1) * (1 - hangs),
      )
      ..stare(frozen)
      ..whole.nod = _mix(falls.clamp(-0.6, 0.8), 0.4, hangs)
      ..shown = t < burns + 1.1 || t > _Hill.night - 0.1;
    // What burns stays with it, and what is left of that stays behind.
    for (final (i, flame) in _flames.indexed) {
      final since = burns + 0.02 + i * 0.22;
      flame.rise(t, since, _swooper.spot, wide: 0.45, tall: 0.1);
    }
    for (final (i, puff) in _smoke.indexed) {
      final since = burns + 0.2 + i * 0.14;
      puff.rise(t, since, _flies(since, 0), wide: 0.1, tall: 0.4);
    }
  }

  // The camera.

  @override
  double titled(Take take) =>
      take.at > _Hill.lettered && take.at < _Hill.morning - 0.4 ? 0.3 : 0;

  @override
  List<Thing> whoMatters(Take take) {
    final t = take.at;
    return [
      toby,
      hisBed,
      nora,
      if (t < _Hill.hops) herBed,
      if (t > _Hill.shocked && t < _Hill.burns + 0.4) _swooper,
    ];
  }

  static const wide = Shot(
    eye: Spot(x: 0.15, y: 2.3, z: 10),
    look: Spot(x: 0.15, y: 2.05, z: 0.4),
    wide: 0.49,
    high: 0.3,
  );

  /// Both beds, for nobody sleeps alone.
  static const _low = Shot(
    eye: Spot(x: -1, y: 1.35, z: 8),
    look: Spot(x: -1.05, y: 1.75, z: 0.5),
    wide: 0.46,
    high: 0.29,
  );
  static const _hero = Shot(
    eye: Spot(x: -0.8, y: 1.6, z: 9.2),
    look: Spot(x: -0.8, y: 2.05, z: 0.4),
    wide: 0.42,
    high: 0.3,
  );

  void _camera(Take take) {
    final t = take.at;
    wideness =
        during(t, _Hill.cutscene - 0.1, _Hill.cutscene + 0.5) *
        (1 - during(t, _Hill.morning - 0.3, _Hill.morning + 0.2));
    var at = Shot.between(
      wide,
      _low,
      during(t, _Hill.cutscene, _Hill.shocked - 0.2, Curves.easeInOutSine),
    );
    at = Shot.between(at, _hero, during(t, _Hill.burns + 0.2, _Hill.lettered));
    at = Shot.between(
      at,
      wide,
      during(t, _Hill.morning - 0.4, _Hill.morning + 0.8),
    );
    final knock =
        shake(t, _Hill.dives + 0.75) * 0.03 +
        shake(t, _Hill.lands) * 0.03 +
        shake(t, _Hill.slams + 0.1) * 0.02 +
        shake(t, _Hill.inBed) * 0.05 +
        shake(t, _Hill.lettered) * 0.04;
    final slow = sin(take.life * 0.4) * 0.05;
    shot = Shot(
      eye: Spot(x: at.eye.x + slow, y: at.eye.y + knock, z: at.eye.z),
      look: Spot(x: at.look.x, y: at.look.y + knock * 0.5, z: at.look.z),
      wide: at.wide,
      high: at.high,
    );
  }

  /// The sun comes up between the two beds, stands over them all day, and goes
  /// down behind his.
  static Spot _sunAt(double t) {
    final up =
        0.15 * during(t, _Hill.rises, _Hill.shocked + 1.4, _out) +
        0.12 * during(t, _Hill.morning - 0.5, _Hill.morning + 1.2) -
        0.42 * during(t, _Hill.sets, _Hill.night, Curves.easeInOutSine);
    final over =
        0.1 * during(t, _Hill.morning - 0.5, _Hill.morning + 1.2) +
        0.24 * during(t, _Hill.sets, _Hill.night - 0.9, Curves.easeInOutSine);
    return Spot(x: 0.02 - over, y: up - 0.07, z: -1);
  }

  Sky _skyAt(double t) {
    final sun = _sunAt(t);
    final moon = Spot(x: 0.075, y: 0.135 - 0.4 * _day(t), z: -1);
    if (t < _Hill.sets) {
      final day = during(t, _Hill.lettered + 1.7, _Hill.morning + 1);
      return day > 0
          ? Sky.between(_dawnSky, _daySky, day, sun: sun)
          : Sky.between(
              _nightSky,
              _dawnSky,
              during(t, _Hill.rises - 0.2, _Hill.rises + 1.2),
              sun: t > _Hill.rises - 0.1 ? sun : null,
              moon: moon,
            );
    }
    // The colors follow how high it still is.
    final over = during(t, _Hill.sets, _Hill.night + 0.3, _even);
    return over < 0.6
        ? Sky.between(_daySky, _dawnSky, over / 0.6, sun: sun)
        : Sky.between(
            _dawnSky,
            _nightSky,
            (over - 0.6) / 0.4,
            sun: t < _Hill.night ? sun : null,
            moon: moon,
          );
  }

  @override
  void paint(Easel easel, Take take) {
    final t = take.at;
    final sky = _skyAt(t);
    final dawn =
        during(t, _Hill.rises, _Hill.rises + 1) *
        (1 - during(t, _Hill.morning - 0.5, _Hill.morning + 1));
    easel
      ..sky(sky, take.life)
      ..blocks(blocks, layer: _far)
      ..haze(sky.low, 0.3)
      ..blocks(blocks, layer: _near)
      ..shadows(things)
      ..players(things)
      ..glow(
        const Spot(x: -1.15, y: 1.25, z: 0.9),
        2,
        StoryColors.lanternGlow,
        0.26 * (1 - _day(t)),
      )
      // The first light comes over everything.
      ..glow(
        Spot(x: -3.4, y: 2.4, z: -3),
        9,
        StoryColors.eveningSun,
        0.3 * dawn,
      )
      ..motes(
        take.life,
        const Spot(x: 0.4, y: 0.3, z: 2),
        StoryColors.warmMote,
        0.8 - 0.4 * _day(t),
        wide: 5,
      );
  }

  @override
  void write(Easel easel, Take take) {
    final t = take.at;
    easel.title(
      "BREAKS",
      above: "DAWN",
      at: t,
      from: _Hill.lettered - 0.1,
      until: _Hill.morning - 0.1,
      color: StoryColors.words,
      high: 0.2,
    );
    // What the game itself tells about who sleeps.
    final both = t > _Hill.sleeps;
    easel.notice(
      both ? "2 / 2 SLEEPING" : "1 / 2 IN BED",
      at: t,
      from: both ? _Hill.sleeps : 1,
      until: both ? _Hill.cutscene : _Hill.dives - 0.1,
      color: both ? StoryColors.ready : StoryColors.words,
    );
  }
}
