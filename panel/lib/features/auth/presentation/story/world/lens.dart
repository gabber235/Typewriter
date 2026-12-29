part of "../story.dart";

/// Where the camera is and what it sees.
class Shot {
  const Shot({
    required this.eye,
    required this.look,
    required this.wide,
    required this.high,
    this.roll = 0,
  });

  final Spot eye;
  final Spot look;

  /// How far it surely sees to each side and up, per step away from it. On a
  /// picture with another shape it sees more in one direction, never less.
  final double wide;
  final double high;
  final double roll;

  /// How large one step to the side is on a picture of [size], one step away.
  double zoomOn(Size size) =>
      min(size.width / 2 / wide, size.height / 2 / high);

  static Shot between(Shot from, Shot to, double t) => Shot(
    eye: mixed(from.eye, to.eye, t),
    look: mixed(from.look, to.look, t),
    wide: from.wide + (to.wide - from.wide) * t,
    high: from.high + (to.high - from.high) * t,
    roll: from.roll + (to.roll - from.roll) * t,
  );
}

Spot mixed(Spot from, Spot to, double t) => Spot(
  x: from.x + (to.x - from.x) * t,
  y: from.y + (to.y - from.y) * t,
  z: from.z + (to.z - from.z) * t,
);

/// Turns the world into triangles as seen through a [Shot].
class Lens {
  Lens(
    this.shot, {
    required Size size,
    required this.middle,
    this.picture = Rect.largest,
  }) {
    var fx = shot.look.x - shot.eye.x;
    var fy = shot.look.y - shot.eye.y;
    var fz = shot.look.z - shot.eye.z;
    final far = sqrt(fx * fx + fy * fy + fz * fz);
    fx /= far;
    fy /= far;
    fz /= far;
    final side = sqrt(fx * fx + fz * fz);
    final rx = -fz / side;
    final rz = fx / side;
    final ux = -rz * fy;
    final uy = rz * fx - rx * fz;
    final uz = rx * fy;
    final sr = sin(shot.roll);
    final cr = cos(shot.roll);
    _rx = rx * cr + ux * sr;
    _ry = uy * sr;
    _rz = rz * cr + uz * sr;
    _ux = ux * cr - rx * sr;
    _uy = uy * cr;
    _uz = uz * cr - rz * sr;
    _fx = fx;
    _fy = fy;
    _fz = fz;
    zoom = shot.zoomOn(size);
  }

  static const near = 0.12;

  final Shot shot;

  /// All of what is drawn. Nothing outside of it is seen.
  final Rect picture;

  /// Where on the picture it looks.
  final Offset middle;
  late final double zoom;
  late final double _rx;
  late final double _ry;
  late final double _rz;
  late final double _ux;
  late final double _uy;
  late final double _uz;
  late final double _fx;
  late final double _fy;
  late final double _fz;

  double right(double x, double y, double z) =>
      (x - shot.eye.x) * _rx + (y - shot.eye.y) * _ry + (z - shot.eye.z) * _rz;
  double up(double x, double y, double z) =>
      (x - shot.eye.x) * _ux + (y - shot.eye.y) * _uy + (z - shot.eye.z) * _uz;
  double away(double x, double y, double z) =>
      (x - shot.eye.x) * _fx + (y - shot.eye.y) * _fy + (z - shot.eye.z) * _fz;

  /// How high in the world something is that is that far to the right, up and
  /// away.
  double heightOf(double right, double up, double away) =>
      shot.eye.y + right * _ry + up * _uy + away * _fy;

  /// Where on the picture a point of the world is.
  Offset of(Spot spot) {
    final far = max(near, away(spot.x, spot.y, spot.z));
    return Offset(
      middle.dx + right(spot.x, spot.y, spot.z) / far * zoom,
      middle.dy - up(spot.x, spot.y, spot.z) / far * zoom,
    );
  }

  /// How large something of one block is on the picture there.
  double sizeAt(Spot spot) => zoom / max(near, away(spot.x, spot.y, spot.z));

  bool sees(Spot spot) => away(spot.x, spot.y, spot.z) > near;

  // How far to each side the picture goes, for each block away.
  late final double _left = (picture.left - middle.dx) / zoom;
  late final double _right = (picture.right - middle.dx) / zoom;
  late final double _low = (middle.dy - picture.bottom) / zoom;
  late final double _high = (middle.dy - picture.top) / zoom;

  /// Whether something [round] around that point can be on the [picture].
  bool shows(double x, double y, double z, double round) {
    final far = away(x, y, z) + round;
    if (far <= near) return false;
    final across = right(x, y, z) * zoom;
    final above = up(x, y, z) * zoom;
    final room = round * zoom;
    return across + room > (picture.left - middle.dx) * far &&
        across - room < (picture.right - middle.dx) * far &&
        above + room > (middle.dy - picture.bottom) * far &&
        above - room < (middle.dy - picture.top) * far;
  }
}

