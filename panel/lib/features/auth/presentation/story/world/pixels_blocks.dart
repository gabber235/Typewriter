part of "../story.dart";

const _grass = 0x7CC64F;
const _soil = 0x9C6D45;
const _oak = 0xCB9E5F;
const _spruce = 0x8C6239;
const _rockGray = 0x969AA2;
const _slate = 0x5B6072;
const _iron = 0xC9CED8;
const _darkIron = 0x4C5160;
const _jewel = 0x2FCB78;
const _water = 0x35B4EC;

/// Still water in white light. There is room above it for the waves.
const _mirror = 0xD2D2D2;

/// What a wall looks like through the water before it. The brown of the ground
/// would turn gray there.
const _wet = 0x2FA7C9;

/// How many drawings there are of what nature makes, so nobody sees the same one
/// over and over. The first has the name alone.
const _kinds = 3;

/// Everything that stands on the grid, and what lies or grows on it.
void _paintBlocks(_PixelSheet sheet) {
  void block(String name, _Paint color) => sheet.paint(name, 16, 16, color);
  void kinds(String name, _Paint Function(int kind) paint) {
    for (var kind = 0; kind < _kinds; kind++) {
      block(kind == 0 ? name : "$name $kind", paint(kind));
    }
  }

  _paintGround(block, kinds);
  _paintRock(sheet, block, kinds);
  _paintWood(block);
  _paintPlants(sheet, block, kinds);
  _paintTrack(block);

  // The light on still water: strokes that get longer and shorter where they
  // are.
  const strokes = [
    (3, 1, 5, 0.0, 1.0),
    (11, 4, 6, 0.4, 2.0),
    (5, 8, 6, 0.7, 1.0),
    (13, 10, 4, 0.2, 1.0),
    (3, 13, 4, 0.5, 2.0),
    (10, 14, 6, 0.9, 1.0),
  ];
  _Paint water(int turn) => (x, y) {
    for (final (at, row, wide, from, step) in strokes) {
      if (y != row) continue;
      final long = wide * (0.5 + 0.5 * sin((turn / _waters + from) * 2 * pi));
      if ((x + 0.5 - at).abs() < long / 2) {
        return _blend(_water, 0xDDF6FF, step * 0.2);
      }
    }
    return _water;
  };
  for (var turn = 0; turn < _waters; turn++) {
    block("water $turn", water(turn));
  }
  block("water block", water(3));
  // One that mirrors has the color of what is in it, so it has none itself.
  for (var turn = 0; turn < _waters; turn++) {
    final still = water(turn);
    block("mirror $turn", (x, y) {
      final lit = (still(x, y) >> 16 & 0xFF) - (_water >> 16);
      return _blend(_mirror, 0xFFFFFF, lit / 90);
    });
  }
}

typedef _Block = void Function(String name, _Paint color);
typedef _Kinds = void Function(String name, _Paint Function(int kind) paint);

