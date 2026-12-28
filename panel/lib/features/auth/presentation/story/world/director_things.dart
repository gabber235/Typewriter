part of "../story.dart";

/// What stands in the mine, and what falls, lands and glows in it.
extension _Things on Director {
  void _build(Pixels pixels) {
    Skin all(String name) => pixels.all(name);
    final gem = Skin(pixels["emerald"], left: pixels["emerald side"]);
    _emerald = Joint(
      y: 33.6,
      z: 7,
      boxes: [
        Box(0, -8, 0.8, 11, 16, 3, gem),
        Box(0, -5.5, 0.8, 15, 11, 2.4, gem),
      ],
    );
    door = Joint(
      z: -10,
      boxes: [
        Box(
          0,
          0,
          0,
          64,
          64,
          12,
          Skin(pixels["door"], left: pixels["door side"]),
        ),
      ],
      joints: [_emerald],
    );
    _chips = [
      for (var i = 0; i < 11; i++)
        Joint(
          boxes: [
            Box(0, -0.8, 0, 1.7, 1.7, 1.7, all("emerald side"), shines: 0.7),
          ],
        ),
    ];
    _emeraldBits = Joint(joints: _chips);

    final iron = all("iron");
    final glass = all("glass");
    _lantern = Joint(
      x: MineLight.lanternAt.x * 16,
      z: MineLight.lanternAt.z * 16,
      boxes: [
        Box(0, 0, 0, 7, 1.4, 7, iron),
        Box(0, 1.4, 0, 5.4, 6.6, 5.4, glass, shines: 1),
        Box(0, 8, 0, 6.6, 1.4, 6.6, iron),
        Box(0, 9.4, 0, 3, 1.4, 3, iron),
      ],
    );
    final crate = all("crate");
    final log = Skin(pixels["log"], top: pixels["log end"]);
    _crates = Joint(
      joints: [
        Joint(
          x: -29,
          z: 58,
          turn: 0.35,
          boxes: [Box(0, 0, 0, 15, 15, 15, crate)],
        ),
        Joint(
          x: -68,
          z: 66,
          turn: -0.35,
          boxes: [Box(0, 0, 0, 16, 16, 16, crate)],
        ),
        Joint(
          x: -27.5,
          y: 15,
          z: 57,
          turn: 0.75,
          boxes: [Box(0, 0, 0, 12, 11, 12, crate)],
        ),
      ],
    );
    _posts = Joint(
      joints: [
        for (final (x, z) in const [(-74.0, 18.0), (55.0, 18.0)])
          Joint(
            x: x,
            z: z,
            boxes: [
              Box(0, 0, 0, 11, 104, 11, log),
              Box(0, 0, 0, 14, 5, 14, all("planks")),
            ],
          ),
        Joint(
          x: -13,
          y: 92,
          z: 20,
          boxes: [Box(0, 0, 0, 176, 10, 10, all("planks"))],
        ),
      ],
    );
    _rail = Joint(
      x: Director.cartHome.x * 16,
      z: Director.cartHome.z * 16,
      turn: Director._railTurn,
      boxes: [
        for (var i = -12; i < 13; i++)
          Box(0, 0, i * 9.0, 18, 0.9, 3.4, all("planks")),
        for (final side in const [-1.0, 1.0])
          for (var i = -4; i < 5; i++)
            Box(side * 6, 0.9, i * 26.0, 1.5, 1.3, 26, all("rail")),
      ],
    );
    final outside = Skin(pixels["iron"], top: pixels["rail"]);
    Joint wheels() => Joint(
      boxes: [
        for (final side in const [-1.0, 1.0])
          for (final end in const [-5.5, 5.5])
            Box(side * 6, 2, end, 1.8, 4.4, 4.4, all("dark")),
      ],
    );
    _cart = Joint(
      joints: [wheels()],
      boxes: [
        Box(0, 4, 0, 14, 1.4, 20, all("iron in")),
        Box(-7, 4, 0, 1.6, 10, 20, outside),
        Box(7, 4, 0, 1.6, 10, 20, outside),
        Box(0, 4, 10, 15.6, 10, 1.6, outside),
        Box(0, 4, -10, 15.6, 10, 1.6, outside),
      ],
    );
    _cartBack = Joint(joints: [_cart]);
    _dirt = [
      for (var i = 0; i < 5; i++)
        Joint(y: i * 14.0, boxes: [Box(0, 0, 0, 14, 14, 14, all("dirt"))]),
    ];
    _tower = Joint(
      x: Director.towerHome.x * 16,
      z: Director.towerHome.z * 16,
      joints: _dirt,
    );
    final red = all("wattle");
    final feather = all("feather");
    _heart = [
      for (var i = 0; i < 3; i++)
        Joint(
          boxes: [
            for (final (x, y, w, h) in const [
              (-1.5, 2.0, 2.0, 1.0),
              (1.5, 2.0, 2.0, 1.0),
              (0.0, 0.0, 5.0, 2.0),
              (0.0, -1.0, 3.0, 1.0),
              (0.0, -2.0, 1.0, 1.0),
            ])
              Box(x, y, 0, w, h, 1, red, shines: 0.6),
          ],
        ),
    ];
    _hearts = Joint(joints: _heart);
    _puff = [
      for (var i = 0; i < 14; i++)
        Joint(boxes: [Box(0, -1, 0, 2, 2, 2, all("ground 1"), shines: 0.12)]),
    ];
    _puffs = Joint(joints: _puff);
    _feathers = [
      for (var i = 0; i < 40; i++)
        Joint(
          boxes: [
            for (final (y, high, wide) in const [
              (-4.4, 1.6, 2.4),
              (-2.8, 3.2, 3.9),
              (0.4, 2.2, 3.1),
              (2.6, 1.4, 2.0),
              (4.0, 0.9, 1.0),
            ])
              Box(
                wide > 3.5 ? -0.25 : 0,
                y,
                0,
                wide,
                high,
                0.36,
                feather,
                shines: 0.5,
              ),
            Box(0, -6.4, 0, 0.5, 9.6, 0.5, all("quill"), shines: 0.5),
          ],
        ),
    ];
    _letters = [
      ..._word("THE", pixels, top: 9.4, size: 0.62),
      ..._word("GATEKEEPER", pixels, top: 0, size: 1),
    ];
    _title = Joint(joints: _letters);
  }