/// Collects triangles with pixels and light, and draws them at once.
class Triangles {
  static const _most = 60000;

  /// How often a side is halved at most.
  static const _splits = 10;

  var _places = Float32List(2 * 8192);
  var _pixels = Float32List(2 * 8192);
  var _colors = Int32List(8192);
  var _corners = Uint16List(3 * 8192);
  int _points = 0;
  int _ends = 0;

  int get points => _points;

  /// The height in the world below which nothing is drawn, such as that of
  /// water that somebody is in.
  double above = double.negativeInfinity;

  void _room() {
    if (_points + 8 > _colors.length) {
      final to = min(_colors.length * 2, 65536);
      _places = Float32List(2 * to)..setAll(0, _places);
      _pixels = Float32List(2 * to)..setAll(0, _pixels);
      _colors = Int32List(to)..setAll(0, _colors);
    }
    if (_ends + 24 > _corners.length) {
      _corners = Uint16List(_corners.length * 2)..setAll(0, _corners);
    }
  }

  // One corner is right, up, away, u, v, red, green, blue, alpha.
  static const _parts = 9;
  final _quad = Float64List(4 * _parts);
  final _cut = Float64List(8 * _parts);

  /// Sets a corner of the next side, where the camera sees it.
  void corner(
    int index,
    double right,
    double up,
    double away,
    double u,
    double v,
    double red,
    double green,
    double blue, [
    double alpha = 1,
  ]) {
    final at = index * _parts;
    _quad[at] = right;
    _quad[at + 1] = up;
    _quad[at + 2] = away;
    _quad[at + 3] = u;
    _quad[at + 4] = v;
    _quad[at + 5] = red;
    _quad[at + 6] = green;
    _quad[at + 7] = blue;
    _quad[at + 8] = alpha;
  }

  /// Adds the side between the four corners that were set.
  void side(Lens lens, {int splits = _splits}) {
    if (above == double.negativeInfinity) return _side(lens, _quad, splits);
    double over(int at) =>
        lens.heightOf(_quad[at], _quad[at + 1], _quad[at + 2]) - above;
    if (over(0) >= 0 &&
        over(_parts) >= 0 &&
        over(2 * _parts) >= 0 &&
        over(3 * _parts) >= 0) {
      return _side(lens, _quad, splits);
    }
    final count = _cutOff(_quad, over, _rest);
    // What is left has three to five corners, so it goes in one or two parts.
    for (var first = 1; first + 1 < count; first += 2) {
      for (final (to, from) in [
        (0, 0),
        (1, first),
        (2, first + 1),
        (3, min(first + 2, count - 1)),
      ]) {
        _part.setRange(to * _parts, (to + 1) * _parts, _rest, from * _parts);
      }
      _side(lens, _part, splits);
    }
  }

  final _part = Float64List(4 * _parts);
  final _rest = Float64List(8 * _parts);

  /// Puts in [rest] what is left of a side where it is [over] zero, and tells
  /// how many corners that has.
  static int _cutOff(
    Float64List quad,
    double Function(int at) over,
    Float64List rest,
  ) {
    var count = 0;
    for (var i = 0; i < 4; i++) {
      final from = i * _parts;
      final to = (i + 1) % 4 * _parts;
      final start = over(from);
      final end = over(to);
      if (start >= 0) {
        for (var part = 0; part < _parts; part++) {
          rest[count * _parts + part] = quad[from + part];
        }
        count++;
      }
      if (start * end < 0) {
        final t = start / (start - end);
        for (var part = 0; part < _parts; part++) {
          rest[count * _parts + part] =
              quad[from + part] + (quad[to + part] - quad[from + part]) * t;
        }
        count++;
      }
    }
    return count;
  }

  void _side(Lens lens, Float64List quad, int splits) {
    if (_points > _most) return;
    final a = quad[2];
    final b = quad[_parts + 2];
    final c = quad[2 * _parts + 2];
    final d = quad[3 * _parts + 2];
    final nearest = min(min(a, b), min(c, d));
    final furthest = max(max(a, b), max(c, d));
    if (furthest <= Lens.near) return;
    if (_misses(lens, quad)) return;
    // The pixels of a side that goes away from the camera would bend, so such
    // a side goes in smaller ones.
    if (splits > 0 && _bend(quad, nearest, furthest) * lens.zoom > 2) {
      _split(lens, quad, splits - 1);
      return;
    }
    if (nearest < Lens.near) {
      _clipped(lens, quad);
      return;
    }
    _room();
    final first = _points;
    for (var i = 0; i < 4; i++) {
      _point(lens, quad, i * _parts);
    }
    double light(int i) =>
        quad[i * _parts + 5] + quad[i * _parts + 6] + quad[i * _parts + 7];
    // Along the more even diagonal, so the light has no folds.
    final other = (light(0) - light(2)).abs() > (light(1) - light(3)).abs();
    final skip = other ? 1 : 0;
    _corners[_ends++] = first + skip;
    _corners[_ends++] = first + 1 + skip;
    _corners[_ends++] = first + 2 + skip;
    _corners[_ends++] = first + skip;
    _corners[_ends++] = first + 2 + skip;
    _corners[_ends++] = first + (3 + skip) % 4;
  }

