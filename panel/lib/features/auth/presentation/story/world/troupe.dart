import "package:typewriter_panel/features/auth/presentation/story/world/boxes.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/lens.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/light.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Box;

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
      var dx = (i & 1 == 0 ? -0.5 : 0.5) * box.wide;
      var dy = (i & 2 == 0 ? 0.0 : 1.0) * box.high;
      if (box.tilt != 0) {
        final middle = dy - box.high / 2;
        final turned = dx * cos(box.tilt) - middle * sin(box.tilt);
        dy = dx * sin(box.tilt) + middle * cos(box.tilt) + box.high / 2;
        dx = turned;
      }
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

  void draw(Lens lens, MineLight world, Triangles to) {
    final light = world.forFigures;
    final eye = lens.shot.eye;
    final seen = <_Solid>[];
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
      seen.add(solid);
    }
    for (final solid in _inOrder(seen, eye)) {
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

  static void _show(_Solid solid, Lens lens, MineLight light, Triangles to) {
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

  static void _draw(
    Box box,
    Float64List at,
    Lens lens,
    MineLight light,
    Triangles to,
  ) {
    final eye = lens.shot.eye;
    for (var side = 0; side < 6; side++) {
      final corners = _sides[side];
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
      final pixels = box.skin.on(Side.values[side]);
      final air = MineLight.airOn(nx, ny, nz);
      for (var i = 0; i < 4; i++) {
        final c = corners[i] * 3;
        final x = at[c];
        final y = at[c + 1];
        final z = at[c + 2];
        final lantern = MineLight.lanternLamp.falls(x, y, z, nx, ny, nz);
        var gate = 0.0;
        if (light.gate > 0) {
          final (:share, :height) = MineLight.through(x, y, z);
          gate =
              share *
              light.under(height) *
              MineLight.gateLamp.falls(x, y, z, nx, ny, nz);
        }
        final emerald = light.emerald <= 0
            ? 0.0
            : MineLight.emeraldLamp.falls(x, y, z, nx, ny, nz);
        double lit(double got) => got + (1 - got) * box.shines;
        to.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          i == 0 || i == 3 ? pixels.left + 0.02 : pixels.right - 0.02,
          i < 2 ? pixels.top + 0.02 : pixels.bottom - 0.02,
          lit(light.red(air, lantern, gate, emerald)),
          lit(light.green(air, lantern, gate, emerald)),
          lit(light.blue(air, lantern, gate, emerald)),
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
