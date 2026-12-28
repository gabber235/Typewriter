part of "../story.dart";

/// The one picture with the pixels of every box, and where each is in it.
class Pixels {
  Pixels._(this._image, this._places);

  static Future<Pixels> painted() async {
    final sheet = _PixelSheet();
    _paintBlocks(sheet);
    _paintThings(sheet);
    _paintCast(sheet);
    _paintOutside(sheet);
    _paintBelongings(sheet);
    _paintPeople(sheet);
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      sheet.bytes,
      _PixelSheet.side,
      _PixelSheet.high,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return Pixels._(await done.future, sheet.places);
  }

  final ui.Image _image;
  final Map<String, Rect> _places;

  late final Paint paint = Paint()
    ..shader = ImageShader(
      _image,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.none,
    );

  Rect operator [](String name) => _places[name]!;

  /// The drawing with that name, if there is one.
  Rect? maybe(String name) => _places[name];

  /// A box that looks the same on every side.
  Skin all(String name) => Skin(this[name]);

  /// An arm or a leg, which ends in what its lowest pixels are: a hand or a
  /// sole.
  Skin limb(String name) {
    final all = this[name];
    return Skin(
      all,
      bottom: Rect.fromLTRB(
        all.left,
        all.bottom - all.width,
        all.right,
        all.bottom,
      ),
    );
  }

  /// A box with a front, and what the sheet has for its other sides.
  Skin of(String name) => Skin(
    this["$name front"],
    back: _places["$name back"],
    left: _places["$name side"],
    top: _places["$name top"],
    bottom: _places["$name bottom"],
  );

  /// Draws one of the paintings by itself.
  void drawOn(Canvas canvas, String name, Rect to, {Paint? paint}) =>
      canvas.drawImageRect(_image, this[name], to, paint ?? Paint());

  void dispose() => _image.dispose();
}

/// What a pixel is where nothing is painted.
const _clear = -1;

/// The sheet while it is painted. It places the paintings in rows.
class _PixelSheet {
  static const side = 256;
  static const high = 512;

  final bytes = Uint8List(side * high * 4);
  final places = <String, Rect>{};
  int _x = 0;
  int _y = 0;
  int _row = 0;

  void paint(
    String name,
    int wide,
    int high,
    int Function(int x, int y) color,
  ) {
    if (_x + wide > side) {
      _x = 0;
      _y += _row;
      _row = 0;
    }
    assert(_y + high <= _PixelSheet.high, "The sheet is full at $name");
    for (var y = 0; y < high; y++) {
      for (var x = 0; x < wide; x++) {
        final value = color(x, y);
        if (value == _clear) continue;
        final at = ((_y + y) * side + _x + x) * 4;
        bytes[at] = value >> 16 & 0xFF;
        bytes[at + 1] = value >> 8 & 0xFF;
        bytes[at + 2] = value & 0xFF;
        bytes[at + 3] = 0xFF;
      }
    }
    places[name] = Rect.fromLTWH(
      _x.toDouble(),
      _y.toDouble(),
      wide.toDouble(),
      high.toDouble(),
    );
    _x += wide;
    _row = max(_row, high);
  }

  /// Paints what is drawn in [rows], with the color of each letter. A dot is
  /// nothing.
  void draw(String name, List<String> rows, Map<String, int> colors) => paint(
    name,
    rows.first.length,
    rows.length,
    (x, y) => switch (rows[y][x]) {
      "." => _clear,
      final letter => colors[letter]!,
    },
  );
}

/// The same number between 0 and 1 for the same place, and no pattern. The
/// numbers stay small enough to be exact in a browser as well.
double _dice(int x, int y, int seed) {
  var n = (x * 73856 + y * 193496 + seed * 83492 + 7919) & 0xFFFFF;
  n = ((n ^ (n >> 9)) * 1597463 + 12345) & 0xFFFFFFF;
  n = ((n ^ (n >> 13)) & 0xFFFFF) * 812731 & 0xFFFFFFF;
  return ((n ^ (n >> 12)) & 0xFFFF) / 0xFFFF;
}

/// Spots of [wide] by [high] pixels that go over into each other and fit at the
/// edges of a tile of 16.
double _spots(int x, int y, int wide, int high, int seed) {
  double at(int cx, int cy) =>
      _dice(cx % (16 ~/ wide), cy % (16 ~/ high), seed);
  final cx = x ~/ wide;
  final cy = y ~/ high;
  final fx = (x % wide + 0.5) / wide;
  final fy = (y % high + 0.5) / high;
  final top = at(cx, cy) * (1 - fx) + at(cx + 1, cy) * fx;
  final bottom = at(cx, cy + 1) * (1 - fx) + at(cx + 1, cy + 1) * fx;
  return top * (1 - fy) + bottom * fy;
}