/// Earth, grass and sand.
void _paintGround(_Block block, _Kinds kinds) {
  _Paint soil(int kind) => _strewn(_soil, 11 + kind, const [
    ["-- ", "---"],
    [" --", "-- "],
    ["++", "+ "],
    ["=="],
    ["---"],
  ], often: 0.75);
  _Paint lawn(int kind) => _strewn(
    _grass,
    31 + kind,
    const [
      ["+ +", "+++"],
      [" +", "++"],
      ["- -", "---"],
      ["-- "],
      ["++"],
    ],
    cell: (5, 5),
    often: 0.45,
  );
  _Paint sand(int kind) => _strewn(
    0xF2DDA4,
    51 + kind,
    const [
      ["---- ", " ----"],
      ["+++++"],
      ["  ---", "---  "],
    ],
    cell: (8, 5),
    often: 0.62,
  );

  // How far the grass hangs down over the earth, in soft steps.
  const hangs = [
    [4, 4, 5, 6, 6, 5, 4, 4, 3, 3, 4, 5, 5, 4, 3, 3],
    [3, 4, 4, 5, 5, 4, 3, 3, 4, 6, 6, 6, 5, 4, 4, 3],
    [4, 5, 5, 4, 4, 3, 3, 4, 5, 5, 4, 4, 6, 6, 5, 4],
  ];
  _Paint side(int kind) {
    final below = soil(kind);
    final hang = hangs[kind];
    return (x, y) {
      final deep = hang[x];
      if (y >= deep) return _tone(below(x, y), y == deep ? -1.5 : 0);
      if (y == deep - 1) return _tone(_grass, -1.4);
      return _tone(_grass, y == 0 ? 0.8 : (y == deep - 2 ? -0.5 : 0));
    };
  }

  _Paint through(_Paint paint) =>
      (x, y) => _blend(paint(x, y), _wet, 0.62);

  kinds("dirt", soil);
  kinds("grass bottom", soil);
  kinds("grass top", lawn);
  kinds("grass", side);
  kinds("sand", sand);
  block("dirt wet", through(soil(0)));
  // Its upper edge comes out of the water.
  final bank = through(side(0));
  block("grass wet", (x, y) => y < 2 ? _tone(_grass, 0.8) : bank(x, y));
  final shallow = sand(0);
  block("sand wet", (x, y) => _blend(shallow(x, y), _wet, 0.2));
  // The same sand with some stones in it, so it goes over into the rest.
  final stones = _strewn(0xF2DDA4, 95, const [
    [" -- ", "-==-", " == "],
    ["-- ", "==-"],
    ["--"],
  ], often: 0.5);
  block("gravel wet", (x, y) => _blend(stones(x, y), _wet, 0.2));
  block("red wool", _strewn(0xE0403A, 61, _knit, cell: (5, 4)));
  block("white wool", _strewn(0xF3F2EC, 62, _knit, cell: (5, 4)));
}

const _knit = [
  ["--"],
  ["-"],
  ["++"],
];

