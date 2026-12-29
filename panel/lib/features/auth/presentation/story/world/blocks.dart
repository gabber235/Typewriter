part of "../story.dart";

/// One visible side of a block, with the light that can reach its corners. Only
/// how strong each light is changes while a story goes on.
class _Face {
  _Face(this.x, this.y, this.z, {required int lamps})
    : corners = Float64List(4 * (_first + 2 * lamps));

  /// The middle of its block.
  final double x;
  final double y;
  final double z;

  /// Where in a corner the first lamp is, after its place, the air and which
  /// pixel it shows. Of each lamp there is how much falls on it, and how high
  /// that comes through an opening.
  static const _first = 6;

  final Float64List corners;
  double nx = 0;
  double ny = 0;
  double nz = 0;
  double far = 0;
}

/// Everything of a set that stands on the grid and never moves.
///
/// It goes in layers from the back to the front, since there is nothing that
/// keeps what is near before what is far. Who plays comes after the layer they
/// stand in.
class Blocks {
  Blocks(this._pixels, this._lamps);

  final Pixels _pixels;
  final List<Lamp> _lamps;
  final _blocks = <(int, int, int), String>{};
  final _tracks = <(int, int, int), String>{};
  final _plants = <(int, int, int), String>{};
  final _layers = <int, List<_Face>>{};

  void set(int x, int y, int z, String block) => _blocks[(x, y, z)] = block;
  void clear(int x, int y, int z) => _blocks.remove((x, y, z));
  bool _has(int x, int y, int z) => _blocks.containsKey((x, y, z));

  /// Lays something flat on the block below there, such as a rail.
  void lay(int x, int y, int z, String drawing) => _tracks[(x, y, z)] = drawing;

  /// Lets something grow there: a drawing on two planes that cross.
  void grow(int x, int y, int z, String drawing) =>
      _plants[(x, y, z)] = drawing;

  // For each side: outwards, along the pixels to the right, and down.
  static const _sidesOfBlock = [
    (0, 0, 1, 1, 0, 0, 0, -1, 0),
    (0, 0, -1, -1, 0, 0, 0, -1, 0),
    (-1, 0, 0, 0, 0, 1, 0, -1, 0),
    (1, 0, 0, 0, 0, -1, 0, -1, 0),
    (0, 1, 0, 1, 0, 0, 0, 0, 1),
    (0, -1, 0, 1, 0, 0, 0, 0, -1),
  ];

  /// Finds every side that can be seen from the air around [inside], and in
  /// which [layer] it is. A set that is [outside] is seen from all around.
  /// What lies in [water] is drawn as it looks through that.
  void build({
    required (int, int, int) inside,
    int Function(int x, int y, int z)? layer,
    bool outside = false,
    Set<(int, int, int)> water = const {},
  }) {
    final air = _airFrom(inside, room: outside ? 1 : 0);
    for (final MapEntry(key: (x, y, z), value: block) in _blocks.entries) {
      for (final side in _sidesOfBlock) {
        final (nx, ny, nz, _, _, _, _, _, _) = side;
        if (!air.contains((x + nx, y + ny, z + nz))) continue;
        final kind = (_dice(x + nx, y * 7 + z + ny * 3, 6) * _kinds).floor();
        final wet = water.contains((x + nx, y + ny, z + nz));
        final pixels =
            (wet ? _pixels.maybe("$block wet") : null) ??
            (ny < 0 ? _pixels.kind("$block bottom", kind) : null) ??
            (ny != 0 ? _pixels.kind("$block top", kind) : null) ??
            _pixels.kind(block, kind)!;
        // Natural blocks turn, so nobody sees the same one over and over.
        final turns = _natural.contains(block) && _dice(x, y * 7 + z, 5) > 0.5;
        (_layers[layer?.call(x, y, z) ?? 0] ??= []).add(
          _face(x, y, z, side, pixels, turned: turns),
        );
      }
    }
    for (final MapEntry(key: (x, y, z), value: drawing) in _tracks.entries) {
      (_layers[layer?.call(x, y, z) ?? 0] ??= []).add(
        _face(x, y - 1, z, _sidesOfBlock[4], _pixels[drawing], above: 1 / 16),
      );
    }
    for (final MapEntry(key: (x, y, z), value: drawing) in _plants.entries) {
      for (final (rx, rz) in const [(1, 1), (-1, -1), (1, -1), (-1, 1)]) {
        (_layers[layer?.call(x, y, z) ?? 0] ??= []).add(
          _plant(
            x,
            y,
            z,
            rx,
            rz,
            _pixels.kind(drawing, (_dice(x, z, 7) * _kinds).floor())!,
          ),
        );
      }
    }
  }

