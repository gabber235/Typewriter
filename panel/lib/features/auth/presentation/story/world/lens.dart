import "dart:ui" as ui;

import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Box;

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

/// A light in the world. It gets weaker with every step away from it.
class Lamp {
  const Lamp({required this.at, required this.color, required this.reach});

  final Spot at;
  final Color color;

  /// How far away it is half as strong.
  final double reach;

  double falls(double x, double y, double z, double nx, double ny, double nz) {
    final dx = at.x - x;
    final dy = at.y - y;
    final dz = at.z - z;
    final far = dx * dx + dy * dy + dz * dz;
    final facing = (dx * nx + dy * ny + dz * nz) / sqrt(far + 0.0001);
    // Light also goes a bit around a corner, as it does in air with dust.
    final around = (facing + 0.32) / 1.32;
    return around <= 0 ? 0 : around / (1 + far / (reach * reach));
  }
}

/// Turns the world into triangles as seen through a [Shot].
class Lens {
  Lens(this.shot, {required Size size, required this.middle}) {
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
    zoom = min(size.width / 2 / shot.wide, size.height / 2 / shot.high);
  }

  static const near = 0.12;

  final Shot shot;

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
}

/// Collects triangles with pixels and light, and draws them at once.
class Triangles {
  static const _most = 60000;

  var _places = Float32List(2 * 8192);
  var _pixels = Float32List(2 * 8192);
  var _colors = Int32List(8192);
  var _corners = Uint16List(3 * 8192);
  int _points = 0;
  int _ends = 0;

  int get points => _points;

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
  void side(Lens lens, {int splits = 3}) => _side(lens, _quad, splits);

  void _side(Lens lens, Float64List quad, int splits) {
    if (_points > _most) return;
    final a = quad[2];
    final b = quad[_parts + 2];
    final c = quad[2 * _parts + 2];
    final d = quad[3 * _parts + 2];
    final nearest = min(min(a, b), min(c, d));
    final furthest = max(max(a, b), max(c, d));
    if (furthest <= Lens.near) return;
    // The pixels of a side that goes away from the camera would bend, so such
    // a side goes in smaller ones.
    if (splits > 0 && furthest > max(nearest, Lens.near) * 1.4) {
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

  void _split(Lens lens, Float64List quad, int splits) {
    final grid = Float64List(9 * _parts);
    for (var part = 0; part < _parts; part++) {
      final a = quad[part];
      final b = quad[_parts + part];
      final c = quad[2 * _parts + part];
      final d = quad[3 * _parts + part];
      grid[part] = a;
      grid[_parts + part] = (a + b) / 2;
      grid[2 * _parts + part] = b;
      grid[3 * _parts + part] = (a + d) / 2;
      grid[4 * _parts + part] = (a + b + c + d) / 4;
      grid[5 * _parts + part] = (b + c) / 2;
      grid[6 * _parts + part] = d;
      grid[7 * _parts + part] = (d + c) / 2;
      grid[8 * _parts + part] = c;
    }
    for (final start in const [0, 1, 3, 4]) {
      final piece = Float64List(4 * _parts);
      for (final (to, from) in [
        start,
        start + 1,
        start + 4,
        start + 3,
      ].indexed) {
        for (var part = 0; part < _parts; part++) {
          piece[to * _parts + part] = grid[from * _parts + part];
        }
      }
      _side(lens, piece, splits);
    }
  }

  /// Leaves out what is behind the camera.
  void _clipped(Lens lens, Float64List quad) {
    var count = 0;
    for (var i = 0; i < 4; i++) {
      final from = i * _parts;
      final to = (i + 1) % 4 * _parts;
      final start = quad[from + 2] - Lens.near;
      final end = quad[to + 2] - Lens.near;
      if (start >= 0) {
        for (var part = 0; part < _parts; part++) {
          _cut[count * _parts + part] = quad[from + part];
        }
        count++;
      }
      if (start * end < 0) {
        final t = start / (start - end);
        for (var part = 0; part < _parts; part++) {
          _cut[count * _parts + part] =
              quad[from + part] + (quad[to + part] - quad[from + part]) * t;
        }
        count++;
      }
    }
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