  /// Whether all of a side is past one edge of the picture. Without this the
  /// ones next to the camera, which nobody sees, would go in the most parts.
  static bool _misses(Lens lens, Float64List quad) {
    var left = true;
    var right = true;
    var low = true;
    var high = true;
    for (var at = 0; at < 4 * _parts; at += _parts) {
      final away = quad[at + 2];
      left = left && quad[at] < lens._left * away;
      right = right && quad[at] > lens._right * away;
      low = low && quad[at + 1] < lens._low * away;
      high = high && quad[at + 1] > lens._high * away;
    }
    return left || right || low || high;
  }

  /// How far off the middle of a side would be, for each step away from it.
  static double _bend(Float64List quad, double nearest, double furthest) {
    double along(int from, int to) {
      final dx = quad[to * _parts] - quad[from * _parts];
      final dy = quad[to * _parts + 1] - quad[from * _parts + 1];
      return sqrt(dx * dx + dy * dy);
    }

    final near = max(nearest, Lens.near);
    final long = max(along(0, 2), along(1, 3)) + (furthest - near) * 0.5;
    return long / near * (furthest - near) / (2 * (furthest + near));
  }

  // The halves that are still to be drawn, one for each split that is left.
  final _halves = [for (var i = 0; i < _splits; i++) Float64List(4 * _parts)];

  /// Halves a side across the way in which it goes away the most.
  void _split(Lens lens, Float64List quad, int splits) {
    double goes(int a, int b, int c, int d) =>
        (quad[a * _parts + 2] - quad[b * _parts + 2]).abs() +
        (quad[c * _parts + 2] - quad[d * _parts + 2]).abs();
    // The corners go around, so each half keeps one edge and moves the other.
    final across = goes(0, 1, 3, 2) > goes(0, 3, 1, 2);
    final pairs = across ? const [(0, 1), (3, 2)] : const [(0, 3), (1, 2)];
    final half = _halves[splits];
    for (final first in const [true, false]) {
      half.setAll(0, quad);
      for (final (from, to) in pairs) {
        final moves = (first ? to : from) * _parts;
        for (var part = 0; part < _parts; part++) {
          half[moves + part] =
              (quad[from * _parts + part] + quad[to * _parts + part]) / 2;
        }
      }
      _side(lens, half, splits);
    }
  }

  /// Leaves out what is behind the camera.
  void _clipped(Lens lens, Float64List quad) {
    final count = _cutOff(quad, (at) => quad[at + 2] - Lens.near, _cut);
    if (count < 3) return;
    _room();
    final first = _points;
    for (var i = 0; i < count; i++) {
      _point(lens, _cut, i * _parts);
    }
    for (var i = 2; i < count; i++) {
      _corners[_ends++] = first;
      _corners[_ends++] = first + i - 1;
      _corners[_ends++] = first + i;
    }
  }

  void _point(Lens lens, Float64List from, int at) {
    final far = max(from[at + 2], Lens.near);
    _places[_points * 2] = lens.middle.dx + from[at] / far * lens.zoom;
    _places[_points * 2 + 1] = lens.middle.dy - from[at + 1] / far * lens.zoom;
    _pixels[_points * 2] = from[at + 3];
    _pixels[_points * 2 + 1] = from[at + 4];
    _colors[_points] =
        _byte(from[at + 8]) << 24 |
        _byte(from[at + 5]) << 16 |
        _byte(from[at + 6]) << 8 |
        _byte(from[at + 7]);
    _points++;
  }

  static int _byte(double share) =>
      share <= 0 ? 0 : (share >= 1 ? 255 : (share * 255).round());

  void draw(ui.Canvas canvas, ui.Paint pixels) {
    if (_ends > 0) {
      final vertices = ui.Vertices.raw(
        VertexMode.triangles,
        Float32List.sublistView(_places, 0, _points * 2),
        textureCoordinates: Float32List.sublistView(_pixels, 0, _points * 2),
        colors: Int32List.sublistView(_colors, 0, _points),
        indices: Uint16List.sublistView(_corners, 0, _ends),
      );
      canvas.drawVertices(vertices, BlendMode.modulate, pixels);
      vertices.dispose();
    }
    _points = 0;
    _ends = 0;
  }
}