/// The rock of the mine, and what people made of it.
void _paintRock(_PixelSheet sheet, _Block block, _Kinds kinds) {
  const chips = [
    ["=-----  ", "   ----="],
    ["++++++ ", " +++++ "],
    ["==    ", "-====-", "     -"],
    ["-----", "--   "],
  ];
  _Paint rock(int kind) =>
      _strewn(_rockGray, 71 + kind, chips, cell: (8, 5), often: 0.46);
  kinds("stone", rock);
  // A floor is seen from the side, which presses its marks together. It has
  // fewer of them, and they are wider and quieter.
  kinds(
    "stone top",
    (kind) => _strewn(
      _rockGray,
      76 + kind,
      const [
        ["------  ", "--------", "   ---- "],
        ["++++++  ", " +++++++"],
        [",,,,,,  ", ",,,,,,,,", "  ,,,,, "],
      ],
      cell: (8, 8),
      often: 0.5,
    ),
  );
  kinds(
    "deepslate",
    (kind) => _strewn(
      _slate,
      81 + kind,
      const [
        ["-------", "  ---- "],
        ["++++++"],
        ["  ====", "------"],
        ["+++++ ", " +++++"],
      ],
      cell: (8, 4),
      often: 0.7,
    ),
  );
  _Paint pebbles(int kind) => _strewn(
    0x8B8784,
    91 + kind,
    const [
      [" ++  ", "+::: ", ":::--", " --- "],
      [" ::: ", ":::--", " --  "],
      [" ,,, ", ",,,--", " --- "],
      ["++:  ", ":::- ", " --  "],
    ],
    cell: (8, 5),
    often: 0.75,
  );
  kinds("gravel", pebbles);

  // Two rows of large bricks. Each has light on its upper edge.
  block("deepslate bricks", (x, y) {
    final row = y ~/ 8;
    final along = (x + (row == 0 ? 0 : 8)) % 16;
    final down = y % 8;
    if (down == 7 || along == 15) return _tone(_slate, -2.6);
    if (down == 0) return _tone(_slate, 1.5);
    if (along == 0) return _tone(_slate, 0.8);
    if (down == 6 || along == 14) return _tone(_slate, -0.9);
    final chip = row == 0
        ? along > 8 && along < 12 && down == 3
        : along > 3 && along < 8 && down == 4;
    return _tone(_slate, chip ? -0.8 : (row == 0 ? 0.25 : 0));
  });
  _Paint slab(int color) => (x, y) {
    if (x == 0 || y == 0) return _tone(color, 1.3);
    if (x == 15 || y == 15) return _tone(color, -2);
    final corner = (x == 2 || x == 13) && (y == 2 || y == 13);
    return _tone(color, corner ? -1.4 : (x + y < 11 ? 0.4 : 0));
  };
  block("smooth deepslate", slab(0x666B7E));

  // Large gems in the rock, cut with a light and a dark side.
  const gems = [
    "................",
    "...oo...........",
    "..oo*+......o*..",
    "..o*+-.....o*+-.",
    "..*++-.....*+-=.",
    "..++-=......-=..",
    "...-=...........",
    "................",
    ".......oo.......",
    "......oo*+......",
    "..*...o*++-.....",
    ".*+-..*++--..*..",
    "..-...+++-=.o+-.",
    ".......--=..*+-.",
    "........=....-..",
    "................",
  ];
  final around = rock(1);
  block("emerald ore", (x, y) {
    final cut = gems[y][x];
    if (cut != ".") return _tone(_jewel, _stepOf(cut) * 1.1);
    bool gem(int x, int y) => gems[y & 15][x & 15] != ".";
    final hollow = gem(x + 1, y) || gem(x - 1, y) || gem(x, y + 1);
    return _tone(around(x, y), hollow || gem(x, y - 1) ? -1.6 : 0);
  });

  /// One cut stone of [side] pixels: a flat table with a slope on every side.
  _Paint cut(int side) => (x, y) {
    final edge = min(min(x, y), min(side - 1 - x, side - 1 - y));
    if (edge == 0) return _tone(_jewel, -3.4);
    final slope = side ~/ 5;
    if (edge <= slope) {
      // The mitred corners give each side its own light.
      if (y == edge) return _tone(_jewel, 3);
      if (x == edge) return _tone(_jewel, 1.4);
      if (side - 1 - y == edge) return _tone(_jewel, -2);
      return _tone(_jewel, -1);
    }
    final glint = (x + y) - side;
    if (glint.abs() * 9 < side) return _tone(_jewel, 3.4);
    if (glint > side ~/ 5 && glint < side ~/ 4 + 1) return _tone(_jewel, 2);
    return _tone(_jewel, 0.6);
  };
  block("emerald block", cut(16));
  sheet
    ..paint("emerald blocks", 32, 32, cut(32))
    // The gate: four by four blocks, with a frame around the emerald.
    ..paint("door", 64, 64, (x, y) {
      final edge = min(min(x, y), min(63 - x, 63 - y));
      if (edge < 2) return _tone(_slate, edge == 0 ? -2 : 2);
      final inner = max((x - 31.5).abs(), (y - 31.5).abs());
      if (inner < 20) return _tone(_slate, inner > 18 ? 2.6 : -3);
      final corner = (x < 16 || x > 47) && (y < 16 || y > 47);
      if (!corner) return slab(0x666B7E)(x & 15, y & 15);
      // A bolt in every corner.
      final (bx, by) = ((x & 15) - 7.5, (y & 15) - 7.5);
      final far = max(bx.abs(), by.abs());
      if (far < 3) return _tone(_iron, bx + by < 0 ? 0.6 : -1.6);
      return _tone(slab(_slate)(x & 15, y & 15), far < 4 ? -2 : 0);
    });
}

