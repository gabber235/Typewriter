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
  final _leaves = <(int, int, int)>{};
  final _layers = <int, List<_Face>>{};
  late final _Grid _grid;
  late final _Shade _shade;

  void set(int x, int y, int z, String block) => _blocks[(x, y, z)] = block;
  void clear(int x, int y, int z) => _blocks.remove((x, y, z));
  bool _has(int x, int y, int z) => _blocks.containsKey((x, y, z));

  /// Lays something flat on the block below there, such as a rail.
  void lay(int x, int y, int z, String drawing) => _tracks[(x, y, z)] = drawing;

  /// Lays the shade of a tree outside of the picture around that place on the
  /// ground, about as [wide] as that to each side.
  void shadeOver(
    double x,
    double z,
    double wide, {
    required Lamp from,
    int high = 8,
  }) {
    final cx = x + from.at.x / from.at.y * high;
    final cz = z + from.at.z / from.at.y * high;
    for (var dx = -wide.ceil(); dx <= wide.ceil(); dx++) {
      for (var dz = -wide.ceil(); dz <= wide.ceil(); dz++) {
        final far = sqrt(dx * dx + dz * dz) / wide;
        if (far + _dice(dx, dz, 301) * 0.45 > 1.1) continue;
        _leaves.add((cx.floor() + dx, high, cz.floor() + dz));
      }
    }
  }

  /// Lets something grow there: a drawing on two planes that cross.
  void grow(int x, int y, int z, String drawing) =>
      _plants[(x, y, z)] = drawing;

  // For each side: outwards, along the pixels to the right, and down.
  static const _top = 4;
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
    final grid = _grid = _Grid(
      _blocks.keys,
      _leaves,
      inside,
      room: outside ? 1 : 0,
    );
    _shade = _Shade(grid, _lamps);
    for (final MapEntry(key: (x, y, z), value: block) in _blocks.entries) {
      for (var side = 0; side < _sidesOfBlock.length; side++) {
        final (nx, ny, nz, _, _, _, _, _, _) = _sidesOfBlock[side];
        if (!grid.isAir(x + nx, y + ny, z + nz)) continue;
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
        _face(x, y - 1, z, _top, _pixels[drawing], above: 1 / 16),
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
              _shade.inAir(index, x + 0.5, py + 0.05, z + 0.5)
          ..[at + _Face._first + index * 2 + 1] = height;
      }
    }
    return face;
  }

  _Face _face(
    int x,
    int y,
    int z,
    int side,
    Rect pixels, {
    bool turned = false,
    double above = 0,
  }) {
    final (nx, ny, nz, rx, ry, rz, dx, dy, dz) = _sidesOfBlock[side];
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
      bool beside(int r, int d) => _grid.has(
        x + nx + rx * r + dx * d,
        y + ny + ry * r + dy * d,
        z + nz + rz * r + dz * d,
      );
      final one = beside(r, 0);
      final other = beside(0, d);
      final around = one && other
          ? 3
          : (one ? 1 : 0) + (other ? 1 : 0) + (beside(r, d) ? 1 : 0);
      final shade = shape * const [1.0, 0.8, 0.64, 0.5][around];
      final cx = x + (1 + nx + rx * r + dx * d) ~/ 2;
      final cy = y + (1 + ny + ry * r + dy * d) ~/ 2;
      final cz = z + (1 + nz + rz * r + dz * d) ~/ 2;
      final lit = _shade.look(cx, cy, cz, side);
      // Under a tree or at the foot of a hill there is less of the sky.
      final open = 0.62 + 0.38 * _shade.open(lit);
      final right = (r > 0) != turned;
      final at = i * parts;
      face.corners
        ..[at] = px
        ..[at + 1] = py
        ..[at + 2] = pz
        ..[at + 3] = shade * open
        ..[at + 4] = right ? pixels.right - 0.02 : pixels.left + 0.02
        ..[at + 5] = d < 0 ? pixels.top + 0.02 : pixels.bottom - 0.02;
      for (final (index, lamp) in _lamps.indexed) {
        final (:share, :height) = lamp.through(px, py, pz);
        final falls = lamp.falls(px, py, pz, face.nx, face.ny, face.nz);
        final reached = _shade.reached(lit, index);
        face.corners
          ..[at + _Face._first + index * 2] = share * shade * reached * falls
          ..[at + _Face._first + index * 2 + 1] = height;
      }
    }
    return face;
  }

  /// Puts the furthest first. The camera hardly moves from one frame to the
  /// next, so they nearly are already.
  static void _furthestFirst(List<_Face> faces) {
    var moves = faces.length * 8;
    for (var i = 1; i < faces.length; i++) {
      final face = faces[i];
      var at = i;
      while (at > 0 && faces[at - 1].far < face.far) {
        faces[at] = faces[at - 1];
        at--;
      }
      faces[at] = face;
      moves -= i - at;
      // The picture was cut, and this way takes long for what is in no order.
      if (moves < 0) return faces.sort((a, b) => b.far.compareTo(a.far));
    }
  }

  /// Which lamps only shine through an opening.
  late final _behind = [for (final lamp in _lamps) lamp.behind != null];

  /// The color of each lamp, as strong as it is now.
  late final _tones = Float64List(3 * _lamps.length);

  void draw(int layer, Lens lens, Light light, Triangles to) {
    final eye = lens.shot.eye;
    final faces = _layers[layer] ?? const <_Face>[];
    for (var i = 0; i < faces.length; i++) {
      final face = faces[i];
      final dx = eye.x - face.x;
      final dy = eye.y - face.y;
      final dz = eye.z - face.z;
      face.far = dx * dx + dy * dy + dz * dz;
    }
    _furthestFirst(faces);
    final lamps = _lamps.length;
    for (var lamp = 0; lamp < lamps; lamp++) {
      final color = _lamps[lamp].color;
      final strong = light.strengths[lamp];
      _tones
        ..[lamp * 3] = color.r * strong
        ..[lamp * 3 + 1] = color.g * strong
        ..[lamp * 3 + 2] = color.b * strong;
    }
    final airRed = light.air * light.tint.r;
    final airGreen = light.air * light.tint.g;
    final airBlue = light.air * light.tint.b;
    for (var index = 0; index < faces.length; index++) {
      final face = faces[index];
      final at = face.corners;
      if (face.nx * (eye.x - at[0]) +
              face.ny * (eye.y - at[1]) +
              face.nz * (eye.z - at[2]) <=
          0) {
        continue;
      }
      if (!lens.shows(face.x, face.y, face.z, 0.9)) continue;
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
        final air = at[c + 3];
        var red = air * airRed;
        var green = air * airGreen;
        var blue = air * airBlue;
        for (var lamp = 0; lamp < lamps; lamp++) {
          final from = c + _Face._first + lamp * 2;
          var got = at[from];
          if (got <= 0) continue;
          if (_behind[lamp]) got *= light.under(at[from + 1]);
          red += got * _tones[lamp * 3];
          green += got * _tones[lamp * 3 + 1];
          blue += got * _tones[lamp * 3 + 2];
        }
        to.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          left + at[c + 4] * size,
          top + at[c + 5] * size,
          Light.softly(red),
          Light.softly(green),
          Light.softly(blue),
        );
      }
      to.side(lens);
    }
  }
}
