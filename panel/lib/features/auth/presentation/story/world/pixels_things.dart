part of "../story.dart";

/// How many drawings of the flame in a lantern there are.
const _flames = 3;

/// What people carry, wear and leave about.
void _paintThings(_PixelSheet sheet) {
  final pictures = sheet.pictures;
  final cart = pictures["minecart"];
  final boards = cart.part(2, 2, 16, 8);
  final iron = cart.part(20, 2, 16, 8);
  final floor = cart.part(26, 14, 16, 12);
  final lantern = pictures["mcl_lanterns_lantern"];
  for (var flame = 0; flame < _flames; flame++) {
    sheet.paint(
      "lantern $flame",
      6,
      7,
      lantern.part(0, flame * 16 + 2, 6, 7).at,
    );
  }
  sheet
    ..paint("white", 4, 4, (_, _) => 0xFFFFFF)
    // Boards in a frame of iron, which goes around the rim and the corners.
    ..paint("cart", 20, 16, (x, y) {
      final edge = min(x, 19 - x);
      if (y == 0) return _shade(iron.at(x, 0), 2);
      if (y == 1 || y == 9 || edge < 2) return _shade(iron.at(x, y), 1.5);
      return boards.at(x - 2, y - 2);
    })
    ..paint("cart top", 20, 20, floor.at)
    ..paint("cart rim", 20, 20, (x, y) => _shade(iron.at(x, y), 1.8))
    ..paint("lantern top", 6, 6, lantern.part(0, 9, 6, 6).at)
    ..paint("lamp", 4, 4, (x, y) => x + y < 2 ? 0xFFFFFF : 0xFFF0B0)
    ..paint("pickaxe", 16, 16, pictures["iron_pickaxe"].at)
    ..draw(
      "heart",
      const [".rr.rr.", "rwrrrrd", "rrrrrrd", ".rrrrd.", "..rrd..", "...d..."],
      const {"r": 0xE8322E, "w": 0xFFB3AC, "d": 0x9C1A1C},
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
  final pictures = sheet.pictures;

  /// The beds of the pack are teal, and these are red.
  _Paint red(_Picture picture) => (x, y) {
    final own = picture.at(x, y);
    if (own == _clear || own >> 16 >= (own & 0xFF)) return own;
    return _shade(0xA82A28, pow(picture.grain(x, y), 0.8).toDouble());
  };
  final headTop = red(pictures["bed_head_top"]);
  final feetTop = red(pictures["bed_feet_top"]);
  final headSide = red(pictures["bed_head_side"]);
  final feetSide = red(pictures["bed_feet_side"]);
  final feetEnd = red(pictures["bed_feet_end"]);
  final linen = pictures["wool_colored_white"];
  final chest = pictures["chest"];
  final hay = pictures["hay_block_side"];
  final metal = pictures["gold_layer_1"].part(8, 0, 8, 8);
  final boards = pictures["planks_oak"];
  sheet
    ..paint(
      "bed top",
      16,
      32,
      (x, y) => y < 16 ? headTop(15 - y, x) : feetTop(31 - y, x),
    )
    // From the pillow to the feet.
    ..paint(
      "bed side",
      32,
      6,
      (x, y) => x < 16 ? headSide(15 - x, y + 7) : feetSide(31 - x, y + 7),
    )
    ..paint("bed end", 16, 6, (x, y) => feetEnd(x, y + 7))
    ..paint("blanket", 26, 18, (x, y) => x < 3 ? linen.at(x, y) : feetTop(x, y))
    ..paint("chest", 14, 10, chest.part(14, 33, 14, 10).at)
    ..paint("chest side", 14, 10, chest.part(0, 33, 14, 10).at)
    ..paint("chest lid", 14, 5, chest.part(14, 14, 14, 5).at)
    ..paint("chest lid side", 14, 5, chest.part(0, 14, 14, 5).at)
    ..paint("chest top", 14, 14, chest.part(14, 0, 14, 14).at)
    ..paint("chest inside", 14, 14, chest.part(14, 19, 14, 14).at)
    ..paint("latch", 4, 4, chest.part(1, 1, 2, 4).at)
    ..paint("bed icon", 16, 16, red(pictures["bed"]))
    ..paint("cake", 14, 8, pictures["cake_side"].part(1, 8, 14, 8).at)
    ..paint("cake top", 14, 14, pictures["cake_top"].part(1, 1, 14, 14).at)
    ..paint("straw", 16, 16, hay.toned(0xDDBE5C, depth: 0.8))
    ..paint("straw band", 9, 9, pictures["wool_colored_red"].at)
    // A bucket: narrow rings around smooth iron, with light on its left.
    ..paint("bucket", 7, 8, (x, y) {
      if (y == 0) return 0xE4E6EA;
      final round = const [0.86, 1.1, 1.16, 1.0, 0.94, 0.84, 0.7][x];
      final ring = y == 1 || y == 5 ? 0.72 : (y == 7 ? 0.8 : 1.0);
      return _shade(0xA9ADB5, round * ring);
    })
    ..paint("bucket top", 7, 7, (x, y) {
      final edge = min(min(x, y), min(6 - x, 6 - y));
      if (edge == 0) return x == 0 || y == 0 ? 0xE4E6EA : 0xB9BDC4;
      return pictures["water_still"].toned(0x4A82D8)(x, y);
    })
    ..paint("bobber", 4, 4, (x, y) => y < 2 ? 0xE03A30 : 0xF4F2EC)
    ..paint("mote", 4, 4, (x, y) => 0xC86BF2)
    ..paint("smoke", 4, 4, (x, y) => 0x55555C)
    ..paint("snow", 4, 4, (_, _) => 0xFBFDFF)
    ..paint("flame", 4, 4, (x, y) => (x + y).isEven ? 0xFFB13B : 0xFF7A24)
    ..paint("snow patch", 8, 8, pictures["snow"].at)
    ..paint("spray", 4, 4, (_, _) => 0xCDE6FF)
    ..paint("cork", 2, 6, boards.toned(0x5E452A))
    ..paint("cane", 2, 10, boards.toned(0xA67E48))
    ..paint("reel", 4, 4, metal.toned(0xBDC0C6))
    ..paint("crank", 4, 4, (_, _) => 0x3A3C42)
    ..paint("hook", 4, 4, (x, y) => x + y < 3 ? 0xEDEEF0 : 0xA8ABB2)
    ..paint("cord", 1, 16, (_, _) => 0x9A9184)
    ..paint("snowball", 14, 14, pictures["snowball"].part(1, 1, 14, 14).at)
    ..paint("diamond", 8, 7, pictures["diamond"].part(4, 6, 8, 7).at);
}
