part of "../story.dart";

/// Everybody who is not a person, and what faces are made of.
void _paintCreatures(_PixelSheet sheet) {
  // The chicken, which is as ordinary as it can be.
  const feather = 0xFBFAF6;
  sheet
    ..paint(
      "chicken",
      8,
      8,
      _shaded(feather, const [
        "++++++++",
        "........",
        "..,,....",
        "......,,",
        ",,......",
        "........",
        ",,-,,-,,",
        "--------",
      ]),
    )
    ..paint(
      "chicken head",
      4,
      6,
      _shaded(feather, const ["++++", "....", "....", "....", "...-", "----"]),
    )
    ..paint(
      "wing",
      6,
      6,
      _shaded(feather, const [
        "......",
        "-.....",
        "--..--",
        "==--==",
        "......",
        "......",
      ]),
    )
    ..paint("beak", 4, 2, (x, y) => y == 0 ? 0xFFB83E : 0xE8892B)
    ..paint("wattle", 2, 2, (x, y) => y == 0 ? 0xEE4A40 : 0xC4302F)
    ..paint("claw", 3, 5, (x, y) => y > 3 ? 0xE8892B : 0xFFB03A)
    // What faces are made of: a single pixel of each.
    ..paint("eye white", 4, 4, (_, _) => 0xFFFFFF)
    ..paint("eye dark", 4, 4, (_, _) => 0x2A1E22)
    ..paint("eye pale", 4, 4, (_, _) => 0xFBFBDC)
    ..paint("brow", 4, 4, (_, _) => 0x4A2C1C)
    ..paint("brow green", 4, 4, (_, _) => 0x2F5230)
    ..paint("mouth", 4, 4, (_, _) => 0x7A2E2C)
    ..paint("mouth green", 4, 4, (_, _) => 0x27401F);

  // Loom, tall and thin and as dark as the night. Soft violet light runs down
  // his edges, or nobody would see how he bends.
  const night = 0x2B2440;
  final dark = _shaded(night, const [
    "++++++++",
    "+......-",
    "+..--..-",
    "+......-",
    "+......-",
    "+.-....-",
    "+....-.-",
    "+......-",
    "+..--..-",
    "+......-",
    "+......-",
    "--------",
  ]);
  _paintIris(sheet, "loom", 0xFFF2FF, dark: 0xFFC8FF);
  sheet
    ..paint("loom", 8, 12, dark)
    ..paint("loom portrait", 8, 8, (x, y) {
      if (y < 3 || y > 4 || x == 0 || x == 3 || x == 4 || x == 7) {
        return y == 6 && (x == 3 || x == 4) ? 0x8E4DB8 : dark(x, y);
      }
      return x == 2 || x == 5 ? 0xFFF2FF : 0xDC6BFF;
    })
    ..paint("loom limb", 2, 30, (x, y) {
      final joint = y == 13 || y == 14;
      return _tone(night, (x == 0 ? 1.2 : -0.4) + (joint ? 0.8 : 0));
    })
    ..paint("loom inside", 8, 8, (_, _) => 0x7A35B4)
    ..paint("eye violet", 4, 4, (_, _) => 0xDC6BFF)
    ..paint("mouth violet", 4, 4, (_, _) => 0x9A58C8);

  // A carved pumpkin, which goes over a head. It is lit from within.
  const rind = 0xF08A2C;
  int ribs(int x, int y) {
    if (y == 0) return _tone(rind, 1);
    if (y == 15) return _tone(rind, -2);
    return _tone(rind, const [0.6, 0.0, -0.4, -1.8][x % 4]);
  }

  const carved = [
    "................",
    "................",
    "................",
    "...#........#...",
    "..###......###..",
    "..####....####..",
    "..####....####..",
    "................",
    ".......##.......",
    "................",
    ".##..........##.",
    ".####.####.####.",
    "..############..",
    "...###.###.##...",
    ".....######.....",
    "................",
  ];
  sheet
    ..paint("mask front", 16, 16, (x, y) {
      if (carved[y][x] == "#") {
        // The cut is thick: its lower edge catches the light.
        return carved[y + 1][x] == "." ? 0xFFD35A : 0x7A2F12;
      }
      return ribs(x, y);
    })
    ..paint("mask side", 16, 16, ribs)
    ..paint("mask top", 16, 16, (x, y) {
      final (dx, dy) = (x - 7.5, y - 7.5);
      if (dx.abs() < 2 && dy.abs() < 2) return x + y < 15 ? 0x7FA646 : 0x557A30;
      final way = (atan2(dy, dx) / (2 * pi) * 8 + 8.12) % 1;
      return _tone(rind, way < 0.25 ? -1.8 : 0.5);
    });

  // What flies at night to who does not sleep.
  const wings = [
    "+...=...",
    "+...=...",
    "+..-=...",
    "+..-=...",
    "....=+..",
    "....=+..",
    ".-..=...",
    ".-..=...",
  ];
  sheet
    ..paint("dusk", 16, 16, _shaded(0x5A72C4, wings))
    ..paint("dusk pale", 16, 16, _shaded(0x93A8E4, wings))
    ..paint("eye green", 4, 4, (_, _) => 0xA8FF66);
}

/// The two pixels of an eye that look at something: the dark of it, and below
/// that its own [color].
void _paintIris(
  _PixelSheet sheet,
  String name,
  int color, {
  int dark = 0x2A1E22,
}) => sheet.paint("$name iris", 1, 2, (_, y) => y == 0 ? dark : color);
