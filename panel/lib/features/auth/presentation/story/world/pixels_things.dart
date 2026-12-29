part of "../story.dart";

/// How many drawings of the flame in a lantern there are.
const _flames = 3;

const _linen = 0xF6F1E4;
const _blanket = 0xDE3B38;
const _straw = 0xF2CE6B;
const _gold = 0xFFCB3D;
const _leather = 0x7A4B2C;

/// What people carry, wear and leave about.
void _paintThings(_PixelSheet sheet) {
  // The flame leans a little to one side and to the other.
  const flames = [
    ["#++++=", "#yyyy=", "#ywyy=", "#wwwy=", "#wwwo=", "#oooo=", "======"],
    ["#++++=", "#yyyy=", "#yywy=", "#ywwy=", "#wwwy=", "#yooo=", "======"],
    ["#++++=", "#yywy=", "#yywy=", "#ywwo=", "#wwwy=", "#oooy=", "======"],
  ];
  final frame = {
    "#": _tone(_darkIron, 0.8),
    "=": _tone(_darkIron, -1),
    "+": _tone(_darkIron, 2.6),
  };
  for (final (flame, rows) in flames.indexed) {
    sheet.draw("lantern $flame", rows, {
      ...frame,
      "y": 0xFFC552,
      "w": 0xFFF4C4,
      "o": 0xFF9A3A,
    });
  }
  sheet
    ..paint("white", 4, 4, (_, _) => 0xFFFFFF)
    // Iron, with wood let into it and a bolt in every corner.
    ..paint("cart", 20, 16, (x, y) {
      final edge = min(x, 19 - x);
      if (y == 0) return _tone(_iron, 1.5);
      if (y == 1) return _tone(_iron, -1.2);
      if (y == 2 && edge == 1 || y == 7 && edge == 1) return _tone(_iron, 1);
      if (y > 7) return _tone(_darkIron, y == 8 ? 1.6 : -0.6);
      if (edge < 3) return _tone(_darkIron, edge == 0 ? 1.8 : 0.4);
      if (y == 2 || edge == 3) return _tone(_spruce, -2.4);
      final along = (x - 4) % 4;
      return _tone(_spruce, along == 3 ? -1.4 : (along == 0 ? 1.6 : 0.8));
    })
    ..paint("cart top", 20, 20, (x, y) {
      final board = y % 5;
      return _tone(_spruce, board == 4 ? -2 : (board == 0 ? 1 : 0.2));
    })
    ..paint("cart rim", 20, 20, (x, y) => _tone(_iron, (x + y).isOdd ? 0.4 : 0))
    ..paint(
      "lantern top",
      6,
      6,
      (x, y) => _tone(_darkIron, x == 0 || y == 0 ? 2.6 : 0.8),
    )
    ..paint("lamp", 4, 4, (x, y) => x + y < 2 ? 0xFFFFFF : 0xFFF0B0)
    // From the lower left to the upper right, with its head across that.
    ..paint("pickaxe", 16, 16, (x, y) {
      final up = x + 15 - y;
      final off = x - (15 - y);
      final bow = 23.5 - off * off * 0.055;
      if (off.abs() < 12 && (up - bow).abs() <= 2.1) {
        final end = off.abs() > 8;
        if (up - bow > 0.6) return _tone(_iron, end ? 1 : 2.4);
        if (up - bow < -1) return _tone(_iron, -3);
        return _tone(_iron, off > 0 ? -1.2 : (end ? -0.4 : 0.4));
      }
      if (off.abs() > 1 || up < 2 || up > 23) return _clear;
      if (up < 7) return _tone(_leather, off < 0 ? 0.6 : -1);
      return _tone(0xB5804C, off < 0 ? 1.2 : (off > 0 ? -1.8 : 0));
    })
    ..draw(
      "heart",
      const [".rr.rr.", "rwrrrrd", "rrrrrrd", ".rrrrd.", "..rrd..", "...d..."],
      const {"r": 0xF0423C, "w": 0xFFC2BA, "d": 0xB3232C},
    )
    // A broad feather with its tip down, which hides all behind its middle.
    ..paint("plume", 12, 18, (x, y) {
      const halves = [1, 3, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 5, 4, 3, 1];
      final off = x < 6 ? 5 - x : x - 6;
      if (off >= halves[y]) return _clear;
      final below = y == 17 ? 0 : halves[y + 1];
      if (off == halves[y] - 1 || off >= below) {
        return y > 9 ? 0xB9BFCB : 0xD3D7DF;
      }
      if (x == 5) return 0xDADDE4;
      return (y + off) % 4 == 0 ? 0xEBEDF1 : 0xFAFAFB;
    });
}