/// Boards, trunks and what is made of them.
void _paintWood(_Block block) {
  // Four boards, each with one end and a line of its grain.
  _Paint boards(int color) => (x, y) {
    final board = y ~/ 4;
    final down = y % 4;
    if (down == 3) return _tone(color, -2.2);
    final end = const [11, 4, 14, 7][board];
    if (x == end) return _tone(color, -1.6);
    final own = const [0.0, 0.5, -0.4, 0.2][board];
    final from = const [2, 7, 5, 10][board];
    if (down == 1 && x >= from && x < from + 5) return _tone(color, own - 0.7);
    return _tone(color, own + (down == 0 ? 0.7 : 0));
  };
  // Wide strips of bark.
  const bark = [
    "+..-=+..-+..=+.-",
    "+..-=+..-+..=+.-",
    "+..-=+.--+..=..-",
    "+...=+.=-+.-=..-",
    "..-.=+.=.+.-=+.-",
    "..-==..=.+.-=+.-",
    "+.-=+..-.+..=+.-",
    "+.-=+..-=+..=+.-",
    "+.-=+..-=+..=+-=",
    "+..=+..-=...=+-=",
    "+..=+..-=..-=..=",
    "+..=..--=+.-=..-",
    "+..=..-==+..=+.-",
    "+...=.-==+..=+.-",
    "+..-=+.-=+..=+.-",
    "+..-=+.-=+..=+.-",
  ];
  _Paint rings(int wood, int bark) => (x, y) {
    final far = max((x - 7.5).abs(), (y - 7.5).abs()).floor();
    if (far == 7) return _tone(bark, x + y < 15 ? 0.6 : -0.6);
    return _tone(wood, const [-1.6, 0.4, 0.4, -1.2, 0.2, 0.2, -1.0][far]);
  };
  block("oak planks", boards(_oak));
  block("spruce planks", boards(_spruce));
  block("spruce log", _shaded(0x6B4A32, bark));
  block("spruce log top", rings(0xB98A55, 0x6B4A32));
  const white = 0xF4F1E8;
  const scars = [
    "................",
    ".###............",
    "..###......##...",
    "..........####..",
    "................",
    "-...............",
    "......##........",
    ".....#####....--",
    "................",
    "................",
    "##...........###",
    "###...........##",
    "................",
    ".......--.......",
    "....####........",
    ".....##.........",
  ];
  block("birch log", (x, y) {
    if (scars[y][x] == "#") return 0x4A4644;
    final round = x == 0 || x == 15 ? -1.1 : (x > 11 ? -0.4 : 0.0);
    return _tone(white, scars[y][x] == "-" ? -1 : round);
  });
  block("birch log top", rings(0xE3C48C, 0xE9E4D8));

  // Staves in two broad hoops.
  block("barrel", (x, y) {
    final hoop = y == 2 || y == 3 || y == 12 || y == 13;
    if (hoop) {
      if (x % 8 == 3 && y.isOdd) return _tone(_iron, 0.5);
      return _tone(_darkIron, y == 2 || y == 12 ? 1.8 : 0);
    }
    if (y == 4 || y == 14) return _tone(_spruce, -2.4);
    final along = x % 4;
    if (along == 3) return _tone(_spruce, -1.9);
    final own = const [0.5, -0.2, 0.9, 0.1][x ~/ 4];
    return _tone(_spruce, own + (along == 0 ? 0.8 : 0));
  });
  block("barrel top", (x, y) {
    final edge = min(min(x, y), min(15 - x, 15 - y));
    if (edge == 0) return _tone(_darkIron, x == 0 || y == 0 ? 1.8 : 0);
    if (edge == 1) return _tone(_spruce, 1.6);
    if (edge == 2) return _tone(_spruce, -2.4);
    return _tone(
      _spruce,
      y % 4 == 3
          ? -1.4
          : (y ~/ 4).isEven
          ? 0.3
          : 0.9,
    );
  });

  // Two shelves of thick books, some of them leaning into a gap.
  const books = {
    "r": 0xD9483F,
    "b": 0x3E74C8,
    "g": 0x4FA55A,
    "y": 0xF0B93A,
    "p": 0x8B5BB5,
    "c": 0xEFE3C4,
    "n": 0x3A2617,
  };
  const shelves = [
    "nrrbbnnyyggnrrpp",
    "nrrbbgnyyggnrrpp",
    "nccbbggyyggcccpp",
    "nrrbbggccggbrrpp",
    "nrrbbggyyggbrrcc",
    "nrrbbggyyggbrrpp",
  ];
  const lower = [
    "nggnnyybbbnrrcgg",
    "nggppyybbbnrrcgg",
    "nggppyycccnrrcgg",
    "ncappyybbbrrrcgg",
    "nggppccbbbyrrcgg",
    "nggppyybbbyrrcgg",
  ];
  block("bookshelf", (x, y) {
    final down = y % 8;
    if (down < 1 || down > 6) return _tone(_oak, down == 0 ? 0.8 : -1);
    if (x == 0 || x == 15) return _tone(_oak, x == 0 ? 0.4 : -1);
    final row = (y < 8 ? shelves : lower)[down - 1];
    final color = books[row[x]] ?? books["y"]!;
    // Light on the left of every back, and a shade under the shelf.
    final first = row[x - 1] != row[x];
    return _tone(color, (first ? 0.9 : 0) - (down == 1 ? 1.2 : 0));
  });
  block("bookshelf top", boards(_oak));
}