int _shade(int color, double by) {
  int part(int shift) =>
      ((color >> shift & 0xFF) * by).round().clamp(0, 255) << shift;
  return part(16) | part(8) | part(0);
}

int _pick(List<int> colors, double at) =>
    colors[(at * colors.length).floor().clamp(0, colors.length - 1)];

/// Short strokes along the rows, which is what makes stone read as stone: few
/// tones close to each other, and here and there a darker or lighter stroke.
double _strokes(int x, int y, int seed) {
  final row = y * 5 % 16;
  final part = (x + row) % 16;
  return _dice(part ~/ (3 + (_dice(y, 0, seed) * 3).floor()), y, seed + 1);
}

int _stone(int x, int y) {
  final stroke = _strokes(x, y, 11);
  if (stroke < 0.1) return 0x717172;
  if (stroke > 0.9) return 0x8E8E8F;
  return _spots(x, y, 8, 2, 13) > 0.5 ? 0x848485 : 0x7C7C7D;
}

int _deepslate(int x, int y) {
  final stroke = _strokes(x, y, 21);
  if (stroke < 0.12) return 0x3C3C41;
  if (stroke > 0.88) return 0x5C5C62;
  return _spots(x, y, 8, 2, 23) > 0.5 ? 0x505055 : 0x48484D;
}

/// Hewn stones in two rows, the lower one half a stone further.
int Function(int x, int y) _bricks(
  int Function(int x, int y) stone, {
  required int seam,
  required double light,
}) => (x, y) {
  final inside = y % 8;
  final along = (x + (y < 8 ? 0 : 8)) % 16;
  if (inside == 7 || along == 15) return seam;
  final color = stone(x, y);
  if (inside == 0 || along == 0) return _shade(color, light);
  if (inside == 6 || along == 14) return _shade(color, 0.86);
  return color;
};

/// Four boards, each with its own joint and a grain along it.
int Function(int x, int y) _boards(List<int> tones, int seam, int seed) =>
    (x, y) {
      final board = y ~/ 4;
      if (y % 4 == 3) return seam;
      final joint = const [6, 14, 2, 10][board];
      if (x == joint) return seam;
      final grain = _dice(((x - joint) % 16) ~/ 4, y, seed);
      if (x == (joint + 1) % 16) return tones.last;
      return _pick(tones, grain);
    };

