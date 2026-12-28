part of "../story.dart";

/// Hides the world while one story goes over into the next.
abstract class Curtain {
  const Curtain();

  /// How long before the end of a story it begins to close.
  double get closes;

  /// How long after the beginning of the next one it is gone.
  double get opens;

  /// Draws it at a [time] before (below zero) or after the change.
  void draw(
    Easel easel,
    Canvas canvas,
    Size size,
    double time, {
    required Color page,
  });
}

/// A wall of blocks that is built before the camera, row by row, and falls away
/// again.
class BlockCurtain extends Curtain {
  const BlockCurtain([this.block = "dirt"]);

  final String block;

  @override
  double get closes => 1.05;
  @override
  double get opens => 1.0;

  static const _rows = 6;
  static const _far = 7.0;

  @override
  void draw(
    Easel easel,
    Canvas canvas,
    Size size,
    double time, {
    required Color page,
  }) {
    final columns = (size.width / size.height * _rows).ceil() + 1;
    final blocks = <Thing>[];
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < columns; column++) {
        final late = _dice(column, row, 7) * 0.16;
        // It falls into its place, and at last further down.
        final lands = during(
          time,
          late + row * 0.1 - closes,
          late + row * 0.1 - closes + 0.24,
          _in,
        );
        final falls = max(0, time - 0.08 - late - row * 0.07);
        if (lands == 0) continue;
        final high = row + (1 - lands) * 5 - falls * falls * 16;
        if (high < -2) continue;
        blocks.add(
          looseBlock(easel.pixels, late > 0.13 ? "stone" : block)
            ..x = column - (columns - 1) / 2
            ..y = high
            ..roll = falls * (_dice(column, row, 8) - 0.5) * 2,
        );
      }
    }
    easel.over(
      canvas,
      size,
      const Shot(
        eye: Spot(x: 0, y: _rows / 2, z: _far),
        look: Spot(x: 0, y: _rows / 2, z: 0),
        wide: 0.01,
        high: _rows / 2 / (_far - 0.5),
      ),
      blocks,
    );
  }
}

/// Feathers that fly past the camera until nothing else can be seen. The last
/// one falls into the beginning of the next story.
class FeatherCurtain extends Curtain {
  const FeatherCurtain();

  @override
  double get closes => 0.9;
  @override
  double get opens => 1.0;

  static const _count = 40;
  static const _last = 3;

  @override
  void draw(
    Easel easel,
    Canvas canvas,
    Size size,
    double time, {
    required Color page,
  }) {
    final hides = time < 0
        ? during(time, -0.5, -0.12)
        : 1 - during(time, 0.04, 0.34);
    if (hides > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = page.withValues(alpha: hides),
      );
    }
    final feathers = <Thing>[];
    for (var i = 0; i < _count; i++) {
      // Each comes from the middle, past the camera.
      final own = time + closes - (i * 7 % _count) * 0.009;
      final last = i == _last;
      final lasts = last ? 1.85 : 1.15 + (i % 4) * 0.13;
      if (own <= 0 || own >= lasts) continue;
      final column = last ? 1.5 : i % 8 - 3.5;
      final row = i ~/ 8 - 1.9;
      final spread = _out.transform(min(1, own / 0.42));
      final falls = max(0, own - 0.5);
      feathers.add(
        Thing(
            Joint(
              boxes: [
                Box(
                  0,
                  -5,
                  0,
                  8,
                  10,
                  1,
                  easel.pixels.all("feather"),
                  item: true,
                ),
              ],
            )..nod = sin(own * 2.4 + i * 2) * 0.4,
          )
          ..x = column * 0.46 * spread + sin(own * 3 + i) * 0.05
          ..y = row * -0.46 * spread - falls * falls * (last ? 0.62 : 2.1)
          // Nearer ones look larger. Their pixels stay as large as all others.
          ..z = (last ? -2.4 : -1.5) - (i % 3) * 0.12 - (1 - spread) * 1.6
          ..turn = sin(own * 2 + i) * 0.5
          ..roll = i * 1.3 + sin(own * 2.6 + i) * 0.7,
      );
    }
    easel.over(
      canvas,
      size,
      const Shot(
        eye: Spot(x: 0, y: 0, z: 0),
        look: Spot(x: 0, y: 0, z: -1),
        wide: 0.75,
        high: 0.6,
      ),
      feathers,
    );
  }
}

/// A wall of one kind of block that comes up from below like a wave until
/// nothing else can be seen, and sinks away again.
class RisingCurtain extends Curtain {
  const RisingCurtain(this.block, {this.crest, this.shines = 0, this.wave = 1});

  final String block;

  /// The block on top of it, when that is another one.
  final String? crest;
  final double shines;

  /// How far one place is ahead of the next.
  final double wave;

  @override
  double get closes => 0.85;
  @override
  double get opens => 1.0;

  static const _rows = 6;
  static const _far = 7.0;

  @override
  void draw(
    Easel easel,
    Canvas canvas,
    Size size,
    double time, {
    required Color page,
  }) {
    final columns = (size.width / size.height * _rows).ceil() + 1;
    final blocks = <Thing>[];
    for (var column = 0; column < columns; column++) {
      final late =
          ((sin(column * 0.8) + 1) * 0.07 + _dice(column, 0, 9) * 0.06) * wave;
      final up =
          during(time, late - closes, late - 0.2, _out) *
          (1 - during(time, late + 0.05, late + 0.75, _in));
      final top = up * (_rows + 1.6) - 1;
      for (var row = 0; row < _rows + 1; row++) {
        final high = top - row;
        if (high < -1) break;
        if (high > _rows) continue;
        blocks.add(
          looseBlock(
              easel.pixels,
              row == 0 ? crest ?? block : block,
              shines: shines,
            )
            ..x = column - (columns - 1) / 2
            ..y = high,
        );
      }
    }
    easel.over(
      canvas,
      size,
      const Shot(
        eye: Spot(x: 0, y: _rows / 2, z: _far),
        look: Spot(x: 0, y: _rows / 2, z: 0),
        wide: 0.01,
        high: _rows / 2 / (_far - 0.5),
      ),
      blocks,
    );
  }
}

/// Squares of a few colors that appear all over the picture until nothing else
/// can be seen, and go away again one by one.
class PixelCurtain extends Curtain {
  const PixelCurtain(this.colors);

  final List<Color> colors;

  @override
  double get closes => 0.85;
  @override
  double get opens => 0.9;

  static const _rows = 18;

  @override
  void draw(
    Easel easel,
    Canvas canvas,
    Size size,
    double time, {
    required Color page,
  }) {
    final side = size.height / _rows;
    final columns = (size.width / side).ceil();
    final paint = Paint()..isAntiAlias = false;
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < columns; column++) {
        // In clouds instead of all over at once.
        final late =
            _dice(column, row, 12) * 0.35 +
            _spots(column & 15, row & 15, 4, 4, 13) * 0.4;
        final here = time < 0 ? time > late - closes : time < 0.08 + late;
        if (!here) continue;
        final color =
            colors[(_dice(column, row, 14) * colors.length).floor().clamp(
              0,
              colors.length - 1,
            )];
        canvas.drawRect(
          Rect.fromLTWH(column * side, row * side, side + 0.5, side + 0.5),
          paint..color = color,
        );
      }
    }
  }
}
