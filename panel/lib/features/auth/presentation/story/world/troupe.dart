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
  }

  final Box box;
  final Place place;
  final corners = Float64List(24);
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
    final p = a.corners;
    final q = b.corners;
    for (final side in _sides) {
      final o = side[0] * 3;
      final u = side[1] * 3;
      final v = side[3] * 3;
      final ux = p[u] - p[o];
      final uy = p[u + 1] - p[o + 1];
      final uz = p[u + 2] - p[o + 2];
      final vx = p[v] - p[o];
      final vy = p[v + 1] - p[o + 1];
      final vz = p[v + 2] - p[o + 2];
      // Outwards, for the corners go around clockwise.
      var nx = vy * uz - vz * uy;
      var ny = vz * ux - vx * uz;
      var nz = vx * uy - vy * ux;
      final long = sqrt(nx * nx + ny * ny + nz * nz);
      if (long == 0) continue;
      nx /= long;
      ny /= long;
      nz /= long;
      final at = nx * p[o] + ny * p[o + 1] + nz * p[o + 2];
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
    light.mix(side, (index) {
      final lamp = light.lamps[index];
      final (:share, :height) = lamp.through(x, y, z);
      if (share <= 0) return 0;
      return side *
          share *
          light.under(height) *
          lamp.falls(x, y, z, nx, ny, nz);
    }, _color);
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

  /// An item is its drawing a few times behind each other, so it has a side.
  static void _drawItem(
    Box box,
    Float64List at,
    Lens lens,
    Light light,
    Triangles to,
  ) {
    const slices = 4;
    final front = _sides[Side.front.index];
    final pixels = box.skin.front;
    // From the slice that is the furthest away to the nearest.
    final nears = _faces(at, Side.front, lens.shot.eye);
    final o = front[0] * 3;
    var nx = at[o] - at[o - 12];
    var ny = at[o + 1] - at[o - 11];
    var nz = at[o + 2] - at[o - 10];
    final long = sqrt(nx * nx + ny * ny + nz * nz) * (nears ? 1 : -1);
    nx /= long;
    ny /= long;
    nz /= long;
    for (var slice = 0; slice < slices; slice++) {
      final part = slice / (slices - 1);
      final along = nears ? part : 1 - part;
      final edge = slice < slices - 1 ? 0.62 : 1.0;
      for (var i = 0; i < 4; i++) {
        // The corner behind one is four before it.
        final c = front[i] * 3;
        final x = at[c - 12] + (at[c] - at[c - 12]) * along;
        final y = at[c - 11] + (at[c + 1] - at[c - 11]) * along;
        final z = at[c - 10] + (at[c + 2] - at[c - 10]) * along;
        _lit(light, x, y, z, nx, ny, nz, box.shines);
        to.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          i == 0 || i == 3 ? pixels.left + 0.02 : pixels.right - 0.02,
          i < 2 ? pixels.top + 0.02 : pixels.bottom - 0.02,
          _color[0] * edge,
          _color[1] * edge,
          _color[2] * edge,
          _seen,
        );
      }
      to.side(lens);
    }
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