/// Leaves, flowers and what else grows.
void _paintPlants(_PixelSheet sheet, _Block block, _Kinds kinds) {
  // Bunches with light on their top and their own shade below.
  const bunches = [
    [" +++ ", "++++:", "++:--", " -== "],
    ["++++ ", ":+++-", " --= "],
    ["+++", "++-", "-=="],
    ["=-", "-="],
    [" *++", "+++-", "---="],
  ];
  _Paint leaves(int color, int seed) =>
      _strewn(color, seed, bunches, often: 0.92);
  kinds("birch leaves", (kind) => leaves(0x8DC74B, 101 + kind));
  kinds("spruce leaves", (kind) => leaves(0x3F8F62, 111 + kind));

  // Broad blades out of one root: where each starts, how high it goes and how
  // far it leans.
  const tufts = [
    [(1, 7, -1.0), (3, 11, -1.5), (6, 15, 0.5), (9, 12, 1.0), (12, 8, 1.0)],
    [(1, 10, -1.0), (4, 14, -1.0), (7, 10, 0.5), (9, 15, 1.5), (12, 9, 1.0)],
    [(1, 9, -1.0), (3, 13, 0.5), (6, 9, -0.5), (8, 14, 1.0), (12, 11, 1.0)],
  ];
  kinds("tuft of grass", (kind) {
    return (x, y) {
      final up = 15 - y;
      // The one in front is the last.
      for (final (index, (at, high, leans))
          in tufts[kind].indexed.toList().reversed) {
        if (up >= high) continue;
        final part = up / high;
        final from = (at + leans * part * part).round();
        final wide = part > 0.82 ? 1 : (part > 0.45 ? 2 : 3);
        if (x < from || x >= from + wide) continue;
        final own = index.isEven ? 0.0 : -0.8;
        return _tone(_grass, own - 1.8 + part * 2.8);
      }
      return _clear;
    };
  });

  void drawn(String name, List<String> rows, Map<String, int> colors) =>
      block(name, (x, y) => rows[y][x] == "." ? _clear : colors[rows[y][x]]!);
  const leaf = {"s": 0x4C9A3C, "S": 0x6CBB4C, "d": 0x3B7F36};
  drawn(
    "poppy",
    const [
      ".....rRRr.......",
      "....rRRRRr......",
      "...rRRRRRRr.....",
      "...rRRkkRRr.....",
      "...DrRkkRrD.....",
      "....DrrrrDd.....",
      "......DD........",
      ".......s........",
      ".......s...SS...",
      ".......s..SSs...",
      "..SS...s.Ss.....",
      "..sSS..sss......",
      "....sS.s........",
      ".....ssS........",
      ".......s........",
      ".......s........",
    ],
    const {...leaf, "R": 0xF2503F, "r": 0xDD3A35, "D": 0xB32A2E, "k": 0x3E2230},
  );
  drawn(
    "dandelion",
    const [
      "................",
      "................",
      ".....yYYy.......",
      "....yYYYYy......",
      "....YYooYY......",
      "....YYooYY......",
      "....yYYYYy......",
      ".....oyyo.......",
      ".......s........",
      ".......s........",
      "...S...s..SS....",
      "...SS..s.SSs....",
      "....sS.sSs......",
      ".....ssss.......",
      ".......s........",
      ".......s........",
    ],
    const {...leaf, "Y": 0xFFE158, "y": 0xFFC933, "o": 0xF29A26},
  );
  // Three next to each other: pixels 0 to 3, 5 to 10 and 11 to 15. The knots of
  // each part above another are somewhere else.
  const reed = [
    ".Lm...SLm....Lm.",
    ".Lm....Lms...Lm.",
    ".Lm....Lm.S..Lm.",
    ".lj....Lm....Lm.",
    ".Lm....Lm....Lm.",
    "SLm....Lm....lj.",
    ".Lm....lj..S.Lm.",
    ".Lm....Lm..sSLm.",
    ".Lm....Lm....Lm.",
    ".Lm....Lm....Lm.",
    ".LmS...Lm....Lm.",
    ".lj...sLm....Lm.",
    ".Lm..S.Lm....lj.",
    ".Lm....Lm....LmS",
    ".Lm....lj....Lm.",
    ".Lm....Lm....Lm.",
  ];
  for (final (kind, green) in const [0x4F9145, 0x6CAA48, 0x8ABF50].indexed) {
    sheet.paint(kind == 0 ? "reed" : "reed $kind", 16, 48, (x, y) {
      final letter = reed[(y + (y ~/ 16) * 5) % 16][x];
      // They stand close, so less light gets down between them.
      final deep = -2.2 * pow(y / 47, 1.4) + 0.4;
      return switch (letter) {
        "L" => _tone(green, deep + 0.5),
        "m" => _tone(green, deep - 1.2),
        "l" => _tone(green, deep + 1.6),
        "j" => _tone(green, deep - 2.2),
        "S" => _tone(green, deep),
        "s" => _tone(green, deep - 1.2),
        _ => _clear,
      };
    });
  }

  // Dark stripes that run down in waves.
  const waves = [0, 0, 1, 1, 1, 0, 0, -1, -1, 0, 0, 1, 1, 0, -1, -1];
  block("melon", (x, y) {
    final along = (x + waves[y] + 16) % 8;
    const steps = [-3.4, -3.8, -3.2, 0.0, 0.8, 1.4, 0.8, 0.0];
    return _tone(0x6FBF45, steps[along]);
  });
  block("melon top", (x, y) {
    final (dx, dy) = (x - 7.5, y - 7.5);
    if (dx.abs() < 1 && dy.abs() < 1) return 0x8A6A35;
    final way = (atan2(dy, dx) / (2 * pi) * 8 + 8.25) % 1;
    return _tone(0x6FBF45, way < 0.4 ? -3.2 : 0.6);
  });
}