void _paintBlocks(_PixelSheet sheet) {
  void block(String name, int Function(int x, int y) color) =>
      sheet.paint(name, 16, 16, color);

  const oak = [0xA3834F, 0xAE8D57, 0xB8965E];
  const spruce = [0x694D2E, 0x745634, 0x7E5F3A];
  block("stone", _stone);
  block("deepslate", _deepslate);
  block("stone bricks", _bricks(_stone, seam: 0x545455, light: 1.16));
  block("deepslate bricks", _bricks(_deepslate, seam: 0x2B2B2F, light: 1.3));
  block("smooth deepslate", (x, y) {
    final edge = min(min(x, y), min(15 - x, 15 - y));
    if (edge == 0) return x + y < 16 ? 0x68686D : 0x2D2D31;
    return _spots(x, y, 4, 4, 31) > 0.5 ? 0x4B4B50 : 0x46464B;
  });
  block("gravel", (x, y) {
    // Pebbles of a few pixels, with a dark side below.
    final here = _spots(x, y, 2, 2, 43);
    final below = _spots(x, (y + 1) % 16, 2, 2, 43);
    if (here > 0.62 && below <= 0.62) return 0x5F5A58;
    if (here > 0.62) {
      return _dice(x ~/ 2, y ~/ 2, 44) > 0.5 ? 0x9A9593 : 0x8C827E;
    }
    return here < 0.3 ? 0x6E6866 : 0x7F7977;
  });
  block("dirt", (x, y) {
    final spot = _dice(x, y, 51);
    if (spot > 0.97) return 0x8A7A6B;
    if (spot < 0.05) return 0x654730;
    return _pick(const [
      0x76533A,
      0x845E42,
      0x91694A,
    ], _spots(x, y, 2, 2, 52) * 1.3 - 0.15);
  });
  block("oak planks", _boards(oak, 0x7A6038, 61));
  block("spruce planks", _boards(spruce, 0x4C371F, 62));
  int bark(int x, int y) {
    final line = _dice(x, y ~/ 5 + x % 3, 71);
    if (line < 0.3) return 0x33230F;
    return line > 0.75 ? 0x59401F : 0x442F17;
  }

  block("spruce log", bark);
  block("spruce log top", (x, y) {
    final edge = min(min(x, y), min(15 - x, 15 - y));
    if (edge == 0) return bark(x, y);
    return edge.isEven ? 0x6B4F2F : 0x7E5F3A;
  });
  block("barrel", (x, y) {
    if (y == 2 || y == 3 || y == 12 || y == 13) {
      return x % 4 == 1 && (y == 2 || y == 12) ? 0x9A9A9C : 0x68686B;
    }
    if (x % 4 == 3) return 0x4C371F;
    return _pick(spruce, _dice(x, y ~/ 4, 73));
  });
  block("barrel top", (x, y) {
    final edge = min(min(x, y), min(15 - x, 15 - y));
    if (edge == 0) return 0x4C371F;
    if (edge == 1) return 0x7E5F3A;
    if (edge == 2) return 0x3A2916;
    return y % 4 == 3 ? 0x4C371F : _pick(spruce, _dice(x ~/ 4, y, 74));
  });
  // Rough gems in the stone, each with a light and a dark side.
  const gems = [(3, 3), (10, 2), (6, 7), (12, 9), (3, 12), (9, 13)];
  block("emerald ore", (x, y) {
    for (final (gx, gy) in gems) {
      final dx = x - gx;
      final dy = y - gy;
      if (dx.abs() + dy.abs() > 1 + (gx % 2)) continue;
      if (dx + dy < 0) return 0x9DFABB;
      return dx + dy == 0 ? 0x2FCF6B : 0x127A3B;
    }
    return _stone(x, y);
  });
  int emerald(int x, int y) {
    final edge = min(min(x, y), min(15 - x, 15 - y));
    if (edge == 0) return x + y < 16 ? 0x7BF2A2 : 0x149447;
    if (edge == 3) return x + y < 16 ? 0x1FAE57 : 0x9DFABB;
    if (edge > 3) return x + y == 12 || x + y == 13 ? 0xD5FFE2 : 0x41E57F;
    return 0x2FCF6B;
  }

  block("emerald block", emerald);
  sheet
    ..paint("emerald blocks", 32, 32, (x, y) => emerald(x % 16, y % 16))
    // The gate: four by four blocks, with a frame around the emerald.
    ..paint("door", 64, 64, (x, y) {
      final edge = min(min(x, y), min(63 - x, 63 - y));
      if (edge < 2) return edge == 0 ? 0x242428 : 0x6E6E74;
      final inner = max((x - 31.5).abs(), (y - 31.5).abs());
      if (inner < 20) return inner > 18 ? 0x75757B : 0x2B2B2F;
      final block = min(min(x % 16, y % 16), 15 - max(x % 16, y % 16));
      if (block == 0) return x % 16 + y % 16 < 16 ? 0x606066 : 0x2B2B2F;
      // A chiseled square in every block.
      if (block == 4) return x % 16 + y % 16 < 16 ? 0x303035 : 0x68686E;
      return _deepslate(x % 16, y % 16);
    });
  // The tracks lie flat, with what is under them between the sleepers.
  int metal(int from) => from == 0 ? 0xB4B2AE : 0x77746F;
  int sleeper(int x, int y) => _pick(spruce, _dice(x ~/ 3, y, 75));
  block("rail", (x, y) {
    if (x == 2 || x == 3) return metal(x - 2);
    if (x == 12 || x == 13) return metal(x - 12);
    return x > 0 && x < 15 && y % 4 < 2 ? sleeper(x, y) : _clear;
  });
  block("rail across", (x, y) {
    if (y == 2 || y == 3) return metal(y - 2);
    if (y == 12 || y == 13) return metal(y - 12);
    return y > 0 && y < 15 && x % 4 < 2 ? sleeper(y, x) : _clear;
  });
  // A bend from above to the right.
  block("rail bend", (x, y) {
    final far = sqrt(pow(15.5 - x, 2) + pow(y + 0.5, 2)).round();
    if (far == 13 || far == 12) return metal(13 - far);
    if (far == 3 || far == 2) return metal(3 - far);
    final turn = atan2(y + 0.5, 15.5 - x) / (pi / 2);
    return far > 1 && far < 15 && (turn * 4 + 0.25) % 1 < 0.48
        ? sleeper(x, y)
        : _clear;
  });
}

