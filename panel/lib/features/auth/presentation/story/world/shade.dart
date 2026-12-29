part of "../story.dart";

/// How much light the blocks of a set leave for each corner of their sides. It
/// looks around once, while the set is built. A side that shares a corner with
/// the one next to it gets the same there, so light and dark go over into each
/// other without a seam.
class _Shade {
  _Shade(this._grid, List<Lamp> lamps)
    : _lamps = lamps.length,
      _rays = [
        for (final lamp in lamps)
          if (lamp.casts) _soft(lamp.at) else null,
      ],
      _places = Int32List(_grid.corners * 6);

  final _Grid _grid;
  final int _lamps;

  /// For each lamp that casts shadows, some ways to it. It has a size, so the
  /// edge of a shadow is soft.
  final List<List<Spot>?> _rays;

  /// For each side of each corner where its light is in what is [_known], after
  /// one more, or nothing if nobody looked there.
  final Int32List _places;
  var _known = Float32List(1 << 14);
  int _end = 0;

  /// How far blocks are that still take some light away.
  static const _around = 5.0;
  static const _furthest = 14.0;

  /// What is left of the light of a lamp in the middle of a shadow.
  static const _shadowed = 0.14;

  /// Directions all around, as evenly as they go.
  static final _ways = [
    for (var i = 0; i < 36; i++)
      if ((1 - (i + 0.5) / 18, i * 2.39996) case (final up, final around))
        Spot(
          x: cos(around) * sqrt(1 - up * up),
          y: up,
          z: sin(around) * sqrt(1 - up * up),
        ),
  ];

  /// Those that go out from each side of a block.
  static final _outwards = [
    for (final (nx, ny, nz, _, _, _, _, _, _) in Blocks._sidesOfBlock)
      [
        for (final way in _ways)
          if (way.x * nx + way.y * ny + way.z * nz case final facing
              when facing > 0.12)
            (way, facing),
      ],
  ];

  static List<Spot> _soft(Spot at) {
    final far = sqrt(at.x * at.x + at.y * at.y + at.z * at.z);
    final (x, y, z) = (at.x / far, at.y / far, at.z / far);
    return [
      for (final (a, b) in const [
        (0.09, 0.03),
        (-0.03, 0.09),
        (-0.09, -0.03),
        (0.03, -0.09),
      ])
        Spot(x: x + a, y: y + b, z: z - a),
    ];
  }

  /// Looks around from the corner, unless a side next to it already did, and
  /// tells where in [_known] its light is.
  int look(int x, int y, int z, int side) {
    final corner = _grid.cornerAt(x, y, z) * 6 + side;
    if (_places[corner] > 0) return _places[corner] - 1;
    final place = _end;
    _end += 1 + _lamps;
    if (_end > _known.length) {
      _known = Float32List(_known.length * 2)..setAll(0, _known);
    }
    _places[corner] = _end - _lamps;
    final (nx, ny, nz, rx, ry, rz, dx, dy, dz) = Blocks._sidesOfBlock[side];
    final ways = _outwards[side];
    var all = 0.0;
    var free = 0.0;
    var spots = 0;
    // From the four blocks of air around it, each some of the ways.
    for (var i = 0; i < 4; i++) {
      final r = i & 1 == 0 ? -0.3 : 0.3;
      final d = i & 2 == 0 ? -0.3 : 0.3;
      final px = x + rx * r + dx * d + nx * 0.05;
      final py = y + ry * r + dy * d + ny * 0.05;
      final pz = z + rz * r + dz * d + nz * 0.05;
      if (_grid.has(px.floor(), py.floor(), pz.floor())) continue;
      spots++;
      for (var way = i; way < ways.length; way += 4) {
        final (to, facing) = ways[way];
        all += facing;
        free +=
            facing *
            _grid.free(px, py, pz, to.x, to.y, to.z, _around) /
            _around;
      }
      for (var lamp = 0; lamp < _lamps; lamp++) {
        final rays = _rays[lamp];
        if (rays == null) {
          _known[place + 1 + lamp] += 1;
          continue;
        }
        final to = rays[i];
        final turned = to.x * nx + to.y * ny + to.z * nz <= -0.25;
        _known[place + 1 + lamp] += turned ? _shadowed : _lit(px, py, pz, to);
      }
    }
    _known[place] = all == 0 ? 0 : free / all;
    for (var lamp = 0; lamp < _lamps && spots > 0; lamp++) {
      _known[place + 1 + lamp] /= spots;
    }
    return place;
  }

  /// How open it is around a corner that was looked at, up to one.
  double open(int place) => _known[place];

  /// How much of the light of a lamp gets there.
  double reached(int place, int lamp) => _known[place + 1 + lamp];

  double _lit(double x, double y, double z, Spot to) =>
      _grid.free(x, y, z, to.x, to.y, to.z, _furthest, leaves: true) < _furthest
      ? _shadowed
      : 1;

