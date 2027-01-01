part of "../story.dart";

/// A box at its place, with its corners in the world. The first bit of the
/// number of a corner tells right from left, the second top from bottom, and
/// the third front from back.
class _Solid {
  _Solid(this.box, this.place) {
    _cornersOf(box, place, corners);
    for (var i = 0; i < 24; i += 3) {
      x += corners[i] / 8;
      y += corners[i + 1] / 8;
      z += corners[i + 2] / 8;
    }
    for (var side = 0; side < 6; side++) {
      _look(side);
    }
  }

  void _look(int side) {
    final p = corners;
    final o = _sides[side][0] * 3;
    final u = _sides[side][1] * 3;
    final v = _sides[side][3] * 3;
    final ux = p[u] - p[o];
    final uy = p[u + 1] - p[o + 1];
    final uz = p[u + 2] - p[o + 2];
    final vx = p[v] - p[o];
    final vy = p[v + 1] - p[o + 1];
    final vz = p[v + 2] - p[o + 2];
    // Outwards, for the corners go around clockwise.
    final nx = vy * uz - vz * uy;
    final ny = vz * ux - vx * uz;
    final nz = vx * uy - vy * ux;
    final long = sqrt(nx * nx + ny * ny + nz * nz);
    if (long == 0) return;
    final at = side * 4;
    _looks
      ..[at] = nx / long
      ..[at + 1] = ny / long
      ..[at + 2] = nz / long
      ..[at + 3] =
          nx / long * p[o] + ny / long * p[o + 1] + nz / long * p[o + 2];
  }

  final Box box;
  final Place place;
  final corners = Float64List(24);

  /// For each [Side] the way it looks, and how far along that it is. A side
  /// without a size looks nowhere.
  final _looks = Float64List(24);
  double x = 0;
  double y = 0;
  double z = 0;
  double far = 0;
  double left = 0;
  double right = 0;
  double top = 0;
  double bottom = 0;

  static void _cornersOf(Box box, Place place, Float64List to) {
    for (var i = 0; i < 8; i++) {
      final dx = (i & 1 == 0 ? -0.5 : 0.5) * box.wide;
      final dy = (i & 2 == 0 ? 0.0 : 1.0) * box.high;
      final spot = place(
        (box.x + dx) / 16,
        (box.y + dy) / 16,
        (box.z + (i & 4 == 0 ? -0.5 : 0.5) * box.deep) / 16,
      );
      to[i * 3] = spot.x;
      to[i * 3 + 1] = spot.y;
      to[i * 3 + 2] = spot.z;
    }
  }
}

/// The corners of each [Side], from its top left around, as it is seen.
const _sides = [
  [6, 7, 5, 4],
  [3, 2, 0, 1],
  [2, 6, 4, 0],
  [7, 3, 1, 5],
  [2, 3, 7, 6],
  [4, 5, 1, 0],
];

/// Everything made of boxes that moves or stands between what moves.
///
/// It draws the furthest box first. Which of two boxes that is does not follow
/// from how far away they are, so it looks for a side of one that has the other
/// wholly on its far side.
class Troupe {
  final _solids = <_Solid>[];

  void add(Joint figure, [Place place = Place.origin]) =>
      figure.visit(place, (box, place) => _solids.add(_Solid(box, place)));

  /// Draws them all. When there is less to be [seen] of them, what is behind
  /// them shows through.
  void draw(Lens lens, Light world, Triangles to, {double seen = 1}) {
    _seen = seen;
    final light = world.onPlayers;
    final eye = lens.shot.eye;
    final visible = <_Solid>[];
    for (final solid in _solids) {
      solid.far = lens.away(solid.x, solid.y, solid.z);
      var left = double.infinity;
      var right = double.negativeInfinity;
      var top = double.infinity;
      var bottom = double.negativeInfinity;
      var nearest = double.infinity;
      final at = solid.corners;
      for (var i = 0; i < 24; i += 3) {
        final away = lens.away(at[i], at[i + 1], at[i + 2]);
        nearest = min(nearest, away);
        final depth = max(away, Lens.near);
        final x = lens.right(at[i], at[i + 1], at[i + 2]) / depth;
        final y = lens.up(at[i], at[i + 1], at[i + 2]) / depth;
        left = min(left, x);
        right = max(right, x);
        top = min(top, y);
        bottom = max(bottom, y);
      }
      if (solid.far < Lens.near && nearest < Lens.near) {
        if (solid.far < -0.6) continue;
      }
      if (nearest < Lens.near) {
        left = top = double.negativeInfinity;
        right = bottom = double.infinity;
      }
      solid
        ..left = left
        ..right = right
        ..top = top
        ..bottom = bottom;
      visible.add(solid);
    }
    for (final solid in _inOrder(visible, eye)) {
      _show(solid, lens, light, to);
    }
  }