/// The rails, with light steel on warm wood so nobody loses them on the gravel.
void _paintTrack(_Block block) {
  const wood = 0xB07A48;
  int steel(bool lit) => _tone(_iron, lit ? 1.4 : -1.2);
  int straight(int x, int y) {
    if (x == 2 || x == 12) return steel(true);
    if (x == 3 || x == 13) return steel(false);
    final down = y % 5;
    if (y == 15 || down > 2 || down == 0) return _clear;
    if (x == 0 || x == 15) return _tone(wood, -1);
    return _tone(wood, down == 1 ? 0.8 : -1.2);
  }

  block("rail", straight);
  block("rail across", (x, y) => straight(y, x));
  // From above to the right, around the corner between them.
  block("rail bend", (x, y) {
    final (dx, dy) = (15.5 - x, y + 0.5);
    final far = sqrt(dx * dx + dy * dy);
    for (final (at, lit) in const [(13.5, true), (12.5, false)]) {
      if ((far - at).abs() <= 0.5) return steel(lit);
    }
    for (final (at, lit) in const [(3.5, true), (2.5, false)]) {
      if ((far - at).abs() <= 0.5) return steel(lit);
    }
    final way = atan2(dy, dx) / (pi / 2) * 3;
    if (far > 15.6 || far < 1.6 || (way - 0.5) % 1 > 0.42) return _clear;
    return _tone(wood, (way - 0.5) % 1 < 0.22 ? 0.8 : -1.2);
  });
}
