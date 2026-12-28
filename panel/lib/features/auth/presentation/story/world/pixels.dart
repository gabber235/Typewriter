import "dart:ui" as ui;

import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Box;

/// The one picture with the pixels of every box, and where each is in it.
class Pixels {
  Pixels._(this._image, this._places);

  static Future<Pixels> painted() async {
    final sheet = _Sheet();
    _paintRock(sheet);
    _paintThings(sheet);
    _paintCast(sheet);
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      sheet.bytes,
      _Sheet.side,
      _Sheet.side,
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

  /// A box that looks the same on every side.
  Skin all(String name) => Skin(this[name]);

  /// A box with a face, and hair or cloth around it.
  Skin of(String name) => Skin(
    this["$name front"],
    back: _places["$name back"],
    left: _places["$name side"],
    top: _places["$name top"],
    bottom: _places["$name bottom"],
  );

  void dispose() => _image.dispose();
}

/// The sheet while it is painted. It places the paintings in rows.
class _Sheet {
  static const side = 256;

  final bytes = Uint8List(side * side * 4);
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
    assert(_y + high <= side, "The sheet is full at $name");
    for (var y = 0; y < high; y++) {
      for (var x = 0; x < wide; x++) {
        final value = color(x, y);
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
}

/// The same number between 0 and 1 for the same place, and no pattern. The
/// numbers stay small enough to be exact in a browser as well.
double _dice(int x, int y, int seed) {
  var n = (x * 73856 + y * 193496 + seed * 83492 + 7919) & 0xFFFFF;
  n = ((n ^ (n >> 9)) * 1597463 + 12345) & 0xFFFFFFF;
  n = ((n ^ (n >> 13)) & 0xFFFFF) * 812731 & 0xFFFFFFF;
  return ((n ^ (n >> 12)) & 0xFFFF) / 0xFFFF;
}

/// Spots of [size] pixels that go over into each other and fit at the edges of
/// a tile of 16.
double _spots(int x, int y, int size, int seed) {
  final cells = 16 ~/ size;
  double at(int cx, int cy) => _dice(cx % cells, cy % cells, seed);
  final cx = x ~/ size;
  final cy = y ~/ size;
  final fx = (x % size + 0.5) / size;
  final fy = (y % size + 0.5) / size;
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

void _paintRock(_Sheet sheet) {
  const rock = [0x7F749D, 0x897EA6, 0x9389AF, 0x9D93B7, 0xA89FC1];
  for (var kind = 0; kind < 4; kind++) {
    sheet.paint("rock $kind", 16, 16, (x, y) {
      final large = _spots(x, y, 8, kind * 7 + 1);
      final small = _spots(x, y, 4, kind * 7 + 2);
      final crack = _spots(x, y, 4, kind * 7 + 4);
      if ((crack - 0.5).abs() < 0.02) return 0x6A6188;
      return _pick(
        rock,
        large * 0.55 + small * 0.5 + _dice(x, y, kind) * 0.12 - 0.08,
      );
    });
  }
  const ground = [0x9A8998, 0xA4929F, 0xAD9BA5, 0xB6A4AC];
  for (var kind = 0; kind < 3; kind++) {
    sheet.paint("ground $kind", 16, 16, (x, y) {
      final stones = _spots(x, y, 4, kind * 5 + 40);
      final edge = _spots(x, y + 1, 4, kind * 5 + 40);
      if (stones > 0.56 && edge <= 0.56) return 0x8A7A8C;
      if (stones > 0.56) return 0xBFAEB4;
      return _pick(
        ground,
        _spots(x, y, 8, kind + 60) * 0.6 + _dice(x, y, kind + 9) * 0.4,
      );
    });
  }
  // Large hewn stones, two to a block, with a light upper edge.
  for (var kind = 0; kind < 2; kind++) {
    sheet.paint("brick $kind", 16, 16, (x, y) {
      final row = y ~/ 8;
      final shifted = (x + (row == 1 ? 8 : 0) + kind * 8) % 16;
      final inside = y % 8;
      if (inside == 7 || shifted == 15) return 0x57506F;
      if (inside == 0 || shifted == 0) return 0xD9D2E4;
      if (inside == 6) return 0x8F86A6;
      final moss = _spots(x, y, 4, kind + 80);
      if (moss > 0.74) return 0x74A99A;
      return _pick(const [
        0xA79EBB,
        0xB5ACC7,
        0xC1B9D0,
      ], _dice(x ~/ 2, y ~/ 2, kind + 70));
    });
  }
  const planks = [0x9A6B4A, 0xAE7B54, 0xBE8A5F];
  sheet
    ..paint("planks", 16, 16, (x, y) {
      if (y % 4 == 3) return 0x6B4636;
      if ((x + y ~/ 4 * 5) % 16 == 0) return 0x7A5140;
      return _pick(
        planks,
        _dice(x ~/ 4, y ~/ 4, 90) * 0.7 + _dice(x, y, 91) * 0.35,
      );
    })
    ..paint("log", 16, 16, (x, y) {
      final line = _dice(x, y ~/ 5, 95);
      if (x == 0 || x == 15) return 0x6B4636;
      return line > 0.8 ? 0x7A5140 : _pick(planks, _dice(x, y ~/ 7, 96));
    })
    ..paint("log end", 16, 16, (x, y) {
      final ring = max((x - 7.5).abs(), (y - 7.5).abs()).floor();
      if (ring == 7) return 0x6B4636;
      return ring.isEven ? 0xD0A070 : 0xB98658;
    })
    ..paint("crate", 16, 16, (x, y) {
      final edge = min(min(x, y), min(15 - x, 15 - y));
      if (edge < 2) return edge == 0 ? 0x8A5C40 : 0xC99566;
      if ((x - y).abs() < 2) return 0xC08C5E;
      if (edge == 2) return 0x5E3D32;
      return x % 4 == 1 ? 0x7A5140 : 0x9A6B4A;
    })
    ..paint("dirt", 16, 16, (x, y) {
      final spot = _dice(x, y, 101);
      if (spot > 0.93) return 0xD9A97C;
      if (spot < 0.08) return 0x6E4636;
      return _pick(const [
        0x8C5E45,
        0x9E6D4E,
        0xB07C58,
      ], _spots(x, y, 4, 100) * 0.7 + spot * 0.35);
    });
}

void _paintThings(_Sheet sheet) {
  sheet
    ..paint("white", 4, 4, (_, _) => 0xFFFFFF)
    ..paint("dark", 4, 4, (_, _) => 0x1D1830)
    ..paint("door", 64, 64, (x, y) {
      // Carved stone, with lines that all run to the emerald.
      final dx = x - 31.5;
      final dy = y - 29.5;
      final edge = min(min(x, y), min(63 - x, 63 - y));
      if (edge < 5) {
        if (edge == 0 || edge == 4) return 0x4A4465;
        return edge == 1 ? 0xD3CBE0 : 0xA9A1BE;
      }
      if (edge < 7) return 0x5C5578;
      final ring = max(dx.abs(), dy.abs()) + min(dx.abs(), dy.abs()) * 0.42;
      if (ring > 15 && ring < 19) return ring < 16.4 ? 0xDDD5E8 : 0xAFA6C4;
      if (ring >= 19 && ring < 20.4) return 0x4A4465;
      if (ring <= 15) return 0x5C5578;
      final ray = (atan2(dy, dx) / pi * 8 + 16) % 2;
      if ((ray - 1).abs() < 0.12) return 0x4A4465;
      if (ray > 1.12 && ray < 1.3) return 0xCFC7DD;
      final chip = _spots(x % 16, y % 16, 4, 110 + x ~/ 16 + y ~/ 16 * 4);
      return _pick(const [0x857C9F, 0x9188AA, 0x9D94B5, 0xA9A1BE], chip);
    })
    ..paint("door side", 8, 8, (x, y) => y > 5 ? 0x4A4465 : 0x857C9F)
    ..paint("emerald", 16, 16, (x, y) {
      final edge = min(min(x, y), min(15 - x, 15 - y));
      if (x + y < 11 && x + y > 7 && edge > 1) return 0xE9FFF1;
      if (edge < 3) {
        return y < 3 || x < 3 ? 0x8CF5B4 : 0x12A05A;
      }
      return x + y < 15 ? 0x3FE58C : 0x22C873;
    })
    ..paint("emerald side", 4, 4, (x, y) => y < 2 ? 0x2FD27D : 0x12A05A)
    ..paint("iron", 16, 16, (x, y) {
      if (y < 2) return 0xD8DCEB;
      if (y == 2 || y == 13) return 0x4E5270;
      if (x % 5 == 2 && (y == 4 || y == 11)) return 0xDDE1F0;
      return _pick(const [
        0x767B9B,
        0x8388A8,
        0x9095B4,
      ], _dice(x ~/ 3, y ~/ 3, 120));
    })
    ..paint("iron in", 8, 8, (x, y) => y < 2 ? 0x5A5E7D : 0x3B3D58)
    ..paint("steel", 4, 8, (x, y) => (x + y).isEven ? 0xC9D6F2 : 0xDFE8FA)
    ..paint("rail", 8, 4, (x, y) => y == 0 ? 0xF2F4FF : 0xA4A9C6)
    ..paint("glass", 8, 8, (x, y) {
      final edge = min(min(x, y), min(7 - x, 7 - y));
      if (edge == 0) return 0xFFB648;
      return edge == 1 ? 0xFFD67A : 0xFFF6D6;
    })
    ..paint(
      "gold",
      8,
      8,
      (x, y) => y < 2 ? 0xFFFBE2 : (y > 6 ? 0xFFC95A : 0xFFE9A8),
    )
    ..paint("gold side", 4, 4, (x, y) => 0xA8602A)
    ..paint("feather", 8, 16, (x, y) => (x + y) % 6 == 0 ? 0xEDF1FA : 0xFFFFFF)
    ..paint("quill", 2, 4, (x, y) => 0xD3DBEC);
}

/// Cloth or skin of one color, a bit lighter above and with worn pixels.
int Function(int x, int y) _cloth(int color, int high, int seed, {int? hem}) =>
    (x, y) {
      if (hem != null && y == high - 1) return hem;
      final worn = (_dice(x, y, seed) - 0.5) * 0.09;
      return _shade(color, 1.05 - 0.16 * y / high + worn);
    };

void _paintCast(_Sheet sheet) {
  void cloth(String name, int color, {int? hem}) =>
      sheet.paint(name, 8, 8, _cloth(color, 8, name.length * 13, hem: hem));

  // The player: a miner with a yellow helmet and large boots.
  const skin = 0xF2BE94;
  const hair = 0x6A3F32;
  int hairy(int x, int y) => _shade(hair, 0.92 + _dice(x, y ~/ 2, 7) * 0.26);
  final face = _cloth(skin, 9, 3);
  sheet
    ..paint("player front", 10, 9, (x, y) {
      if (y < 3 || (y == 3 && (x < 2 || x > 6))) return hairy(x, y);
      if (y < 6 && (x == 0 || x == 9)) return hairy(x, y);
      if (y == 6 && (x == 1 || x == 8)) return 0xF29A7C;
      return face(x, y);
    })
    ..paint("player side", 9, 9, (x, y) {
      if (y < 4 || (x < 5 && y < 8)) return hairy(x, y);
      return face(x, y);
    })
    ..paint("player back", 10, 9, hairy)
    ..paint("player top", 10, 9, hairy)
    ..paint("player bottom", 4, 4, face);
  cloth("skin", skin);
  cloth("shirt", 0xEE5F45);
  cloth("trousers", 0x47508F);
  cloth("boots", 0x8A5636, hem: 0x3B2430);
  cloth("helmet", 0xFFC93C);
  cloth("helmet rim", 0xE9A21F);
  sheet.paint("shirt front", 8, 9, (x, y) {
    // Braces over the shirt.
    if (x == 1 || x == 6) return y == 5 ? 0xFFD56B : 0x47508F;
    if (y > 6) return 0x47508F;
    return _cloth(0xEE5F45, 9, 12)(x, y);
  });

  // Both zombies share their skin.
  const green = 0x86BF6F;
  final undead = _cloth(green, 9, 21);
  int patchy(int x, int y) =>
      _spots(x, y, 4, 33) > 0.68 ? _shade(green, 0.84) : undead(x, y);
  for (final part in ["front", "side", "back", "top", "bottom"]) {
    sheet.paint("pip $part", 10, 9, (x, y) {
      if (part == "front" && y == 6 && (x == 1 || x == 8)) return 0x9DAE62;
      return patchy(x + part.length, y);
    });
  }
  const locks = 0x4B3357;
  int curl(int x, int y) => _shade(locks, 0.9 + _dice(x ~/ 2, y, 41) * 0.4);
  sheet
    ..paint("mum front", 10, 10, (x, y) {
      if (y < 2 || (y < 4 && (x < 3 || x > 7)) || x == 0 || x == 9) {
        return curl(x, y);
      }
      if (y == 7 && (x == 1 || x == 8)) return 0xC79A7E;
      return patchy(x, y);
    })
    ..paint(
      "mum side",
      9,
      10,
      (x, y) => x > 6 && y > 3 ? patchy(x, y) : curl(x, y),
    )
    ..paint("mum back", 10, 10, curl)
    ..paint("mum top", 10, 9, curl)
    ..paint("mum bottom", 4, 4, patchy)
    ..paint("green", 8, 8, patchy)
    ..paint("stripes", 8, 8, (x, y) => (y ~/ 2).isEven ? 0xF7EFDF : 0xE0785F)
    ..paint("apron", 8, 12, (x, y) {
      if (y == 0) return 0xFFFDF6;
      if (x == 0 || x == 7 || y == 11) return 0xDCCBE0;
      if ((y == 7 || y == 8) && x > 1 && x < 6) {
        return y == 7 ? 0xC3AECB : 0xE8DDEA;
      }
      return 0xF6EEF4;
    });
  cloth("dress", 0xC2598F, hem: 0x8E3C6D);
  cloth("shorts", 0x4A63A8);
  cloth("bag", 0xFFC640);
  cloth("bag pocket", 0xEE8B3A);

  // The chicken.
  sheet
    ..paint("chicken", 10, 10, (x, y) {
      final down = _dice(x ~/ 2, y, 51);
      return down > 0.8 ? 0xDDE3F1 : (y > 7 ? 0xE6EAF5 : 0xFBFCFF);
    })
    ..paint("wing", 8, 6, (x, y) => (x + y) % 4 == 3 ? 0xC9D2E8 : 0xEFF2FA);
  cloth("beak", 0xFFAE34);
  cloth("wattle", 0xE8463F);
  cloth("claw", 0xF28C28);
}
