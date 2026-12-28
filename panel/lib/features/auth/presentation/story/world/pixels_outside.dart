part of "../story.dart";

/// What grows and lies about under the sky.
void _paintOutside(_PixelSheet sheet) {
  void block(String name, int Function(int x, int y) color) =>
      sheet.paint(name, 16, 16, color);

  int grass(int x, int y) => _pick(const [
    0x5F8F3E,
    0x6A9C45,
    0x74A74C,
    0x7FB255,
  ], _dice(x, y, 301) * 0.62 + _spots(x, y, 4, 4, 302) * 0.45 - 0.04);
  int earth(int x, int y) => _pick(const [
    0x76533A,
    0x845E42,
    0x91694A,
  ], _spots(x, y, 2, 2, 52) * 1.3 - 0.15);

  block("grass top", grass);
  block(
    "grass",
    // It hangs over the edge, further in one place than in the next.
    (x, y) => y < 2 + (_dice(x, 0, 303) * 2.6).floor()
        ? _shade(grass(x, y), y == 0 ? 1.04 : 0.94)
        : earth(x, y),
  );
  block(
    "sand",
    (x, y) => _pick(const [
      0xD6C594,
      0xDDCD9E,
      0xE4D6A9,
    ], _dice(x, y, 304) * 0.5 + _spots(x, y, 4, 4, 305) * 0.6 - 0.05),
  );
  int birch(int x, int y) {
    if (_dice(x ~/ 4, y, 306) > 0.86) return 0x3A3631;
    if (_dice(x ~/ 3, y, 307) > 0.8) return 0xC4C0B4;
    return _dice(x, y, 308) > 0.5 ? 0xDEDBD0 : 0xE7E4DA;
  }

  block("birch log", birch);
  block("birch log top", (x, y) {
    final edge = min(min(x, y), min(15 - x, 15 - y));
    if (edge == 0) return birch(x, y);
    return edge.isEven ? 0xB8A272 : 0xC9B584;
  });
  int Function(int x, int y) leaves(List<int> tones, int seed) => (x, y) {
    final here =
        _dice(x ~/ 2, y ~/ 2, seed) * 0.5 + _dice(x, y, seed + 1) * 0.5;
    return _pick(tones, (here - 0.12) * 1.3);
  };

  block(
    "birch leaves",
    leaves(const [0x47702F, 0x5A8A3C, 0x6C9F48, 0x80B257], 309),
  );
  block(
    "spruce leaves",
    leaves(const [0x25402A, 0x305236, 0x3B6342, 0x47744C], 311),
  );
  block("melon", (x, y) {
    final along = (x + (_dice(0, y ~/ 3, 313) * 2).floor()) % 8;
    if (along < 2) return _dice(x, y, 314) > 0.5 ? 0x4C7A25 : 0x558529;
    return _dice(x, y, 315) > 0.6 ? 0x8DB23C : 0x7DA334;
  });
  block("melon top", (x, y) {
    final far = max((x - 7.5).abs(), (y - 7.5).abs()).floor();
    if (far < 2) return 0xA9B95C;
    return far.isEven ? 0x5B8A2C : 0x86AB38;
  });
  // Two shelves with books of their own width and color.
  const books = [0xA63C32, 0x3E62A8, 0x4E8B47, 0xC29A3A, 0x7A4B95, 0xC4B79A];
  block("bookshelf", (x, y) {
    final inside = y % 8;
    if (inside == 0 || x == 0 || x == 15) return 0xB8965E;
    if (inside == 7) return 0x7A6038;
    final book = x ~/ 2 + (y ~/ 8) * 8;
    final high = 1 + (_dice(book, 1, 316) * 2.4).floor();
    if (inside < high) return 0x2E2314;
    final color = books[(_dice(book, 2, 317) * 5.99).floor()];
    if (inside == high + 1) return _shade(color, 1.35);
    return x.isEven ? color : _shade(color, 0.78);
  });
  block(
    "bookshelf top",
    _boards(const [0xA3834F, 0xAE8D57, 0xB8965E], 0x7A6038, 61),
  );
  int Function(int x, int y) wool(int color, int seed) =>
      (x, y) => _shade(
        color,
        (x + y) % 4 == 0 ? 0.9 : 0.96 + _dice(x, y, seed) * 0.1,
      );

  block("red wool", wool(0xB4302A, 318));
  block("white wool", wool(0xECEAE4, 319));

  // From one to the next the waves change, and the water does not go anywhere.
  for (var turn = 0; turn < _waters; turn++) {
    block("water $turn", (x, y) {
      double at(int seed) => _spots((x + y ~/ 3) % 16, y, 4, 2, seed);
      final wave = _mix(at(321), at(324), turn / (_waters - 1));
      if (wave > 0.74) return 0x6A9AE2;
      if (wave > 0.58) return 0x5488D9;
      return wave < 0.3 ? 0x4377CB : 0x4B80D3;
    });
  }
  block("water block", (x, y) {
    final wave = _spots(x, y, 2, 8, 322);
    if (wave > 0.7) return 0xA9CDF8;
    return wave > 0.45 ? 0x5E93E2 : 0x4379CC;
  });

  // What grows, on nothing.
  sheet
    ..paint("tuft of grass", 16, 16, (x, y) {
      final high = _dice(x, 0, 323) * 11;
      final bends = (x + (y < 9 ? 1 : 0)) % 16;
      if (bends % 3 == 2 || 15 - y > high) return _clear;
      return grass(bends, y);
    })
    ..draw("poppy", _flower, const {
      "s": 0x4F8A35,
      "r": 0xD8322A,
      "d": 0x9E1F1E,
      "k": 0x33150F,
    })
    ..draw("dandelion", _flower, const {
      "s": 0x4F8A35,
      "r": 0xFFD93B,
      "d": 0xE2A51E,
      "k": 0xF6B92A,
    })
    ..paint("reed", 16, 16, (x, y) {
      for (final (stalk, tone) in const [(3, 0), (8, 1), (12, 0)]) {
        final off = x - stalk;
        if (off == 0 || off == 1) {
          if ((y + stalk) % 6 == 0) return 0x5B7A35;
          return off == 0 ? 0xA6C765 : 0x7FA24A;
        }
        // A leaf that sticks out.
        if ((y + stalk * 3) % 11 == 0 && (off == 2 || off == 3)) {
          return tone == 0 ? 0x86AD4F : 0x94B95A;
        }
      }
      return _clear;
    });
}

