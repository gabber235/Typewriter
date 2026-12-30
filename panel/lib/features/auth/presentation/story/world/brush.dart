part of "../story.dart";

/// Gives the color of a pixel, or [_clear].
typedef _Paint = int Function(int x, int y);

/// Everything here is drawn the same way: a clear [color] with a few wide, quiet
/// marks, each some steps lighter or darker. A lighter one gets warmer and a
/// darker one colder, as in the sun and out of it.
int _tone(int color, double steps) {
  if (steps == 0) return color;
  int part(int shift, double light, double dark) {
    final own = (color >> shift & 0xFF).toDouble();
    final to = steps > 0
        ? own + (light - own) * min(1, 0.13 * steps)
        : own * pow(dark, -steps);
    return to.round().clamp(0, 255) << shift;
  }

  return part(16, 255, 0.85) | part(8, 248, 0.865) | part(0, 214, 0.895);
}

/// How many steps lighter or darker each letter of a drawing is.
double _stepOf(String letter) => switch (letter) {
  "#" => -3,
  "=" => -2,
  "-" => -1,
  "," => -0.45,
  ":" => 0.45,
  "+" => 1,
  "*" => 2,
  "o" => 3,
  _ => 0,
};

int _blend(int from, int to, double much) {
  int part(int shift) {
    final own = from >> shift & 0xFF;
    return (own + ((to >> shift & 0xFF) - own) * much).round() << shift;
  }

  return part(16) | part(8) | part(0);
}

/// One [color] in the light and dark of [rows], which go on at every side.
_Paint _shaded(int color, List<String> rows) => (x, y) {
  final row = rows[y % rows.length];
  return _tone(color, _stepOf(row[x % row.length]));
};

/// Wide and very quiet, under the marks of everything that nature makes. Without
/// them a wall of it is one flat color.
const _patches = [
  [" ::::  ", "::::::.", ":::::::", "  :::: "],
  ["  ,,,, ", " ,,,,,,", ",,,,,, ", " ,,,   "],
  [",,,,   ", ",,,,,, ", "  ,,,, "],
  ["   ::::", " ::::::", " ::::  "],
];

/// A block of one [color] with some [stamps] on it. There is room for one in
/// every cell, and it is used as [often], up to one. No mark goes over the edge,
/// so every kind of a block fits next to every other.
_Paint _strewn(
  int color,
  int seed,
  List<List<String>> stamps, {
  (int, int) cell = (5, 5),
  double often = 0.6,
}) {
  const side = 16;
  final steps = Float64List(side * side);
  void strew(int seed, (int, int) cell, double often, List<List<String>> all) {
    final (wide, high) = cell;
    int within(int from, int size, int own, double dice) =>
        min(from + (dice * (max(0, size - own) + 1)).floor(), side - own);

    for (var cy = 0; cy < side ~/ high; cy++) {
      for (var cx = 0; cx < side ~/ wide; cx++) {
        double dice(int of) => _dice(cx * 7 + of, cy * 5 + of, seed);
        if (dice(1) > often) continue;
        final stamp = all[(dice(2) * all.length).floor() % all.length];
        final left = within(cx * wide, wide + 1, stamp.first.length, dice(3));
        final top = within(cy * high, high + 1, stamp.length, dice(4));
        for (final (dy, row) in stamp.indexed) {
          for (var dx = 0; dx < row.length; dx++) {
            if (row[dx] == " ") continue;
            steps[(top + dy) * side + left + dx] = _stepOf(row[dx]);
          }
        }
      }
    }
  }

  strew(seed + 500, (8, 5), 0.8, _patches);
  strew(seed, cell, often, stamps);
  return (x, y) => _tone(color, steps[(y & 15) * side + (x & 15)]);
}
