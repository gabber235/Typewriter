part of "../story.dart";

/// Hides the world while one story goes over into the next. At the change, and
/// a tenth of a second around it, nothing of the world can be seen in a picture
/// of any shape.
abstract class Curtain {
  const Curtain();

  /// How long before the end of a story it begins to close.
  double get closes;

  /// How long after the beginning of the next one it is gone.
  double get opens;

  /// Draws it over a picture of [size], at a [time] before (below zero) or
  /// after the change. The world is on the [easel] already, so it can begin
  /// where something is in it.
  void draw(Easel easel, Canvas canvas, Size size, double time);

  /// Where on the picture [from] is, but never far outside of it.
  static Offset _origin(Easel easel, Size size, Spot? from) {
    final middle = size.center(Offset.zero);
    if (from == null || !easel.lens.sees(from)) return middle;
    final at = easel.lens.of(from);
    return Offset(at.dx.clamp(0, size.width), at.dy.clamp(0, size.height));
  }
}

/// Feathers that burst from one place and lie over each other as on a wing,
/// until nothing else can be seen. Then they fall, and one is late.
class FeatherCurtain extends Curtain {
  const FeatherCurtain({this.from});

  /// Where they come from in the world.
  final Spot? from;

  @override
  double get closes => 0.95;
  @override
  double get opens => 2.1;

  /// How long one flies to its place.
  static const _flies = 0.42;

  @override
  void draw(Easel easel, Canvas canvas, Size size, double time) {
    final origin = Curtain._origin(easel, size, time < 0 ? from : null);
    // As many of them on a small picture as on a large one. A feather has 12 by
    // 18 pixels, and lies over most of the one below it.
    final pixel = size.longestSide / 128;
    final across = pixel * 7;
    final down = pixel * 8;
    final columns = (size.width / across).ceil() + 2;
    final rows = (size.height / down).ceil() + 2;
    // The lowest first, so each lies over the quill of the next.
    for (var row = rows - 1; row >= 0; row--) {
      for (var column = 0; column < columns; column++) {
        final home = Offset(
          (column - 0.5 + (row.isOdd ? 0.5 : 0)) * across,
          (row - 0.6) * down,
        );
        final dice = _dice(column, row, 9);
        final away =
            ((home - origin).distance / size.longestSide).clamp(0, 1) * 0.3;
        final starts = away + dice * 0.1 - closes;
        if (time <= starts) continue;
        final comes = during(time, starts, starts + _flies, _out);
        // The lowest have the shortest way out of the picture.
        final leaves =
            0.1 + (1 - row / rows) * 0.26 + _dice(column, row, 10) * 0.12;
        final falls = max(0.0, time - leaves);
        final sways = sin(falls * 7 + dice * 6) * falls;
        final at =
            Offset.lerp(origin, home, comes)! +
            Offset(sways * across * 1.6, falls * falls * size.height * 2.9);
        if (at.dy > size.height + pixel * 20) continue;
        _feather(
          easel,
          canvas,
          at,
          pixel * (0.35 + 0.65 * comes),
          roll:
              (dice - 0.5) * 0.2 +
              (1 - comes) * (dice - 0.5) * 9 +
              sways * (dice - 0.5) * 7,
          narrow: 1 - 0.65 * sin(min(falls * 4 + dice * falls * 6, pi)).abs(),
          shade: _shades[(dice * _shades.length).floor() % _shades.length],
        );
      }
    }
    // It falls into the beginning of the next story.
    if (time > 0.1) {
      final late = time - 0.1;
      _feather(
        easel,
        canvas,
        Offset(
          size.width * 0.66 + sin(late * 3.4) * pixel * 9,
          size.height * (late * 0.62 - 0.1),
        ),
        pixel * 0.62,
        roll: 0.9 + sin(late * 3.4 + 0.9) * 0.7,
        narrow: 0.75 + 0.25 * cos(late * 3.4),
        shade: _shades.first,
      );
    }
  }

  /// White, and a bit of the shade below others.
  static final _shades = [
    for (final tone in const [
      StoryColors.words,
      StoryColors.featherSoft,
      StoryColors.featherShade,
    ])
      Paint()..colorFilter = ColorFilter.mode(tone, BlendMode.modulate),
  ];

  /// One of them around the middle of its upper part, with pixels of that size.
  static void _feather(
    Easel easel,
    Canvas canvas,
    Offset at,
    double pixel, {
    required double roll,
    required double narrow,
    required Paint shade,
  }) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(roll)
      ..scale(narrow, 1);
    easel.pixels.drawOn(
      canvas,
      "plume",
      Rect.fromLTWH(-6 * pixel, -7 * pixel, 12 * pixel, 18 * pixel),
      paint: shade,
    );
    canvas.restore();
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

  /// How many blocks fit above each other in the picture.
  static const _rows = 6;
  static const _far = 7.0;

  /// The top of a column that nobody sees, not even its upper side.
  static const _below = -1.8;

  @override
  void draw(Easel easel, Canvas canvas, Size size, double time) {
    final columns = (size.width / size.height * _rows).ceil() + 1;
    final blocks = <Thing>[];
    for (var column = 0; column < columns; column++) {
      final late =
          ((sin(column * 0.8) + 1) * 0.07 + _dice(column, 0, 9) * 0.06) * wave;
      final up =
          during(time, late - closes, late - 0.2, _out) *
          (1 - during(time, late + 0.05, late + 0.75, _in));
      if (up == 0) continue;
      // Down to below the lower edge, however high it stands.
      var high = _mix(_below, _rows + 0.6, up);
      for (var row = 0; high > _below; row++, high--) {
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

/// Squares of a few colors that come from one place until nothing else can be
/// seen, and go away again one by one.
class PixelCurtain extends Curtain {
  const PixelCurtain(this.colors, {this.from});

  /// The first is most of it. The others only sparkle in there.
  final List<Color> colors;

  /// Where they come from in the world.
  final Spot? from;

  @override
  double get closes => 0.95;
  @override
  double get opens => 0.9;

  static const _rows = 18;

  @override
  void draw(Easel easel, Canvas canvas, Size size, double time) {
    final origin = Curtain._origin(easel, size, from);
    final side = size.height / _rows;
    final columns = (size.width / side).ceil();
    final paint = Paint()..isAntiAlias = false;
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < columns; column++) {
        final dice = _dice(column, row, 12);
        final bool here;
        if (time < 0) {
          final middle = Offset((column + 0.5) * side, (row + 0.5) * side);
          final away = (middle - origin).distance / size.longestSide;
          here = time > min(away, 1) * 0.55 + dice * 0.25 - closes;
        } else {
          // In clouds instead of all over at once.
          final late =
              dice * 0.35 + _spots(column & 15, row & 15, 4, 4, 13) * 0.4;
          here = time < 0.1 + late;
        }
        if (!here) continue;
        final other = (_dice(column, row, 14) - 0.7) / 0.3;
        canvas.drawRect(
          Rect.fromLTWH(column * side, row * side, side + 0.5, side + 0.5),
          paint
            ..color = other < 0
                ? colors.first
                : colors[1 +
                      (other * (colors.length - 1)).floor().clamp(
                        0,
                        colors.length - 2,
                      )],
        );
      }
    }
  }
}
