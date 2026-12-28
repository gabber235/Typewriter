part of "../story.dart";

/// It is late, something with green eyes is in the air, and the night only ends
/// when everybody sleeps. One of the two has a chest to sort first. It shows a
/// rule that waits for a whole group, and what a group has together.
class OneMoreBlock extends Tale {
  const OneMoreBlock();

  // When everything happens, in seconds.
  static const dives = 4.1;
  static const calls = 4.5;
  static const answers = 6.0;
  static const asks = 7.8;
  static const chosen = 12.8;
  static const throws = 13.3;
  static const lands = 13.95;
  static const inBed = 14.6;
  static const double sleeps = 15.4;
  static const cutscene = 16.8;
  static const rises = 17.4;
  static const shocked = 18.9;
  static const burns = 19.5;
  static const lettered = 20.0;
  static const morning = 22.8;
  static const counts = 23.8;
  static const hops = 26.4;
  static const sorts = 27.6;
  static const sets = 28.0;
  static const night = 30.4;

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
      above: Spot(x: -3.7, y: 1.55, z: 1.5),
      tail: 0.35,
    ),
    Line(
      "One sec. Sorting dirt.",
      from: answers,
      until: chosen,
      above: Spot(x: 3.0, y: 2.25, z: 0.9),
      tail: 0.7,
    ),
    Line(
      "Rude.",
      other: "Mine!",
      from: inBed + 0.1,
      until: cutscene - 0.1,
      above: Spot(x: 0.1, y: 1.6, z: 0.4),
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
    From(inBed - 0.1, _dawn),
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
      (clock) => _dawn(clock, holds: ends + 1, waits: "0 of 2 sleeping"),
    ),
  ];

  /// The rule that waits for the whole group. At the end of a night it holds.
  static _FormulaCard _dawn(
    StoryClock clock, {
    double holds = sleeps,
    String waits = "1 of 2 sleeping",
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

  @override
  Scene scene(Pixels pixels) => HillScene(pixels);
}

typedef _Hill = OneMoreBlock;

class HillScene extends Scene {
  HillScene(super.pixels) {
    _build();
  }

  // The set.

  static const _lanternLamp = Lamp(
    at: Spot(x: -1.15, y: 1.3, z: 1.1),
    color: StoryColors.lantern,
    reach: 8.5,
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
    blocks.spruce(4, _top(4, -3), -3, high: 8);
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
  late final _hisBed = Bed(pixels);
  late final _herBed = Bed(pixels);
  late final _chest = Chest(pixels);
  late final _lantern = lantern(pixels);
  late final _post = Thing(
    Joint(boxes: [Box(0, 0, 0, 4, 16, 4, pixels.all("spruce planks"))]),
    round: 0.2,
  );
  late final _swooper = Swooper(pixels);
  late final _snowball = Thing(
    Joint(boxes: [Box(0, -4, 0, 8, 8, 1, pixels.all("snowball"), item: true)]),
    round: 0.15,
  );
  late final _diamond = Thing(
    Joint(
      boxes: [
        Box(
          0,
          -5,
          0,
          12,
          10,
          1,
          pixels.all("diamond"),
          item: true,
          shines: 0.4,
        ),
      ],
    ),
    round: 0.2,
  );
  late final _snow = Burst(pixels, "snow", count: 16, shines: 0.3);
  late final _smoke = [
    for (var i = 0; i < 3; i++) Burst(pixels, "smoke", count: 20),
  ];

  @override
  List<Thing> get things => [
    _hisBed,
    _herBed,
    _chest,
    _post,
    _lantern,
    toby,
    nora,
    _swooper,
    _snowball,
    _diamond,
    _snow,
    ..._smoke,
  ];

  // Where everybody is.

  static const _bed = Spot(x: -3, y: 0, z: 1.5);
  static const _otherBed = Spot(x: 0.7, y: 0, z: 0.5);
  static const _chestAt = Spot(x: 3.9, y: 0, z: 0.4);
  static const _sorting = Spot(x: 2.95, y: 0, z: 0.75);
  static const double _lies = 0.72;

  /// How far it is day, from the night to noon.
  static double _day(double t) =>
      during(t, _Hill.rises, _Hill.rises + 1.5, Curves.easeOutSine) *
      (1 - during(t, _Hill.sets, _Hill.night, Curves.easeInSine));

  @override
  void play(Take take) {
    final t = take.at;
    for (final burst in [_snow, ..._smoke]) {
      burst.rest();
    }
    final day = _day(t);
    final flicker =
        0.97 + 0.02 * sin(take.life * 9.1) + 0.015 * sin(take.life * 23.7);
    light = Light(
      lamps: [_lanternLamp, _moon, _sun],
      strengths: [2.6 * flicker * (1 - day * 0.8), 0.3 * (1 - day), 1.2 * day],
      air: _mix(0.62, 0.95, day),
      tint: Color.lerp(StoryColors.nightAir, StoryColors.dayAir, day)!,
      fill: 1.1,
    );
    _hisBed.stand(_bed);
    _herBed.stand(_otherBed);
    _chest
      ..stand(_chestAt, turn: -0.55)
      ..open(
        1 -
            during(t, _Hill.lands, _Hill.lands + 0.2, _in) *
                (1 - during(t, _Hill.sorts - 0.3, _Hill.sorts, _over)),
      );
    const post = Spot(x: -1.15, y: 0, z: 0.9);
    _post.stand(post);
    _lantern
      ..stand(Spot(x: post.x, y: 1, z: post.z))
      ..floor = -9;
    _sleep(take);
    _sort(take);
    _throw(take);
    _swoop(take);
    _camera(take);
  }

  /// Lays somebody on their back in a [bed], with the head on the pillow. At
  /// one they are wholly down.
  void _lay(Actor who, Spot bed, double down, {double over = pi / 2 - 0.5}) {
    if (down <= 0) return;
    who
      ..turn = who.turn * (1 - down)
      ..float(
        Spot(
          x: _mix(who.x, bed.x + 0.02, down),
          y: _mix(who.y + 0.95, bed.y + _lies, down),
          z: _mix(who.z, bed.z, down),
        ),
        pi / 2 * down,
      )
      ..whole.turn = over * down;
  }

  // Toby.

  void _sleep(Take take) {
    final t = take.at;
    // Awake and up for a moment, when the sun is there.
    final up =
        during(t, _Hill.morning, _Hill.morning + 0.5, _over) *
        (1 - during(t, _Hill.night - 0.3, _Hill.night + 0.15, _in));
    final throws =
        during(t, _Hill.chosen + 0.05, _Hill.throws - 0.05) *
        (1 - during(t, _Hill.lands + 0.3, _Hill.lands + 0.7));
    final sits = max(up, throws);
    final fear = t > _Hill.shocked - 0.2 && t < _Hill.burns ? 1.0 : 0.0;
    toby.enter(take, _bed, mood: Mood.scared);
    toby.whole.turn = 0;
    if (sits < 0.5) {
      toby
        ..feel(_Hill.answers + 0.4, Mood.doubting)
        ..feel(_Hill.lands + 0.9, Mood.calm)
        ..feel(_Hill.sleeps, const Mood(open: 0))
        ..feel(_Hill.shocked - 0.35, Mood.scared)
        ..feel(_Hill.burns + 0.3, Mood.glad)
        ..feel(_Hill.sets, Mood.scared)
        ..talk(_Hill.calls, _Hill.calls + 0.8);
      _lay(toby, _bed, 1);
      // Only the head is not under the blanket. What is under it is not drawn.
      for (final box in toby.body.boxes) {
        box.shown = false;
      }
      for (final limb in [
        toby.leftArm,
        toby.rightArm,
        toby.leftLeg,
        toby.rightLeg,
      ]) {
        limb.shown = false;
      }
      toby.head
        ..turn = -0.25 + sin(take.life * 40) * 0.02 * fear
        ..nod = 0.1;
      // An arm out of the blanket, that points at the other bed.
      final points = bumps(t, _Hill.calls - 0.1, _Hill.answers + 0.6);
      if (points > 0) {
        toby.rightArm
          ..shown = true
          ..nod = -1.5 * points + sin(t * 14) * 0.15
          ..roll = -0.3;
      }
    } else {
      final hop = 1 - (sits - 0.5) * 2;
      toby
        ..stand(
          Spot(x: _bed.x - 0.3, y: 0.02 + sits * 0.02, z: _bed.z),
          turn: 0.75,
        )
        ..feel(_Hill.chosen, Mood.fierce)
        ..feel(_Hill.lands + 0.1, Mood.glad)
        ..feel(_Hill.morning, Mood.glad)
        ..feel(_Hill.sorts + 0.3, Mood.doubting)
        ..feel(_Hill.sets + 0.5, Mood.scared)
        ..pose(0, 0, Pose.sits)
        ..y -= hop * 0.2 + 0.06
        ..pose(
          _Hill.chosen + 0.1,
          _Hill.throws - 0.1,
          const Pose(rightArm: Bend(-3.3, 0.2)),
        )
        ..pose(
          _Hill.throws - 0.05,
          _Hill.throws + 0.08,
          const Pose(rightArm: Bend(-1.1, 0.1)),
          _out,
        )
        // Such a deep breath that everything goes up with it.
        ..pose(
          _Hill.morning + 0.7,
          _Hill.morning + 1.2,
          const Pose(
            head: Bend(-0.35),
            leftArm: Bend(-0.2, -0.25),
            rightArm: Bend(-0.2, 0.25),
          ),
        )
        ..pose(
          _Hill.morning + 1.5,
          _Hill.morning + 2,
          const Pose(
            head: Bend(0.12),
            leftArm: Bend(-0.3, -0.05),
            rightArm: Bend(-0.3, 0.05),
          ),
        )
        ..turnTo(_Hill.hops + 0.5, _Hill.hops + 0.9, 1.35)
        ..pose(
          _Hill.sets,
          _Hill.sets + 0.4,
          Pose.head(side: -0.5, down: -0.35),
        );
    }
    toby.show();
    // Up to the chin, over the toes, and up again.
    _hisBed.cover(sits < 0.5 ? 1 : 0.62);
  }

  static double bumps(double t, double from, double to) =>
      during(t, from, from + 0.2) * (1 - during(t, to - 0.2, to));

  // Nora.

  void _sort(Take take) {
    final t = take.at;
    final hit = take.chosen == 0;
    nora
      ..enter(
        take,
        _sorting,
        turn: 0.75,
        pose: const Pose(
          rightArm: Bend(-1.2, -0.25),
          leftArm: Bend(-1.0, 0.35),
          head: Bend(0.42),
        ),
      )
      ..whole.turn = 0
      // One look at it from each side.
      ..pose(1.4, 1.8, Pose.head(down: 0.42, tilt: 0.25))
      ..pose(2.6, 3.0, Pose.head(down: 0.42, tilt: -0.25))
      ..turnTo(_Hill.calls + 0.4, _Hill.calls + 0.8, -0.55)
      ..pose(_Hill.calls + 0.4, _Hill.calls + 0.8, Pose.head())
      ..feel(_Hill.calls + 0.4, Mood.doubting)
      ..talk(_Hill.answers, _Hill.answers + 1.2)
      ..turnTo(_Hill.answers + 0.9, _Hill.answers + 1.4, 0.55)
      ..pose(_Hill.answers + 0.9, _Hill.answers + 1.4, Pose.head(down: 0.42))
      ..feel(_Hill.answers + 1, Mood.calm);
    for (var i = 0; i < 3; i++) {
      final at = _Hill.asks + 0.6 + i * 1.5;
      nora.pose(
        at,
        at + 0.4,
        Pose.head(down: 0.42, tilt: i.isEven ? 0.3 : -0.3),
      );
    }
    _sorter
      ..dirt.shown = t < _Hill.lands || t > _Hill.sorts + 0.1
      ..dirt.turn = take.life * 0.0 + sin(t * 1.3) * 0.7
      ..snow.shown = hit && t > _Hill.lands && t < _Hill.hops + 0.3;
    if (t > _Hill.lands && t < _Hill.hops) {
      final falls = during(t, _Hill.lands, _Hill.inBed, _even);
      if (hit) {
        // Straight back, with the boots in the air.
        final kicks = 1 - during(t, _Hill.sleeps + 0.2, _Hill.sleeps + 0.6);
        nora
          ..feel(_Hill.lands, Mood.amazed)
          ..feel(_Hill.inBed + 0.1, const Mood(brows: Brows.angry))
          ..pose(
            _Hill.lands,
            _Hill.lands + 0.15,
            Pose(
              leftArm: const Bend(-2.4, -0.5),
              rightArm: const Bend(-2.4, 0.5),
              leftLeg: Bend(-1.5 * kicks - 0.05, -0.12),
              rightLeg: Bend(-1.25 * kicks - 0.05, 0.12),
              head: const Bend(0),
            ),
            _out,
          )
          ..pose(_Hill.sleeps, _Hill.sleeps + 0.4, Pose.arms(-0.2, 0.1));
        _lay(nora, _otherBed, falls, over: pi / 2 - 0.45);
      } else {
        // With both arms ahead, onto the pillow.
        nora
          ..feel(_Hill.lands - 0.3, Mood.amazed)
          ..feel(_Hill.lands + 0.1, Mood.laughing)
          ..pose(
            _Hill.lands,
            _Hill.lands + 0.15,
            const Pose(
              leftArm: Bend(-2.9, -0.1),
              rightArm: Bend(-2.9, 0.1),
              head: Bend(-0.35),
            ),
            _out,
          );
        _lay(nora, _otherBed, falls, over: -pi / 2 + 0.75);
      }
      nora
        ..y += 4 * 0.55 * falls * (1 - falls)
        ..feel(_Hill.sleeps, const Mood(open: 0))
        ..feel(_Hill.shocked - 0.1, Mood.amazed)
        ..feel(
          _Hill.morning,
          hit ? const Mood(brows: Brows.angry) : Mood.laughing,
        );
    }
    if (t >= _Hill.hops) {
      final back = during(t, _Hill.hops, _Hill.hops + 0.5, _even);
      nora
        ..stand(
          mixed(
            Spot(x: _otherBed.x + 0.6, y: 0.5, z: _otherBed.z + 0.4),
            _sorting,
            back,
          ),
          turn: 0.9,
        )
        ..y += 4 * 0.5 * back * (1 - back)
        ..feel(_Hill.hops, Mood.glad)
        ..feel(_Hill.sorts + 0.4, Mood.calm)
        ..gesture(
          _Hill.sorts - 0.4,
          _Hill.sorts + 0.35,
          const Pose(body: Bend(0.5), rightArm: Bend(-1.6)),
        );
    }
    nora.show();
    _herBed.cover(0);
  }

  // What Toby throws.

  void _throw(Take take) {
    final t = take.at;
    final hit = take.chosen == 0;
    final flies = during(t, _Hill.throws, _Hill.lands, _even);
    const from = Spot(x: -2.9, y: 1.9, z: 1.7);
    final to = hit
        ? const Spot(x: 2.85, y: 1.65, z: 1.1)
        : const Spot(x: 0.05, y: 0.72, z: 0.75);
    final at = mixed(from, to, flies);
    final thing = hit ? _snowball : _diamond;
    _snowball.shown = _diamond.shown = false;
    final there = hit ? t < _Hill.lands : t < _Hill.inBed - 0.1;
    if (t > _Hill.throws && there) {
      thing
        ..shown = true
        ..stand(
          Spot(x: at.x, y: at.y + 4 * 0.9 * flies * (1 - flies), z: at.z),
          turn: hit ? 0 : t * 7,
        )
        ..roll = hit ? -t * 9 : 0;
    }
    if (!hit && t > _Hill.morning && t < _Hill.hops) {
      // Still hers.
      _diamond
        ..shown = true
        ..stand(
          Spot(x: 0.0, y: 1.25 + sin(take.life * 2) * 0.05, z: 1.0),
          turn: take.life * 2,
        );
    }
    if (hit) {
      _snow.fly(t, _Hill.lands, const Spot(x: 2.9, y: 1.7, z: 1.1), up: 2.2);
    }
  }

  // What comes for them.

  void _swoop(Take take) {
    final t = take.at;
    // Around and around over the camp.
    Spot circle(double t) => Spot(
      x: 0.6 + cos(t * 0.95 - 0.4) * 4.4,
      y: 4.1 + sin(t * 1.9) * 0.35,
      z: -1.6 + sin(t * 0.95 - 0.4) * 1.9,
    );
    // Down to a bed, and up on the other side.
    Spot dive(double from, Spot low) {
      final k = during(t, from, from + 2.1, Curves.easeInOutSine);
      final arc = sin(k * pi);
      final way = mixed(circle(from), circle(from + 2.1), k);
      return mixed(way, low, arc * arc);
    }

    const nose = Spot(x: -3.05, y: 1.5, z: 1.72);
    var at = circle(t);
    if (t > _Hill.dives && t < _Hill.dives + 2.1) {
      at = dive(_Hill.dives, const Spot(x: -2.6, y: 2.1, z: 1.4));
    }
    final comes = during(
      t,
      _Hill.cutscene - 0.2,
      _Hill.shocked,
      Curves.easeInOutQuad,
    );
    at = mixed(at, nose, comes);
    final flees = during(t, _Hill.burns, _Hill.burns + 0.9, _in);
    at = Spot(
      x: at.x + flees * 2,
      y:
          at.y +
          flees * 5 +
          bump(t, _Hill.burns - 0.08, _Hill.burns + 0.2) * 0.3,
      z: at.z - flees * 3,
    );
    // It looks where it goes, and at the end at who is in bed.
    final before = circle(t - 0.05);
    final after = circle(t + 0.05);
    final ahead = atan2(after.x - before.x, after.z - before.z);
    final frozen =
        during(t, _Hill.shocked - 0.1, _Hill.shocked) *
        (1 - during(t, _Hill.burns, _Hill.burns + 0.1));
    _swooper
      ..stand(at, turn: ahead + (-0.75 - ahead) * comes)
      ..roll = shake(t, _Hill.burns, speed: 40, lasts: 0.8) * 0.5
      ..floor = 0
      ..beat(take.life, much: 1 - frozen)
      ..stare(frozen)
      ..whole.nod = 0.35 * comes * (1 - frozen)
      ..shown = (t < _Hill.burns + 0.42 || t > _Hill.night + 0.2);
    for (final (i, late) in const [0.0, 0.15, 0.34].indexed) {
      _smoke[i].rise(
        t,
        _Hill.burns + late,
        Spot(x: nose.x + late, y: nose.y + late * 2.5, z: nose.z - late),
        wide: 0.15,
        tall: 0.6,
      );
    }
  }

  // The camera.

  static const wide = Shot(
    eye: Spot(x: -0.15, y: 2.5, z: 10.4),
    look: Spot(x: -0.35, y: 1.95, z: 0.4),
    wide: 0.5,
    high: 0.3,
  );
  static const _low = Shot(
    eye: Spot(x: -1.35, y: 1.15, z: 6.4),
    look: Spot(x: -2.6, y: 1.75, z: 0.5),
    wide: 0.43,
    high: 0.32,
  );
  static const _hero = Shot(
    eye: Spot(x: -0.6, y: 1.6, z: 9.4),
    look: Spot(x: -1.1, y: 2.1, z: 0.4),
    wide: 0.44,
    high: 0.32,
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
    at = Shot.between(at, _hero, during(t, _Hill.burns, _Hill.lettered + 0.6));
    at = Shot.between(
      at,
      wide,
      during(t, _Hill.morning - 0.4, _Hill.morning + 0.8),
    );
    final knock =
        shake(t, _Hill.dives + 1.05) * 0.04 +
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

  Sky _skyAt(double t) {
    final up = during(t, _Hill.rises, _Hill.rises + 2.2, Curves.easeOutCubic);
    final over = during(t, _Hill.sets, _Hill.night, Curves.easeInOutSine);
    // Up from behind the hills, and in one bow to the other side.
    final turn = -0.16 + up * 0.44 + over * 3.1;
    final sun = Spot(x: -0.34 + turn * 0.3, y: sin(turn) * 0.72, z: -1);
    final moon = Spot(x: 0.45, y: 0.62 - 0.9 * _day(t), z: -1);
    if (t < _Hill.sets) {
      final day = during(t, _Hill.lettered + 1.9, _Hill.morning + 1);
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
    return over < 0.5
        ? Sky.between(_daySky, _dawnSky, over * 2, sun: sun)
        : Sky.between(_dawnSky, _nightSky, over * 2 - 1, sun: sun, moon: moon);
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
      both ? "2 / 2 SLEEPING" : "1 / 2 SLEEPING",
      at: t,
      from: both ? _Hill.sleeps : 0.7,
      until: both ? _Hill.cutscene : _Hill.dives - 0.1,
      color: both ? StoryColors.ready : StoryColors.words,
    );
  }
}