void _paintThings(_PixelSheet sheet) {
  sheet
    ..paint("white", 4, 4, (_, _) => 0xFFFFFF)
    ..paint("cart", 20, 16, (x, y) {
      if (y == 0) return 0xA9A9AC;
      if (y == 9 || x == 0 || x == 19) return 0x4B4B4F;
      if (y == 1 || x == 1) return 0x8B8B8F;
      if (y == 8 || x == 18) return 0x606064;
      return _dice(x ~/ 3, y ~/ 2, 81) > 0.5 ? 0x747478 : 0x6D6D71;
    })
    ..paint(
      "cart top",
      20,
      20,
      (x, y) => _dice(x, y, 82) > 0.8 ? 0x55555A : 0x5E5E63,
    )
    ..draw(
      "lantern",
      const [
        "oddddo",
        "dllyyd",
        "dlwwyd",
        "dywwyd",
        "dyyyod",
        "dooood",
        "dddddd",
      ],
      const {
        "d": 0x3D4350,
        "o": 0xD9772B,
        "y": 0xF7B345,
        "l": 0xFFD97A,
        "w": 0xFFF6CF,
      },
    )
    ..paint("lantern top", 6, 6, (x, y) {
      final edge = min(min(x, y), min(5 - x, 5 - y));
      return edge == 0 ? 0x4D5463 : 0x3D4350;
    })
    ..paint("lamp", 4, 4, (x, y) => x + y < 2 ? 0xFFFFFF : 0xFFF0B0)
    // A pickaxe as an item is: one flat drawing, a pixel thick.
    ..draw(
      "pickaxe",
      const [
        "................",
        ".....aaaaa......",
        "....abbbbcaa....",
        ".....aaaabbca...",
        "........ahcbba..",
        "........hkhabba.",
        ".......hkw.abba.",
        "......hkw...aba.",
        ".....hkw....aba.",
        "....hkw.....aba.",
        "...hkw.......a..",
        "..hkw...........",
        ".hkw............",
        ".kw.............",
        "................",
        "................",
      ],
      const {
        "a": 0x55585E,
        "b": 0xD3D6DA,
        "c": 0xF4F6F8,
        "h": 0x9A7443,
        "k": 0x7A5831,
        "w": 0x4C3519,
      },
    )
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

/// Cloth, skin or hair: one color with a few pixels that are a bit darker or
/// lighter.
int Function(int x, int y) _cloth(int color, int seed) => (x, y) {
  final worn = _dice(x, y, seed);
  return _shade(color, worn < 0.18 ? 0.92 : (worn > 0.86 ? 1.06 : 1));
};

void _paintCast(_PixelSheet sheet) {
  const skin = 0xD9A07A;
  const hair = 0x5B3724;
  final skinned = _cloth(skin, 91);
  final hairy = _cloth(hair, 92);

  /// A head of eight pixels: what is hair or skin on each of its sides.
  void head(
    String name,
    int Function(int x, int y) skin,
    int Function(int x, int y) hair, {
    required bool Function(int x, int y) front,
    required bool Function(int x, int y) side,
    bool bald = false,
  }) => sheet
    ..paint("$name front", 8, 8, (x, y) => (front(x, y) ? hair : skin)(x, y))
    ..paint("$name side", 8, 8, (x, y) => (side(x, y) ? hair : skin)(x + 8, y))
    ..paint("$name back", 8, 8, bald ? skin : hair)
    ..paint("$name top", 8, 8, bald ? skin : hair)
    ..paint("$name bottom", 8, 8, skin);

  /// An arm or a leg of four by twelve pixels, in colors from its top down.
  void limb(String name, List<(int, int Function(int x, int y))> parts) =>
      sheet.paint(name, 4, 12, (x, y) {
        for (final (until, color) in parts) {
          if (y < until) return color(x, y);
        }
        return parts.last.$2(x, y);
      });

  // The player: a miner in an orange shirt with braces, and a yellow helmet.
  head(
    "player",
    skinned,
    hairy,
    front: (x, y) => y < 2 || (y == 2 && (x < 2 || x > 5)),
    // The side goes from the back to the front.
    side: (x, y) => y < 3 || (x < 4 && y < 6) || (x == 4 && y < 5),
  );
  final shirt = _cloth(0xD9622B, 93);
  final denim = _cloth(0x3F4E7E, 94);
  final boot = _cloth(0x4A3324, 95);
  sheet
    ..paint("player body front", 8, 12, (x, y) {
      if (y > 9) return y == 10 ? 0x3A2718 : denim(x, y);
      if (x == 1 || x == 6) return y == 6 ? 0xE8C04A : denim(x, y);
      if (y == 0 && (x == 3 || x == 4)) return skinned(x, y);
      return shirt(x, y);
    })
    ..paint("player body back", 8, 12, (x, y) {
      if (y > 9) return y == 10 ? 0x3A2718 : denim(x, y);
      return x == 2 || x == 5 ? denim(x, y) : shirt(x, y);
    })
    ..paint(
      "player body side",
      4,
      12,
      (x, y) => y > 9 ? (y == 10 ? 0x3A2718 : denim(x, y)) : shirt(x, y),
    )
    ..paint("player body top", 8, 4, shirt);
  limb("player arm", [(6, shirt), (7, _cloth(0xB24A1D, 96)), (12, skinned)]);
  limb("player leg", [(8, denim), (12, boot)]);
  final yellow = _cloth(0xE9B52C, 97);
  sheet
    ..paint("helmet", 10, 10, (x, y) => y == 4 ? 0xB98516 : yellow(x, y))
    ..paint(
      "helmet top",
      10,
      10,
      (x, y) => x == 4 || x == 5 ? 0xF6CF5B : yellow(x, y),
    );

  // Both zombies share their skin.
  const green = 0x6FA65B;
  final undead = _cloth(green, 98);
  int patchy(int x, int y) =>
      _spots(x, y, 4, 4, 99) > 0.64 ? _shade(green, 0.88) : undead(x, y);
  head(
    "pip",
    undead,
    undead,
    front: (_, _) => false,
    side: (_, _) => false,
    bald: true,
  );
  final locks = _cloth(0x4A3355, 100);
  head(
    "mum",
    undead,
    locks,
    front: (x, y) => y < 2 || (y < 6 && (x == 0 || x == 7)),
    side: (x, y) => y < 2 || x < 5 || (x == 5 && y < 5),
  );
  int stripes(int x, int y) =>
      y % 4 < 2 ? _cloth(0xE4DCCB, 101)(x, y) : _cloth(0xC24B3C, 102)(x, y);
  final shorts = _cloth(0x3D5A96, 103);
  final bag = _cloth(0xE0A02F, 104);
  sheet
    ..paint("stripes", 4, 6, stripes)
    ..paint("green", 8, 12, patchy)
    ..paint("pip arm", 2, 6, (x, y) => (y < 2 ? stripes : patchy)(x, y))
    ..paint("pip leg", 2, 6, (x, y) => (y < 3 ? shorts : patchy)(x, y))
    ..paint("bag", 4, 4, (x, y) => y == 1 ? 0x9C6A18 : bag(x, y))
    ..paint("tuft", 2, 2, _cloth(0xB4571F, 105));
  final dress = _cloth(0xA84C7C, 106);
  final apron = _cloth(0xD9D2C6, 107);
  sheet
    ..paint("mum body front", 8, 12, (x, y) {
      // Pearls, and an apron with a pocket.
      if (y == 0 && x.isOdd) return 0xF4F0E4;
      if (y < 4 || x == 0 || x == 7) return dress(x, y);
      if (y == 4) return 0xB9B0A2;
      return y == 8 && x > 1 && x < 6 ? 0xB9B0A2 : apron(x, y);
    })
    ..paint("mum body back", 8, 12, (x, y) => y == 5 ? 0xD9D2C6 : dress(x, y))
    ..paint("mum body side", 4, 12, (x, y) => y == 5 ? 0xD9D2C6 : dress(x, y))
    ..paint("mum body top", 8, 4, dress)
    ..paint("bun", 4, 4, locks);
  limb("mum arm", [(5, dress), (12, patchy)]);
  limb("mum leg", [(6, dress), (12, patchy)]);

  // The chicken, which is as ordinary as it can be.
  final down = _cloth(0xF2F2F2, 108);
  sheet
    ..paint("chicken", 8, 8, down)
    ..paint("wing", 6, 6, (x, y) => y == 3 ? 0xCFCFD4 : down(x, y))
    ..paint("beak", 4, 2, (x, y) => y == 0 ? 0xE9A93A : 0xC98622)
    ..paint("wattle", 2, 2, _cloth(0xC42B22, 109))
    ..paint("claw", 3, 5, _cloth(0xD99A2F, 110))
    // What faces are made of: a single pixel of each.
    ..paint("eye white", 4, 4, (_, _) => 0xF2F2F2)
    ..paint("eye dark", 4, 4, (_, _) => 0x241C1A)
    ..paint("eye blue", 4, 4, (_, _) => 0x3A5BA8)
    ..paint("eye pale", 4, 4, (_, _) => 0xF1F3DC)
    ..paint("brow", 4, 4, (_, _) => 0x3E2517)
    ..paint("brow green", 4, 4, (_, _) => 0x2C4A26)
    ..paint("mouth", 4, 4, (_, _) => 0x5A2A22)
    ..paint("mouth green", 4, 4, (_, _) => 0x233A1F);
}