  static const _natural = {
    "stone",
    "deepslate",
    "gravel",
    "dirt",
    "grass",
    "sand",
    "birch leaves",
    "spruce leaves",
  };

  /// One side of one plane of a plant. It has the light of the top of the block
  /// it stands on, whichever way it looks.
  _Face _plant(int x, int y, int z, int rx, int rz, Rect pixels) {
    final face = _Face(x + 0.5, y + 0.5, z + 0.5, lamps: _lamps.length)
      ..nx = -rz * 0.7
      ..nz = rx * 0.7;
    final parts = face.corners.length ~/ 4;
    for (final (i, (r, high)) in const [
      (-1, 1.0),
      (1, 1.0),
      (1, 0.0),
      (-1, 0.0),
    ].indexed) {
      final px = x + 0.5 + rx * r * 0.45;
      final py = y + high;
      final pz = z + 0.5 + rz * r * 0.45;
      final shade = 0.72 + 0.2 * high;
      final at = i * parts;
      face.corners
        ..[at] = px
        ..[at + 1] = py
        ..[at + 2] = pz
        ..[at + 3] = shade
        ..[at + 4] = r > 0 ? pixels.right - 0.02 : pixels.left + 0.02
        ..[at + 5] = high > 0 ? pixels.top + 0.02 : pixels.bottom - 0.02;
      for (final (index, lamp) in _lamps.indexed) {
        final (:share, :height) = lamp.through(px, py, pz);
        final falls = lamp.falls(px, py, pz, 0, 1, 0);
        face.corners
          ..[at + _Face._first + index * 2] =
              share *
              shade *
              falls *
              _reached(lamp, x + 0.5, py + 0.05, z + 0.5)
          ..[at + _Face._first + index * 2 + 1] = height;
      }
    }
    return face;
  }

  /// How much of the light of a [lamp] no block keeps away from there.
  double _reached(Lamp lamp, double x, double y, double z) {
    if (!lamp.casts) return 1;
    final dx = lamp.at.x - x;
    final dy = lamp.at.y - y;
    final dz = lamp.at.z - z;
    final far = sqrt(dx * dx + dy * dy + dz * dz);
    // From block to block along the way to the lamp. For each direction: how far
    // it is to the next block, and how far through one.
    var bx = x.floor();
    var by = y.floor();
    var bz = z.floor();
    double through(double d) => d == 0 ? double.infinity : far / d.abs();
    double first(double at, double d) => d == 0
        ? double.infinity
        : (d > 0 ? at.floor() + 1 - at : at - at.floor()) * far / d.abs();
    final (sx, sy, sz) = (through(dx), through(dy), through(dz));
    var (nx, ny, nz) = (first(x, dx), first(y, dy), first(z, dz));
    while (min(nx, min(ny, nz)) < 14) {
      if (nx <= ny && nx <= nz) {
        bx += dx.sign.toInt();
        nx += sx;
      } else if (ny <= nz) {
        by += dy.sign.toInt();
        ny += sy;
      } else {
        bz += dz.sign.toInt();
        nz += sz;
      }
      if (_blocks.containsKey((bx, by, bz))) return 0.12;
    }
    return 1;
  }

  /// All air that can be reached from [inside] without leaving the set.
  Set<(int, int, int)> _airFrom((int, int, int) inside, {required int room}) {
    var (left, low, back) = inside;
    var (right, high, front) = inside;
    for (final (x, y, z) in _blocks.keys) {
      left = min(left, x);
      right = max(right, x);
      low = min(low, y);
      high = max(high, y);
      back = min(back, z);
      front = max(front, z);
    }
    final air = {inside};
    final next = [inside];
    while (next.isNotEmpty) {
      final (x, y, z) = next.removeLast();
      for (final (nx, ny, nz, _, _, _, _, _, _) in _sidesOfBlock) {
        final to = (x + nx, y + ny, z + nz);
        final (tx, ty, tz) = to;
        if (tx < left - room || tx > right + room) continue;
        if (ty < low - room || ty > high + room) continue;
        if (tz < back - room || tz > front + room) continue;
        if (_blocks.containsKey(to)) continue;
        if (air.add(to)) next.add(to);
      }
    }
    return air;
  }