/// What people bring along outside.
void _paintBelongings(_PixelSheet sheet) {
  /// A quilt: large squares, each a little rounder than the last.
  int quilt(int x, int y) {
    if (x % 8 == 7 || y % 8 == 7) return _tone(_blanket, -1.3);
    final fold = x % 8 == 0 || y % 8 == 0;
    return _tone(_blanket, fold ? 0.9 : ((x ~/ 8 + y ~/ 8).isEven ? 0 : -0.4));
  }

  int pillow(int x, int y, int wide, int high) {
    final edge = min(min(x, y), min(wide - 1 - x, high - 1 - y));
    if (edge == 0) return _tone(_linen, -1.1);
    return _tone(_linen, x + y < 7 ? 0.8 : (x > wide - 4 ? -0.4 : 0));
  }

  int frame(int x, int y) => _tone(_oak, y == 0 ? 0.6 : -1.2);

  /// The lower edge of a bed is its frame, two pixels high.
  _Paint bedded(_Paint cloth) =>
      (x, y) => y > 3 ? frame(x, y - 4) : cloth(x, y);

  // The front of a chest: boards between bands of iron.
  int planked(int x, int y, int high) {
    if (x == 0 || x == 13) return _tone(_darkIron, x == 0 ? 1.4 : -0.4);
    if (x == 1 || x == 12) return _tone(_darkIron, 0.4);
    if (y == 0) return _tone(_spruce, 2.2);
    if (y == high - 1) return _tone(_spruce, -2);
    return _tone(_spruce, (x - 2) % 5 == 4 ? -1.2 : (y == 1 ? 1.2 : 0.7));
  }

  _Paint chest(int high) =>
      (x, y) => planked(x, y, high);
  sheet
    ..paint("bed top", 16, 32, (x, y) {
      if (y < 9) return pillow(x, y, 16, 9);
      if (y < 12) return _tone(_linen, y == 11 ? -1.4 : 0);
      return quilt(x, y - 12);
    })
    // From the pillow to the feet.
    ..paint(
      "bed side",
      32,
      6,
      bedded((x, y) {
        if (x < 9) return pillow(x, y, 9, 4);
        return x < 12 ? _tone(_linen, x == 11 ? -1.4 : 0) : quilt(x - 12, y);
      }),
    )
    ..paint("bed end", 16, 6, bedded(quilt))
    ..paint(
      "blanket",
      26,
      18,
      (x, y) => x < 3 ? _tone(_linen, x == 2 ? -1.4 : 0) : quilt(x - 3, y),
    )
    ..paint("chest", 14, 10, chest(10))
    ..paint("chest side", 14, 10, chest(10))
    ..paint("chest lid", 14, 5, chest(5))
    ..paint("chest lid side", 14, 5, chest(5))
    ..paint("chest top", 14, 14, chest(14))
    ..paint("chest inside", 14, 14, (x, y) {
      final edge = min(min(x, y), min(13 - x, 13 - y));
      return _tone(_spruce, edge < 1 ? 0.6 : -3.2);
    })
    ..paint("latch", 4, 4, (x, y) => _tone(_gold, x + y < 2 ? 1.6 : -0.8))
    ..draw(
      "bed icon",
      const [
        "................",
        "................",
        "................",
        "................",
        ".oo.............",
        ".oWWWW..........",
        ".oWWWWWrrrrrrrr.",
        ".oWWWWwRRRRRRRR.",
        ".owwwwwRRRRRRRR.",
        ".oddddwddddddddo",
        ".oooooooooooooOO",
        ".OOOOOOOOOOOOOOO",
        ".oO..........oO.",
        ".oO..........oO.",
        "................",
        "................",
      ],
      {
        "o": _tone(_oak, 0.4),
        "O": _tone(_oak, -1.6),
        "W": _linen,
        "w": _tone(_linen, -1.2),
        "r": _tone(_blanket, 1.6),
        "R": _blanket,
        "d": _tone(_blanket, -1.6),
      },
    )
    // Sponge with jam between it, under cream that runs down.
    ..draw(
      "cake",
      const [
        "WWWWWWWWWWWWWW",
        "WWWWWWWWWWWWWW",
        "WwWWwWWWWwWWWw",
        "swWWswWWwsWWws",
        "SswwSswwsSswsS",
        "jjjjjjjjjjjjjj",
        "SSSSSSSSSSSSSS",
        "ssssssssssssss",
      ],
      const {
        "W": 0xFFFBF0,
        "w": 0xEFE0CF,
        "S": 0xE9B26A,
        "s": 0xCF9048,
        "j": 0xE24A55,
      },
    )
    ..draw(
      "cake top",
      const [
        "wWWWWWWWWWWWWw",
        "WWWWWWWWWWWWWW",
        "WWRRWWWWWWRRWW",
        "WWRrWWWWWWRrWW",
        "WWWwWWWWWWWwWW",
        "WWWWWWRRWWWWWW",
        "WWWWWRRRrWWWWW",
        "WWWWWRRRrWWWWW",
        "WWWWWWrrwWWWWW",
        "WWWWWWWwWWWWWW",
        "WWRRWWWWWWRRWW",
        "WWRrWWWWWWRrWW",
        "WWWwWWWWWWWwWW",
        "wWWWWWWWWWWWWw",
      ],
      const {"W": 0xFFFBF0, "w": 0xEFE0CF, "R": 0xF0484C, "r": 0xC42F3C},
    )
    // Plaited: every other strand lies on top.
    ..paint("straw", 16, 16, (x, y) {
      final over = ((x ~/ 2) + y).isEven;
      return _tone(_straw, over ? 0.7 : (x.isOdd ? -1.3 : -0.4));
    })
    ..paint("straw band", 9, 9, (x, y) => _tone(_blanket, y == 0 ? 0.6 : -0.6))
    // A bucket: narrow rings around smooth iron, with light on its left.
    ..paint("bucket", 7, 8, (x, y) {
      if (y == 0) return _tone(_iron, 2);
      final round = const [-0.8, 0.8, 1.6, 0.2, -0.4, -1.2, -2.2][x];
      return _tone(_iron, round - (y == 2 || y == 6 ? 1.6 : 0));
    })
    ..paint("bucket top", 7, 7, (x, y) {
      final edge = min(min(x, y), min(6 - x, 6 - y));
      if (edge == 0) return _tone(_iron, x == 0 || y == 0 ? 2 : -0.4);
      return _tone(_water, edge == 1 && y == 1 ? -1.6 : (x + y == 6 ? 1.6 : 0));
    })
    ..paint("bobber", 4, 4, (x, y) => y < 2 ? 0xF0403A : 0xFBF8F0)
    ..paint("mote", 4, 4, (x, y) => 0xC86BF2)
    ..paint("smoke", 4, 4, (x, y) => 0x5C5C68)
    ..paint("snow", 4, 4, (_, _) => 0xFBFDFF)
    ..paint("flame", 4, 4, (x, y) => (x + y).isEven ? 0xFFC04A : 0xFF7F2C)
    ..paint(
      "snow patch",
      8,
      8,
      (x, y) => _tone(0xF7FBFF, y == 7 || (x * 3 + y) % 11 == 0 ? -0.6 : 0),
    )
    ..paint("spray", 4, 4, (_, _) => 0xD8F1FF)
    ..paint("cork", 2, 6, (x, y) => _tone(_leather, y.isEven ? 0.6 : -0.8))
    ..paint("cane", 2, 10, (x, y) {
      if (y % 5 == 4) return _tone(0xC08A48, -2.4);
      return _tone(0xC08A48, (x == 0 ? 1.0 : -0.4) + (y % 5 == 0 ? 0.8 : 0));
    })
    ..paint("reel", 4, 4, (x, y) => _tone(_iron, x + y < 3 ? 1 : -1.2))
    ..paint("crank", 4, 4, (_, _) => _darkIron)
    ..paint("hook", 4, 4, (x, y) => _tone(_iron, x + y < 3 ? 1.6 : -0.8))
    ..paint("cord", 1, 16, (_, _) => 0x9A9184)
    ..paint("snowball", 14, 14, (x, y) {
      final (dx, dy) = (x - 6.5, y - 6.5);
      if (dx * dx + dy * dy > 47) return _clear;
      final shade = dx + dy;
      return _tone(0xF7FBFF, shade > 6 ? -2 : (shade > 1.5 ? -0.8 : 0));
    })
    ..draw(
      "diamond",
      const [
        ".oWWbb..",
        "oWWbbbd.",
        "bbbbbddd",
        ".cbbbdd.",
        "..cbdd..",
        "...cd...",
        "........",
      ],
      const {
        "W": 0xF2FFFF,
        "o": 0xC4FBFA,
        "b": 0x6FEAE8,
        "c": 0x4CCFD8,
        "d": 0x2FA6BE,
      },
    );
}