  static List<Joint> _word(
    String word,
    Pixels pixels, {
    required double top,
    required double size,
  }) {
    final skin = Skin(
      pixels["gold"],
      left: pixels["gold side"],
      top: pixels["gold side"],
    );
    final wide = word.length * 6 - 1;
    return [
      for (final (place, letter) in word.split("").indexed)
        Joint(
          x: (place * 6 + 2.5 - wide / 2) * size,
          y: top,
          boxes: [
            for (final (x, y, w, h) in _letterBoxes(letter))
              Box(
                (x + w / 2 - 2.5) * size,
                (y - 0.17) * size,
                0,
                (w + 0.34) * size,
                (h + 0.34) * size,
                2,
                skin,
                shines: 0.72,
              ),
          ],
        ),
    ];
  }

  static const _shapes = {
    "T": ["#####", "#####", "..#..", "..#..", "..#..", "..#..", "..#.."],
    "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
    "G": [".####", "#....", "#....", "#.###", "#...#", "#...#", ".####"],
    "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
    "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
    "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
  };

  /// The fewest boxes that make a letter: first what stands, then what lies.
  static List<(double, double, double, double)> _letterBoxes(String letter) {
    final rows = _shapes[letter]!;
    final left = [
      for (final row in rows) row.split("").map((it) => it == "#").toList(),
    ];
    final boxes = <(double, double, double, double)>[];
    for (final least in const [3, 1]) {
      for (var x = 0; x < 5; x++) {
        for (var y = 0; y < 7; y++) {
          var high = 0;
          while (y + high < 7 && left[y + high][x]) {
            high++;
          }
          if (high < least) continue;
          var wide = 1;
          if (least == 1) {
            high = 1;
            while (x + wide < 5 && left[y][x + wide]) {
              wide++;
            }
          }
          for (var i = 0; i < high; i++) {
            for (var j = 0; j < wide; j++) {
              left[y + i][x + j] = false;
            }
          }
          boxes.add((
            x.toDouble(),
            (7 - y - high).toDouble(),
            wide.toDouble(),
            high.toDouble(),
          ));
        }
      }
    }
    return boxes;
  }