  void clear() => _solids.clear();

  static List<_Solid> _inOrder(List<_Solid> solids, Spot eye) {
    final count = solids.length;
    final waits = Int32List(count);
    final before = List.generate(count, (_) => <int>[]);
    for (var i = 0; i < count; i++) {
      final a = solids[i];
      for (var j = i + 1; j < count; j++) {
        final b = solids[j];
        if (a.left >= b.right ||
            b.left >= a.right ||
            a.top >= b.bottom ||
            b.top >= a.bottom) {
          continue;
        }
        final first =
            _isBehind(a, b, eye) ??
            switch (_isBehind(b, a, eye)) {
              final behind? => !behind,
              null => a.far > b.far,
            };
        final (from, to) = first ? (i, j) : (j, i);
        before[from].add(to);
        waits[to]++;
      }
    }
    final done = Uint8List(count);
    final order = <_Solid>[];
    while (order.length < count) {
      var next = -1;
      var free = false;
      for (var i = 0; i < count; i++) {
        if (done[i] == 1) continue;
        final ready = waits[i] == 0;
        if (next < 0 ||
            (ready && !free) ||
            (ready == free && solids[i].far > solids[next].far)) {
          next = i;
          free = ready;
        }
      }
      done[next] = 1;
      order.add(solids[next]);
      for (final later in before[next]) {
        waits[later]--;
      }
    }
    return order;
  }

  /// Whether [a] is behind [b], when a side of [a] parts them.
  static bool? _isBehind(_Solid a, _Solid b, Spot eye) {
    final looks = a._looks;
    final q = b.corners;
    for (var side = 0; side < 24; side += 4) {
      final nx = looks[side];
      final ny = looks[side + 1];
      final nz = looks[side + 2];
      if (nx == 0 && ny == 0 && nz == 0) continue;
      final at = looks[side + 3];
      var parts = true;
      for (var i = 0; i < 24 && parts; i += 3) {
        parts = nx * q[i] + ny * q[i + 1] + nz * q[i + 2] >= at - 0.022;
      }
      if (parts) return nx * eye.x + ny * eye.y + nz * eye.z > at;
    }
    return null;
  }

  static void _show(_Solid solid, Lens lens, Light light, Triangles to) {
    _draw(solid.box, solid.corners, lens, light, to);
    final corners = Float64List(24);
    final host = solid.box;
    for (final stuck in host.stuck) {
      if (!stuck.shown || stuck.high <= 0 || stuck.wide <= 0) continue;
      // What is on a side that nobody sees is not seen either.
      final across = stuck.x / host.wide;
      final ahead = stuck.z / host.deep;
      final on = across.abs() > ahead.abs()
          ? (across > 0 ? Side.right : Side.left)
          : (ahead > 0 ? Side.front : Side.back);
      if (!_faces(solid.corners, on, lens.shot.eye)) continue;
      _Solid._cornersOf(stuck, solid.place, corners);
      _draw(stuck, corners, lens, light, to);
    }
  }

  static bool _faces(Float64List at, Side side, Spot eye) {
    final corners = _sides[side.index];
    final o = corners[0] * 3;
    final u = corners[1] * 3;
    final v = corners[3] * 3;
    final ux = at[u] - at[o];
    final uy = at[u + 1] - at[o + 1];
    final uz = at[u + 2] - at[o + 2];
    final vx = at[v] - at[o];
    final vy = at[v + 1] - at[o + 1];
    final vz = at[v + 2] - at[o + 2];
    return (vy * uz - vz * uy) * (eye.x - at[o]) +
            (vz * ux - vx * uz) * (eye.y - at[o + 1]) +
            (vx * uy - vy * ux) * (eye.z - at[o + 2]) >
        0;
  }

  static final _color = Float64List(3);
  static double _seen = 1;

