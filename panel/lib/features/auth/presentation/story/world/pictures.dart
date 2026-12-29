part of "../story.dart";

/// Gives the color of a pixel, or [_clear].
typedef _Paint = int Function(int x, int y);

/// The pictures of blocks, animals and people that everything here is made of.
/// They come out of a resource pack for the game, whose names and license are
/// in `panel/tools/story_textures`.
class _Pictures {
  _Pictures._(this._bytes);

  static const _wide = 256;

  static Future<_Pictures> loaded() async {
    final file = await rootBundle.load("assets/story_textures/pictures.png");
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(file));
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    assert(image.width == _wide, "The places are those of another file");
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    image.dispose();
    return _Pictures._(bytes!);
  }

  final ByteData _bytes;

  _Picture operator [](String name) {
    final (left, top, wide, high) = _picturePlaces[name]!;
    return _Picture._(_bytes, left, top, wide, high);
  }
}

/// One picture, or a part of one. Outside of itself it goes on with what is at
/// its other side.
class _Picture {
  _Picture._(this._bytes, this._left, this._top, this.wide, this.high);

  final ByteData _bytes;
  final int _left;
  final int _top;
  final int wide;
  final int high;

  _Picture part(int left, int top, int wide, int high) =>
      _Picture._(_bytes, _left + left, _top + top, wide, high);

  /// The color there as it is in the pack.
  int at(int x, int y) {
    final pixel = _bytes.getUint32(
      ((_top + y % high) * _Pictures._wide + _left + x % wide) * 4,
    );
    return pixel & 0xFF < 0x80 ? _clear : pixel >> 8;
  }

  static double _bright(int color) =>
      (color >> 16 & 0xFF) * 0.3 +
      (color >> 8 & 0xFF) * 0.59 +
      (color & 0xFF) * 0.11;

  /// How bright it is on the whole.
  late final double _middle = () {
    var sum = 0.0;
    var count = 0;
    for (var y = 0; y < high; y++) {
      for (var x = 0; x < wide; x++) {
        final color = at(x, y);
        if (color == _clear) continue;
        sum += _bright(color);
        count++;
      }
    }
    return count == 0 ? 1.0 : max(1.0, sum / count);
  }();

  /// How much lighter or darker than the rest of it a pixel is, around one.
  double grain(int x, int y) {
    final color = at(x, y);
    return color == _clear ? 1 : _bright(color) / _middle;
  }

  /// The same drawing in another [color]. The [depth] tells how much of its
  /// light and dark is left.
  _Paint toned(int color, {double depth = 1}) =>
      (x, y) => at(x, y) == _clear
      ? _clear
      : _shade(color, 1 + (grain(x, y) - 1) * depth);

  /// The same drawing under light of that [color], as the game colors grass and
  /// leaves. [bright] makes up for what that takes away.
  _Paint tinted(int color, {double bright = 1}) => (x, y) {
    final own = at(x, y);
    if (own == _clear) return _clear;
    int part(int shift) =>
        ((own >> shift & 0xFF) * (color >> shift & 0xFF) / 255 * bright)
            .round()
            .clamp(0, 255) <<
        shift;
    return part(16) | part(8) | part(0);
  };
}