  // The gate.

  void _gate(double t, double life) {
    _up = along(t, const [
      (Beats.opens, 0, _soft),
      (Beats.opens + 0.3, 0.6, _over),
      (Beats.opens + 0.45, 0.5, _soft),
      (Beats.rises, 0.5, _soft),
      (Beats.rises + 1.5, 4.4, Curves.easeInOutQuad),
      (Beats.rises + 1.65, 4.25, _out),
    ]);
    door
      ..y = _up * 16
      ..x =
          shake(t, Beats.strike, lasts: 0.3) * 0.5 +
          (t > Beats.rises && t < Beats.rises + 1.5 ? sin(t * 61) * 0.3 : 0) +
          shake(t, Beats.opens, lasts: 0.6) * 0.5;
    final glow = along(t, const [
      (Beats.strike, 0.12, _soft),
      (Beats.strike + 0.05, 0.9, _out),
      (Beats.strike + 0.6, 0.12, _soft),
      (Beats.glows, 0.12, _soft),
      (Beats.glows + 0.4, 1.5, _over),
      (Beats.rises, 1.1, _soft),
      (Beats.rises + 1.3, 0, _soft),
    ]);
    for (final box in _emerald.boxes) {
      box.shines = (0.25 + glow * 0.6).clamp(0, 1);
    }
    final gate = during(t, Beats.opens, Beats.opens + 0.8, _out);
    final flicker = 0.96 + 0.03 * sin(life * 9.1) + 0.02 * sin(life * 23.7);
    // Before the cutscene the lantern leaves the stage to the gate.
    final dim = 1 - 0.55 * during(t, Beats.opens, Beats.cutscene, _soft);
    light = MineLight(
      lantern:
          flicker * dim * (1 + 0.1 * bump(t, Beats.shadow, Beats.recoil + 0.8)),
      gate: gate * (1.05 + 0.03 * sin(life * 1.7)),
      open: _up,
      emerald: glow,
      air: 1 - 0.18 * during(t, Beats.opens, Beats.cutscene, _soft),
      fill:
          1 +
          0.75 * during(t, Beats.chicken - 0.8, Beats.chicken - 0.2) -
          0.35 * during(t, Beats.mounts, Beats.title),
    );
  }

  // Everything else.

  void _things(double t, double life, {required bool tower}) {
    for (final (i, chip) in _chips.indexed) {
      final time = t - Beats.strike;
      chip.shown = time > 0 && time < 1.1;
      if (!chip.shown) continue;
      final side = (i / (_chips.length - 1) - 0.5) * 2;
      final up = 2.2 + (i * 7 % 5) * 0.55;
      final out = 1.4 + (i * 3 % 4) * 0.5;
      final fall = 2.05 + up * time - 5.6 * time * time;
      chip
        ..x = (0.1 + side * 1.5 * time) * 16
        ..y = max(0.05, fall) * 16
        ..z = (0.4 + out * time) * 16
        ..turn = time * (5 + i)
        ..nod = time * (7 - i)
        ..resize(1 - during(time, 0.7, 1.1));
    }
    _cart.y = 0;
    final s = sin(Director._railTurn);
    final c = cos(Director._railTurn);
    _cartBack
      ..x = (Director.cartHome.x + s * _cartAlong) * 16
      ..z = (Director.cartHome.z + c * _cartAlong) * 16
      ..turn = Director._railTurn
      ..nod = tower
          ? 0
          : shake(t, Beats.escape + 0.98, speed: 24, lasts: 0.8) * 0.16
      ..y = tower ? 0 : bump(t, Beats.charge + 0.3, Beats.charge + 0.42) * 1.4;
    for (final (i, dirt) in _dirt.indexed) {
      final from = Director._placesDirt(i) - 0.04;
      dirt.shown = tower && t > from;
      final lands = during(t, from, from + 0.18, _over);
      dirt.resize(max(0.01, lands));
    }
    for (final (i, heart) in _heart.indexed) {
      final time = t - Beats.ticks - 0.9 - i * 0.34;
      heart
        ..shown = time > 0 && time < 1.5
        ..x = (mumAt.x - 0.35 + (i - 1) * 0.34 + sin(time * 4 + i) * 0.1) * 16
        ..y = (2.15 + time * 0.62) * 16
        ..z = (mumAt.z + 0.5) * 16
        ..turn = 0.3
        ..resize(
          during(time, 0, 0.25, _over) * (1 - during(time, 1.1, 1.5)) * 0.95,
        );
    }
    _dust(t);
    _feather(t, life);
    for (final (i, letter) in _letters.indexed) {
      final from = Beats.title - 0.18 + i * 0.03;
      final lands = during(t, from, from + 0.22, _in);
      letter
        ..shown = t > from && t < Beats.ends
        ..y =
            (i < 3 ? 9.4 : 0) +
            (1 - lands) * 34 +
            shake(t, from + 0.22, speed: 30, lasts: 0.35).abs() * 1.4
        ..roll = (1 - lands) * (i.isEven ? 0.5 : -0.5)
        ..z = 0;
    }
  }