  _Face _face(
    int x,
    int y,
    int z,
    (int, int, int, int, int, int, int, int, int) side,
    Rect pixels, {
    bool turned = false,
    double above = 0,
  }) {
    final (nx, ny, nz, rx, ry, rz, dx, dy, dz) = side;
    final face = _Face(x + 0.5, y + 0.5 + above, z + 0.5, lamps: _lamps.length)
      ..nx = nx.toDouble()
      ..ny = ny.toDouble()
      ..nz = nz.toDouble();
    final shape = Light.sideOn(face.nx, face.ny, face.nz);
    final parts = face.corners.length ~/ 4;
    for (final (i, (r, d)) in const [
      (-1, -1),
      (1, -1),
      (1, 1),
      (-1, 1),
    ].indexed) {
      final px = x + 0.5 + (nx + rx * r + dx * d) / 2;
      final py = y + 0.5 + (ny + ry * r + dy * d) / 2 + above;
      final pz = z + 0.5 + (nz + rz * r + dz * d) / 2;
      // Corners between blocks are darker.
      bool beside(int r, int d) => _has(
        x + nx + rx * r + dx * d,
        y + ny + ry * r + dy * d,
        z + nz + rz * r + dz * d,
      );
      final one = beside(r, 0);
      final other = beside(0, d);
      final around = one && other
          ? 3
          : (one ? 1 : 0) + (other ? 1 : 0) + (beside(r, d) ? 1 : 0);
      final shade = shape * const [1.0, 0.76, 0.58, 0.42][around];
      final right = (r > 0) != turned;
      final at = i * parts;
      face.corners
        ..[at] = px
        ..[at + 1] = py
        ..[at + 2] = pz
        ..[at + 3] = shade
        ..[at + 4] = right ? pixels.right - 0.02 : pixels.left + 0.02
        ..[at + 5] = d < 0 ? pixels.top + 0.02 : pixels.bottom - 0.02;
      // A bit off the corner, so the block itself is not in the way.
      double inner(double from, double middle, double out) =>
          from + (middle - from) * 0.12 + out * 0.03;
      for (final (index, lamp) in _lamps.indexed) {
        final (:share, :height) = lamp.through(px, py, pz);
        final falls = lamp.falls(px, py, pz, face.nx, face.ny, face.nz);
        final reached = falls <= 0
            ? 0.0
            : _reached(
                lamp,
                inner(px, face.x, face.nx),
                inner(py, face.y, face.ny),
                inner(pz, face.z, face.nz),
              );
        face.corners
          ..[at + _Face._first + index * 2] = share * shade * reached * falls
          ..[at + _Face._first + index * 2 + 1] = height;
      }
    }
    return face;
  }

  final _color = Float64List(3);

  void draw(int layer, Lens lens, Light light, Triangles to) {
    final eye = lens.shot.eye;
    final seen = <_Face>[];
    for (final face in _layers[layer] ?? const <_Face>[]) {
      final at = face.corners;
      if (face.nx * (eye.x - at[0]) +
              face.ny * (eye.y - at[1]) +
              face.nz * (eye.z - at[2]) <=
          0) {
        continue;
      }
      if (!lens.shows(face.x, face.y, face.z, 0.9)) continue;
      final dx = eye.x - face.x;
      final dy = eye.y - face.y;
      final dz = eye.z - face.z;
      face.far = dx * dx + dy * dy + dz * dz;
      seen.add(face);
    }
    seen.sort((a, b) => b.far.compareTo(a.far));
    for (final face in seen) {
      final at = face.corners;
      final parts = at.length ~/ 4;
      final far = sqrt(face.far);
      final facing =
          (face.nx * (eye.x - face.x) +
              face.ny * (eye.y - face.y) +
              face.nz * (eye.z - face.z)) /
          far;
      final (:left, :top, :size) = _PixelSheet.fitFor(lens, far, facing);
      for (var i = 0; i < 4; i++) {
        final c = i * parts;
        final x = at[c];
        final y = at[c + 1];
        final z = at[c + 2];
        light.mix(at[c + 3], (lamp) {
          final from = c + _Face._first + lamp * 2;
          return at[from] * light.under(at[from + 1]);
        }, _color);
        to.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          left + at[c + 4] * size,
          top + at[c + 5] * size,
          _color[0],
          _color[1],
          _color[2],
        );
      }
      to.side(lens);
    }
  }
}