  /// How much of the light of a lamp gets to something in the air.
  double inAir(int lamp, double x, double y, double z) {
    final rays = _rays[lamp];
    if (rays == null) return 1;
    var all = 0.0;
    for (final to in rays) {
      all += _lit(x, y, z, to);
    }
    return all / rays.length;
  }
}

/// Where the blocks of a set are, for who has to ask that very often.
class _Grid {
  factory _Grid(
    Iterable<(int, int, int)> blocks,
    Iterable<(int, int, int)> leaves,
    (int, int, int) inside, {
    required int room,
  }) {
    var (left, low, back) = inside;
    var (right, high, front) = inside;
    for (final (x, y, z) in blocks.followedBy(leaves)) {
      left = min(left, x);
      right = max(right, x);
      low = min(low, y);
      high = max(high, y);
      back = min(back, z);
      front = max(front, z);
    }
    final grid = _Grid._(
      left - room,
      low - room,
      back - room,
      right - left + 1 + 2 * room,
      high - low + 1 + 2 * room,
      front - back + 1 + 2 * room,
    );
    for (final (x, y, z) in blocks) {
      grid._is[grid._at(x, y, z)] = _block;
    }
    grid._breathe(inside);
    for (final (x, y, z) in leaves) {
      grid._is[grid._at(x, y, z)] = _leaf;
    }
    return grid;
  }

  _Grid._(this._left, this._low, this._back, this._wide, this._high, this._deep)
    : _is = Uint8List(_wide * _high * _deep);

  static const _block = 1;
  static const _air = 2;

  /// Leaves outside of the picture, which only keep the sun away.
  static const _leaf = 3;

  final int _left;
  final int _low;
  final int _back;
  final int _wide;
  final int _high;
  final int _deep;
  final Uint8List _is;

  int get corners => (_wide + 1) * (_high + 1) * (_deep + 1);

  int cornerAt(int x, int y, int z) =>
      ((z - _back) * (_high + 1) + y - _low) * (_wide + 1) + x - _left;

  int _at(int x, int y, int z) =>
      ((z - _back) * _high + y - _low) * _wide + x - _left;

  bool _within(int x, int y, int z) =>
      x >= _left &&
      y >= _low &&
      z >= _back &&
      x < _left + _wide &&
      y < _low + _high &&
      z < _back + _deep;

  bool has(int x, int y, int z) =>
      _within(x, y, z) && _is[_at(x, y, z)] == _block;

  /// Whether it is air that can be reached without leaving the set.
  bool isAir(int x, int y, int z) =>
      _within(x, y, z) && _is[_at(x, y, z)] == _air;

  void _breathe((int, int, int) inside) {
    final (x, y, z) = inside;
    final next = [_at(x, y, z)];
    _is[next.first] = _air;
    void go(int to) {
      if (_is[to] != 0) return;
      _is[to] = _air;
      next.add(to);
    }

    final floor = _wide * _high;
    while (next.isNotEmpty) {
      final at = next.removeLast();
      final x = at % _wide;
      final y = at ~/ _wide % _high;
      final z = at ~/ floor;
      if (x > 0) go(at - 1);
      if (x < _wide - 1) go(at + 1);
      if (y > 0) go(at - _wide);
      if (y < _high - 1) go(at + _wide);
      if (z > 0) go(at - floor);
      if (z < _deep - 1) go(at + floor);
    }
  }

  /// How far it is from there to the first block that way, or [most]. Only the
  /// light of a lamp also ends in [leaves] that nobody sees.
  double free(
    double x,
    double y,
    double z,
    double dx,
    double dy,
    double dz,
    double most, {
    bool leaves = false,
  }) {
    final sx = dx > 0 ? 1 : -1;
    final sy = dy > 0 ? 1 : -1;
    final sz = dz > 0 ? 1 : -1;
    // How far it is through one block each way, and to the next one.
    final tx = 1 / max(dx.abs(), 1e-9);
    final ty = 1 / max(dy.abs(), 1e-9);
    final tz = 1 / max(dz.abs(), 1e-9);
    var bx = x.floor();
    var by = y.floor();
    var bz = z.floor();
    var nx = (dx > 0 ? bx + 1 - x : x - bx) * tx;
    var ny = (dy > 0 ? by + 1 - y : y - by) * ty;
    var nz = (dz > 0 ? bz + 1 - z : z - bz) * tz;
    while (true) {
      final double far;
      if (nx <= ny && nx <= nz) {
        far = nx;
        bx += sx;
        nx += tx;
      } else if (ny <= nz) {
        far = ny;
        by += sy;
        ny += ty;
      } else {
        far = nz;
        bz += sz;
        nz += tz;
      }
      if (far >= most || !_within(bx, by, bz)) return most;
      final there = _is[_at(bx, by, bz)];
      if (there == _block || leaves && there == _leaf) return far;
    }
  }
}