  /// Sets the light on a point that looks along the normal.
  static void _lit(
    Light light,
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    double shines,
  ) {
    final side = Light.sideOn(nx, ny, nz);
    final tint = light.tint;
    var red = light.air * side * tint.r;
    var green = light.air * side * tint.g;
    var blue = light.air * side * tint.b;
    final lamps = light.lamps;
    for (var i = 0; i < lamps.length; i++) {
      final lamp = lamps[i];
      var much = side * light.strengths[i];
      if (lamp.behind != null) {
        final (:share, :height) = lamp.through(x, y, z);
        much *= share * light.under(height);
      }
      if (much <= 0) continue;
      much *= lamp.falls(x, y, z, nx, ny, nz);
      final color = lamp.color;
      red += much * color.r;
      green += much * color.g;
      blue += much * color.b;
    }
    _color
      ..[0] = red
      ..[1] = green
      ..[2] = blue;
    if (shines <= 0) return;
    for (var i = 0; i < 3; i++) {
      final got = min(1.0, _color[i]);
      _color[i] = got + (1 - got) * shines;
    }
  }

  static void _draw(
    Box box,
    Float64List at,
    Lens lens,
    Light light,
    Triangles to,
  ) {
    if (box.item) {
      _drawItem(box, at, lens, light, to);
      return;
    }
    final eye = lens.shot.eye;
    for (final side in Side.values) {
      final corners = _sides[side.index];
      final o = corners[0] * 3;
      final u = corners[1] * 3;
      final v = corners[3] * 3;
      final ux = at[u] - at[o];
      final uy = at[u + 1] - at[o + 1];
      final uz = at[u + 2] - at[o + 2];
      final vx = at[v] - at[o];
      final vy = at[v + 1] - at[o + 1];
      final vz = at[v + 2] - at[o + 2];
      var nx = vy * uz - vz * uy;
      var ny = vz * ux - vx * uz;
      var nz = vx * uy - vy * ux;
      if (nx * (eye.x - at[o]) +
              ny * (eye.y - at[o + 1]) +
              nz * (eye.z - at[o + 2]) <=
          0) {
        continue;
      }
      final long = sqrt(nx * nx + ny * ny + nz * nz);
      if (long == 0) continue;
      nx /= long;
      ny /= long;
      nz /= long;
      final pixels = box.skin.on(side);
      final (across, down) = switch (side) {
        _ when box.skin.whole => (pixels.width, pixels.height),
        Side.front || Side.back => (box.wide, box.high),
        Side.left || Side.right => (box.deep, box.high),
        Side.top || Side.bottom => (box.wide, box.deep),
      };
      assert(
        across <= pixels.width && down <= pixels.height,
        "A side of $across by $down has only ${pixels.size}",
      );
      final mirrors = box.skin.mirrors(side);
      final start = pixels.left + (mirrors ? across - 0.02 : 0.02);
      final end = pixels.left + (mirrors ? 0.02 : across - 0.02);
      for (var i = 0; i < 4; i++) {
        final c = corners[i] * 3;
        final x = at[c];
        final y = at[c + 1];
        final z = at[c + 2];
        _lit(light, x, y, z, nx, ny, nz, box.shines);
        to.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          i == 0 || i == 3 ? start : end,
          i < 2 ? pixels.top + 0.02 : pixels.top + down - 0.02,
          _color[0],
          _color[1],
          _color[2],
          _seen,
        );
      }
      to.side(lens);
    }
  }

  /// An item is its drawing with an edge around every pixel, as somebody holds
  /// it in the game. A plant has no depth, and so no edges.
  static void _drawItem(
    Box box,
    Float64List at,
    Lens lens,
    Light light,
    Triangles to,
  ) {
    final pixels = box.skin.front;
    final eye = lens.shot.eye;
    // Its top left, and from there across, down and to its back.
    final [o, right, _, low] = [
      for (final corner in _sides[Side.front.index]) corner * 3,
    ];
    final (x, y, z) = (at[o], at[o + 1], at[o + 2]);
    final (ux, uy, uz) = (at[right] - x, at[right + 1] - y, at[right + 2] - z);
    final (vx, vy, vz) = (at[low] - x, at[low + 1] - y, at[low + 2] - z);
    // The corner behind one is four before it.
    final (wx, wy, wz) = (at[o - 12] - x, at[o - 11] - y, at[o - 10] - z);

    /// Shows the pixels between [left] and [last], [top] and [bottom] as a side
    /// that looks along a normal. Its corners are parts of the way across, down
    /// and back.
    void show(
      double nx,
      double ny,
      double nz,
      List<(double, double, double)> corners, {
      required double left,
      required double top,
      required double last,
      required double bottom,
    }) {
      final long = sqrt(nx * nx + ny * ny + nz * nz);
      if (long == 0) return;
      for (final (i, (u, v, w)) in corners.indexed) {
        final px = x + ux * u + vx * v + wx * w;
        final py = y + uy * u + vy * v + wy * w;
        final pz = z + uz * u + vz * v + wz * w;
        _lit(light, px, py, pz, nx / long, ny / long, nz / long, box.shines);
        to.corner(
          i,
          lens.right(px, py, pz),
          lens.up(px, py, pz),
          lens.away(px, py, pz),
          pixels.left + (i == 0 || i == 3 ? left + 0.02 : last - 0.02),
          pixels.top + (i < 2 ? top + 0.02 : bottom - 0.02),
          _color[0],
          _color[1],
          _color[2],
          _seen,
        );
      }
      to.side(lens);
    }

    /// How far who looks is along one of its ways, and from its top left.
    double looks(double dx, double dy, double dz) =>
        (eye.x - x) * dx + (eye.y - y) * dy + (eye.z - z) * dz;
    final wide = pixels.width;
    final high = pixels.height;
    if (box.deep > 0) {
      // From the furthest edge to the nearest, so each covers the ones behind.
      final fromRight = looks(ux, uy, uz) > (ux * ux + uy * uy + uz * uz) / 2;
      for (var i = 0; i < wide; i++) {
        final column = (fromRight ? i : wide - 1 - i).toDouble();
        final u = (column + (fromRight ? 1 : 0)) / wide;
        final sign = fromRight ? 1.0 : -1.0;
        show(
          ux * sign,
          uy * sign,
          uz * sign,
          [(u, 0, 0), (u, 0, 1), (u, 1, 1), (u, 1, 0)],
          left: column,
          last: column + 1,
          top: 0,
          bottom: high,
        );
      }
      final fromBelow = looks(vx, vy, vz) > (vx * vx + vy * vy + vz * vz) / 2;
      for (var i = 0; i < high; i++) {
        final row = (fromBelow ? i : high - 1 - i).toDouble();
        final v = (row + (fromBelow ? 1 : 0)) / high;
        final sign = fromBelow ? 1.0 : -1.0;
        show(
          vx * sign,
          vy * sign,
          vz * sign,
          [(0, v, 0), (1, v, 0), (1, v, 1), (0, v, 1)],
          left: 0,
          last: wide,
          top: row,
          bottom: row + 1,
        );
      }
    }
    final nx = vy * uz - vz * uy;
    final ny = vz * ux - vx * uz;
    final nz = vx * uy - vy * ux;
    final sign = looks(nx, ny, nz) > 0 ? 1.0 : -1.0;
    final w = sign > 0 ? 0.0 : 1.0;
    show(
      nx * sign,
      ny * sign,
      nz * sign,
      [(0, 0, w), (1, 0, w), (1, 1, w), (0, 1, w)],
      left: 0,
      last: wide,
      top: 0,
      bottom: high,
    );
  }

  /// The shadow of everything on the back wall, where [cast] puts each point.
  Path shadowOnWall(
    Lens lens,
    Spot Function(double x, double y, double z) cast,
  ) {
    final path = Path()..fillType = PathFillType.nonZero;
    for (final solid in _solids) {
      final at = solid.corners;
      final outline = _around([
        for (var i = 0; i < 24; i += 3)
          lens.of(cast(at[i], at[i + 1], at[i + 2])),
      ]);
      if (outline.length > 2) path.addPolygon(outline, true);
    }
    return path;
  }

  /// The outline of [points], always the same way around.
  static List<Offset> _around(List<Offset> points) {
    points.sort(
      (a, b) => a.dx == b.dx ? a.dy.compareTo(b.dy) : a.dx.compareTo(b.dx),
    );
    double turn(Offset o, Offset a, Offset b) =>
        (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
    List<Offset> half(Iterable<Offset> from) {
      final line = <Offset>[];
      for (final point in from) {
        while (line.length > 1 &&
            turn(line[line.length - 2], line.last, point) <= 0) {
          line.removeLast();
        }
        line.add(point);
      }
      return line..removeLast();
    }

    return [...half(points), ...half(points.reversed)];
  }
}
