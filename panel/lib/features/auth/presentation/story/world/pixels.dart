part of "../story.dart";

/// The one picture with the pixels of every box, and where each is in it.
class Pixels {
  Pixels._(this._image, this._places);

  static Future<Pixels> painted() async {
    final sheet = _PixelSheet(await _Pictures.loaded());
    _paintBlocks(sheet);
    _paintThings(sheet);
    _paintBelongings(sheet);
    _paintUndead(sheet);
    _paintPeople(sheet);
    _paintCreatures(sheet);
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      sheet.withSmaller(),
      _PixelSheet.side + _PixelSheet.side ~/ 2,
      _PixelSheet.side,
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
    final front = this[name];
    return Skin(
      front,
      left: _places["$name side"],
      bottom: Rect.fromLTRB(
        front.left,
        front.bottom - front.width,
        front.right,
        front.bottom,
      ),
    );
  }

  /// A block of any size, which always shows its whole drawings, as something
  /// that is held.
  Skin small(String name) =>
      Skin(this[name], top: _places["$name top"], whole: true);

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
///
/// Next to it are three smaller ones of the same drawings, each half as large
/// as the one before. What is far away is drawn with those, for with more
/// drawn pixels than the screen has there it would flicker.
class _PixelSheet {
  _PixelSheet(this.pictures);

  static const side = 512;
  static const smaller = 3;

  /// Every painting begins at a multiple of this, so a pixel of a smaller sheet
  /// is never a mix of two of them.
  static const _room = 16;

  final _Pictures pictures;
  final places = <String, Rect>{};
  final _bytes = Uint8List((side + side ~/ 2) * side * 4);
  late final _pixels = ByteData.sublistView(_bytes);
  int _x = 0;
  int _y = 0;
  int _row = 0;

  void paint(String name, int wide, int high, _Paint color) {
    if (_x + wide > side) {
      _x = 0;
      _y += _row;
      _row = 0;
    }
    assert(_y + high <= side, "The sheet is full at $name");
    for (var y = 0; y < high; y++) {
      for (var x = 0; x < wide; x++) {
        final value = color(x, y);
        if (value == _clear) continue;
        _pixels.setUint32(_at(_x + x, _y + y), value << 8 | 0xFF);
      }
    }
    places[name] = Rect.fromLTWH(
      _x.toDouble(),
      _y.toDouble(),
      wide.toDouble(),
      high.toDouble(),
    );
    int whole(int size) => (size + _room - 1) ~/ _room * _room;
    _x += whole(wide);
    _row = max(_row, whole(high));
  }

  static int _at(int x, int y) => (y * (side + side ~/ 2) + x) * 4;

  /// Where on the sheet with everything the one that is halved [times] begins.
  static (int, int) corner(int times) =>
      times == 0 ? (0, 0) : (side, side - (side >> (times - 1)));

  /// Which of them fits something that is that [far] away, so that no screen has
  /// to leave out some of its pixels. That would flicker as soon as the camera
  /// moves. It is seen from the side the less it is [facing] who looks.
  ///
  /// Gives where that one begins, and its size next to the first.
  static ({double left, double top, double size}) fitFor(
    Lens lens,
    double far,
    double facing,
  ) {
    // How large one pixel of it is. The screen has two for each of the picture.
    final pixel = lens.zoom / far / 16 * 2 * sqrt(facing.clamp(0.06, 1));
    final times = pixel > 0.9
        ? 0
        : pixel > 0.45
        ? 1
        : pixel > 0.22
        ? 2
        : smaller;
    final (left, top) = corner(times);
    return (left: left.toDouble(), top: top.toDouble(), size: 1 / (1 << times));
  }

  /// Paints the smaller ones as well, and gives all of it.
  Uint8List withSmaller() {
    for (var times = 1; times <= smaller; times++) {
      final (fromX, fromY) = corner(times - 1);
      final (toX, toY) = corner(times);
      final size = side >> times;
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          var count = 0;
          final sums = [0, 0, 0];
          for (var i = 0; i < 4; i++) {
            final at = _at(fromX + x * 2 + (i & 1), fromY + y * 2 + (i >> 1));
            if (_bytes[at + 3] == 0) continue;
            count++;
            for (var part = 0; part < 3; part++) {
              sums[part] += _bytes[at + part];
            }
          }
          // Leaves and flowers do not get thinner far away.
          if (count < 2) continue;
          final at = _at(toX + x, toY + y);
          for (var part = 0; part < 3; part++) {
            _bytes[at + part] = sums[part] ~/ count;
          }
          _bytes[at + 3] = 0xFF;
        }
      }
    }
    return _bytes;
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