/// A flower on its stem, in the middle of a block.
const _flower = [
  "................",
  "................",
  "................",
  "................",
  "................",
  "......rrrd......",
  ".....rrkrrd.....",
  ".....rkkkrd.....",
  "......rkrd......",
  ".......sd.......",
  ".......s........",
  ".......s.s......",
  ".....s.sss......",
  "......sss.......",
  ".......s........",
  ".......s........",
];

/// What people bring along outside.
void _paintBelongings(_PixelSheet sheet) {
  const oak = [0xA3834F, 0xAE8D57, 0xB8965E];
  sheet
    ..paint("bed top", 16, 32, (x, y) {
      if (y < 9) {
        final edge = x == 0 || x == 15 || y == 0 || y == 8;
        return edge ? 0xD5D3CC : 0xF1EFE8;
      }
      if (y < 12) return 0xE4DFD4;
      return _shade(
        0xB4302A,
        x == 0 || x == 15
            ? 0.84
            : (x + y) % 4 == 0
            ? 0.9
            : 1,
      );
    })
    // From the pillow to the feet.
    ..paint("bed side", 32, 6, (x, y) {
      if (y > 3) return _pick(oak, _dice(x ~/ 4, y, 331));
      return _shade(x < 12 ? 0xE4DFD4 : 0xB4302A, y == 3 ? 0.8 : 0.94);
    })
    ..paint("bed end", 16, 6, (x, y) {
      if (y > 3) return _pick(oak, _dice(x ~/ 4, y, 332));
      return _shade(0xB4302A, y == 3 ? 0.8 : 0.94);
    })
    ..paint(
      "blanket",
      26,
      18,
      (x, y) => _shade(
        x < 3 ? 0xE4DFD4 : 0xB4302A,
        (x + y) % 4 == 0 ? 0.9 : 0.97 + _dice(x, y, 339) * 0.08,
      ),
    )
    ..paint("chest", 14, 10, (x, y) {
      if (x == 0 || x == 13 || y == 9) return 0x4A3218;
      if (y == 0) return 0x5F4220;
      return _pick(const [0x8F6630, 0x9A7038, 0xA47A41], _dice(x ~/ 3, y, 333));
    })
    ..paint("chest lid", 14, 5, (x, y) {
      if (x == 0 || x == 13 || y == 0 || y == 4) return 0x4A3218;
      return _pick(const [0x8F6630, 0x9A7038, 0xA47A41], _dice(x ~/ 3, y, 334));
    })
    ..paint("chest top", 14, 14, (x, y) {
      final edge = min(min(x, y), min(13 - x, 13 - y));
      if (edge == 0) return 0x4A3218;
      return _pick(const [0x8F6630, 0x9A7038, 0xA47A41], _dice(x ~/ 3, y, 335));
    })
    ..paint("chest inside", 14, 14, (_, _) => 0x20150A)
    ..paint("latch", 4, 4, (x, y) => x + y < 3 ? 0xE2E3E6 : 0xA2A5AB)
    ..draw(
      "bed icon",
      const [
        "........",
        "........",
        "b.......",
        "bwwrrrrr",
        "bwwrrrrd",
        "bbbbbbbb",
        "b......b",
        "........",
      ],
      const {"b": 0x8F6630, "w": 0xF1EFE8, "r": 0xC23A32, "d": 0x8E2420},
    )
    ..paint("cake", 14, 8, (x, y) {
      // Icing that runs down over the sponge.
      if (y < 2 + (_dice(x ~/ 2, 0, 336) * 2.5).floor()) return 0xF6F1EA;
      return y > 5 ? 0x8A5630 : 0xB57A45;
    })
    ..paint("cake top", 14, 14, (x, y) {
      final berry = _dice(x ~/ 2, y ~/ 2, 337) > 0.84;
      return berry ? 0xD03A33 : 0xF6F1EA;
    })
    ..paint("straw", 16, 16, (x, y) {
      final weave = (x ~/ 2 + y ~/ 2).isEven;
      return _shade(weave ? 0xE3C766 : 0xD2B252, 0.95 + _dice(x, y, 338) * 0.1);
    })
    ..paint("straw band", 9, 9, (x, y) => 0xB03A30)
    ..paint("iron", 10, 10, (x, y) {
      if (y == 0) return 0xEDEEF0;
      return x == 0 || y > 7 ? 0x9FA2A8 : 0xC5C8CD;
    })
    ..paint("bobber", 4, 4, (x, y) => y < 2 ? 0xE03A30 : 0xF4F2EC)
    ..paint("mote", 4, 4, (x, y) => 0xC86BF2)
    ..paint("smoke", 4, 4, (x, y) => 0x55555C)
    ..paint("snow", 4, 4, (_, _) => 0xFBFDFF)
    ..paint("flame", 4, 4, (x, y) => (x + y).isEven ? 0xFFB13B : 0xFF7A24)
    ..paint(
      "snow patch",
      8,
      8,
      (x, y) => (x + y) % 5 == 0 ? 0xDCE9F4 : 0xFBFDFF,
    )
    ..paint("spray", 4, 4, (_, _) => 0xCDE6FF)
    ..paint("cork", 2, 6, (x, y) => (x + y) % 3 == 0 ? 0x4A3520 : 0x5E452A)
    ..paint("cane", 2, 10, (x, y) => y % 5 == 0 ? 0x7F5C32 : 0xB0874F)
    ..paint("reel", 4, 4, (x, y) => x == 0 || y == 0 ? 0xE3E5E8 : 0x9FA2A8)
    ..paint("crank", 4, 4, (_, _) => 0x3A3C42)
    ..paint("hook", 4, 4, (x, y) => x + y < 3 ? 0xEDEEF0 : 0xA8ABB2)
    ..paint("cord", 1, 16, (_, _) => 0x2A2A30)
    ..draw(
      "snowball",
      const [
        "..wwww..",
        ".wwwwws.",
        "wwwwwwss",
        "wwwwwwss",
        "wwwwwsss",
        "wwwwsssd",
        ".wsssdd.",
        "..sddd..",
      ],
      const {"w": 0xFCFEFF, "s": 0xD9E8F4, "d": 0xAEC6DA},
    )
    ..draw(
      "diamond",
      const [
        "...oooooo...",
        "..owwccco...",
        ".owwccccao..",
        "owwcccccaao.",
        "owccwccaaao.",
        ".occcwcaao..",
        "..occcaao...",
        "...occao....",
        "....oao.....",
        ".....o......",
      ],
      const {"o": 0x1D7F86, "w": 0xE9FFFE, "c": 0x6FF0E6, "a": 0x35C2BE},
    );
}