  /// Dust where something heavy lands: the gate, the cart and each block.
  void _dust(double t) {
    for (final puff in _puff) {
      puff.shown = false;
    }
    void burst(double since, double x, double y, double z, double wide) {
      final time = t - since;
      if (time < 0 || time > 0.7) return;
      for (final (i, puff) in _puff.indexed) {
        final around = i / _puff.length * 2 * pi;
        final far = _out.transform(time / 0.7) * (0.35 + (i * 5 % 4) * 0.12);
        puff
          ..shown = true
          ..x = (x + cos(around) * (wide + far)) * 16
          ..y = (y + 0.12 + time * (0.3 + (i * 3 % 5) * 0.14)) * 16
          ..z = (z + sin(around) * far) * 16
          ..turn = i + time * 3
          ..resize((1 - time / 0.7) * (0.8 + (i % 3) * 0.35));
      }
    }

    burst(Beats.opens, 0, 0, 0.15, 1.7);
    burst(Beats.rises, 0, 0, 0.15, 1.7);
    burst(Beats.rises + 1.5, 0, 3.9, 0.1, 1.6);
    burst(Beats.title + 0.1, 0, 3.0, 0.6, 2.2);
    burst(Beats.recoil + 0.26, playerAt.x, 0, playerAt.z, 0.2);
  }

  /// Large feathers fill the picture, and the last one falls into the swing.
  void _feather(double t, double life) {
    final time = t > Beats.ends / 2
        ? t - Beats.feathers
        : t + Beats.ends - Beats.feathers;
    for (final (i, feather) in _feathers.indexed) {
      // Each comes from where the chicken was, past the camera.
      final own = time - (i * 7 % 40) * 0.009;
      final last = i == 3;
      final lasts = last ? 1.75 : 1.15 + (i % 4) * 0.13;
      feather.shown = own > 0 && own < lasts && !Director._opens(t, life);
      if (!feather.shown) continue;
      final column = last ? 1.5 : i % 8 - 3.5;
      final row = i ~/ 8 - 1.9;
      final spread = _out.transform(min(1, own / 0.42));
      final falls = max(0, own - 0.5);
      feather
        ..x = (column * 0.29 * spread + sin(own * 3 + i) * 0.05) * 16
        ..y = (row * -0.3 * spread - falls * falls * (last ? 0.62 : 2.1)) * 16
        ..z = -(1.05 + (i % 3) * 0.12) * 16
        ..resize((0.35 + 0.65 * spread) * (last ? 0.34 : 1.2))
        ..turn = sin(own * 2 + i) * 0.5
        ..nod = sin(own * 2.4 + i * 2) * 0.4
        ..roll = i * 1.3 + sin(own * 2.6 + i) * 0.7;
    }
  }
}
