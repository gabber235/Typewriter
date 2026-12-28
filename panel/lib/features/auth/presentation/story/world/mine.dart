import "package:typewriter_panel/features/auth/presentation/story/world/lens.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/light.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/pixels.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// One visible side of a block of the mine, with the light that can reach its
/// corners. Only how strong each light is changes while the story goes on.
class _Face {
  _Face(this.pixels, this.x, this.y, this.z);

  final Rect pixels;

  /// The middle of its block.
  final double x;
  final double y;
  final double z;

  static const parts = 10;

  /// For each corner: its place, the air, the lantern, the light of the gate,
  /// how high that comes through, the emerald, and which pixel it shows.
  final corners = Float64List(4 * parts);
  double nx = 0;
  double ny = 0;
  double nz = 0;
  double far = 0;
}

/// Which part of the mine to draw. The door of the gate is between the two.
enum MinePart { chamber, front }

/// The mine itself: every block that never moves.
class Mine {
  Mine(this._pixels) {
    _dig();
    _wall();
  }

  static const _left = -12;
  static const _right = 13;
  static const _front = 12;
  static const _high = 8;

  final Pixels _pixels;
  final _blocks = <int, String>{};
  final _faces = {for (final part in MinePart.values) part: <_Face>[]};

  static int _key(int x, int y, int z) =>
      (x + 32) << 12 | (y + 32) << 6 | (z + 32);

  void _set(int x, int y, int z, String pixels) =>
      _blocks[_key(x, y, z)] = pixels;
  bool _has(int x, int y, int z) => _blocks.containsKey(_key(x, y, z));

  static double _dice(int x, int y, int z) {
    final n = (x * 7349 + y * 9157 + z * 6151 + 99991) & 0xFFFFF;
    return ((n ^ (n >> 7)) * 1597 & 0xFFFF) / 0xFFFF;
  }

  static String _rock(int x, int y, int z) =>
      "rock ${(_dice(x, y, z) * 4).floor() % 4}";

  void _dig() {
    for (var x = _left; x < _right; x++) {
      for (var z = 0; z < _front; z++) {
        _set(x, -1, z, "ground ${(_dice(x, 0, z) * 3).floor() % 3}");
      }
      for (var y = 0; y < _high; y++) {
        final gate = x >= -2 && x < 2 && y < 4;
        if (!gate) {
          // The hewn stones of the gate, and the rock around them.
          final hewn = x >= -4 && x < 4 && y < 6;
          _set(x, y, -1, hewn ? "brick ${(x + y).abs() % 2}" : _rock(x, y, -1));
          _set(x, y, -2, hewn ? "brick ${(x + y).abs() % 2}" : _rock(x, y, -2));
        }
        // Rock comes out of the wall further from the gate.
        final out = max(0, max(-x - 5, x - 5)) * 0.24 + max(0, y - 5) * 0.4;
        for (var z = 0; z < 4; z++) {
          if (x.clamp(-4, 3) != x || y > 5) {
            if (out - z * 0.42 > _dice(x, y, z + 3) * 0.8 + 0.12) {
              _set(x, y, z, _rock(x, y, z));
            } else {
              break;
            }
          }
        }
      }
    }
    // The chamber behind the gate.
    for (var z = -11; z < -2; z++) {
      for (var x = -6; x < 6; x++) {
        for (var y = -1; y < 7; y++) {
          final inside =
              x >= -4 &&
              x < 4 &&
              y >= 0 &&
              y < 6 &&
              z > -11 + (x.abs() > 2 ? 1 : 0);
          if (inside) continue;
          _set(
            x,
            y,
            z,
            y == -1
                ? "ground ${(_dice(x, 0, z) * 3).floor() % 3}"
                : _rock(x, y, z),
          );
        }
      }
    }
    for (var x = -2; x < 2; x++) {
      for (var z = -2; z < 0; z++) {
        _set(x, -1, z, "brick ${(x + z).abs() % 2}");
      }
    }
  }

  void _wall() {
    // For each side: outwards, along the pixels to the right, and down.
    const sides = [
      (0, 0, 1, 1, 0, 0, 0, -1, 0),
      (0, 0, -1, -1, 0, 0, 0, -1, 0),
      (-1, 0, 0, 0, 0, 1, 0, -1, 0),
      (1, 0, 0, 0, 0, -1, 0, -1, 0),
      (0, 1, 0, 1, 0, 0, 0, 0, 1),
      (0, -1, 0, 1, 0, 0, 0, 0, -1),
    ];
    for (final MapEntry(:key, value: pixels) in _blocks.entries) {
      final x = (key >> 12) - 32;
      final y = (key >> 6 & 63) - 32;
      final z = (key & 63) - 32;
      final part = z < -2 ? MinePart.chamber : MinePart.front;
      for (final (nx, ny, nz, rx, ry, rz, dx, dy, dz) in sides) {
        if (_has(x + nx, y + ny, z + nz)) continue;
        // Nobody ever sees the outside of the mine.
        if (y == -1 && ny != 1) continue;
        if (y == _high - 1 && ny == 1) continue;
        if (part == MinePart.chamber &&
            (z == -11 && nz == -1 ||
                x == -6 && nx == -1 ||
                x == 5 && nx == 1 ||
                y == 6 && ny == 1)) {
          continue;
        }
        if (z == -2 && nz == -1 && (x < -6 || x > 5 || y > 6)) continue;
        if (x == _left && nx == -1 || x == _right - 1 && nx == 1) continue;
        if (z == _front - 1 && nz == 1) continue;
        final face = _Face(_pixels[pixels], x + 0.5, y + 0.5, z + 0.5)
          ..nx = nx.toDouble()
          ..ny = ny.toDouble()
          ..nz = nz.toDouble();
        final tint = 0.93 + _dice(x + 5, y, z + 1) * 0.14;
        for (final (i, (r, d)) in const [
          (-1, -1),
          (1, -1),
          (1, 1),
          (-1, 1),
        ].indexed) {
          final px = x + 0.5 + (nx + rx * r + dx * d) / 2;
          final py = y + 0.5 + (ny + ry * r + dy * d) / 2;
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
          final shade = (1 - around * 0.19) * tint;
          final (:share, :height) = MineLight.through(px, py, pz);
          final at = i * _Face.parts;
          face.corners
            ..[at] = px
            ..[at + 1] = py
            ..[at + 2] = pz
            ..[at + 3] = MineLight.airOn(face.nx, face.ny, face.nz) * shade
            ..[at + 4] =
                MineLight.lanternLamp.falls(
                  px,
                  py,
                  pz,
                  face.nx,
                  face.ny,
                  face.nz,
                ) *
                shade
            ..[at + 5] =
                share *
                MineLight.gateLamp.falls(
                  px,
                  py,
                  pz,
                  face.nx,
                  face.ny,
                  face.nz,
                ) *
                shade
            ..[at + 6] = height
            ..[at + 7] =
                MineLight.emeraldLamp.falls(
                  px,
                  py,
                  pz,
                  face.nx,
                  face.ny,
                  face.nz,
                ) *
                shade
            ..[at + 8] = r < 0
                ? face.pixels.left + 0.02
                : face.pixels.right - 0.02
            ..[at + 9] = d < 0
                ? face.pixels.top + 0.02
                : face.pixels.bottom - 0.02;
        }
        _faces[part]!.add(face);
      }
    }
  }

  void draw(MinePart part, Lens lens, MineLight light, Triangles to) {
    final eye = lens.shot.eye;
    final faces = _faces[part]!;
    final seen = <_Face>[];
    for (final face in faces) {
      final at = face.corners;
      if (face.nx * (eye.x - at[0]) +
              face.ny * (eye.y - at[1]) +
              face.nz * (eye.z - at[2]) <=
          0) {
        continue;
      }
      final away = lens.away(face.x, face.y, face.z);
      if (away < -1) continue;
      final dx = eye.x - face.x;
      final dy = eye.y - face.y;
      final dz = eye.z - face.z;
      face.far = dx * dx + dy * dy + dz * dz;
      seen.add(face);
    }
    seen.sort((a, b) => b.far.compareTo(a.far));
    for (final face in seen) {
      final at = face.corners;
      for (var i = 0; i < 4; i++) {
        final c = i * _Face.parts;
        final x = at[c];
        final y = at[c + 1];
        final z = at[c + 2];
        final air = at[c + 3];
        final lantern = at[c + 4];
        final emerald = at[c + 7];
        final gate = at[c + 5] * light.under(at[c + 6]);
        to.corner(
          i,
          lens.right(x, y, z),
          lens.up(x, y, z),
          lens.away(x, y, z),
          at[c + 8],
          at[c + 9],
          light.red(air, lantern, gate, emerald),
          light.green(air, lantern, gate, emerald),
          light.blue(air, lantern, gate, emerald),
        );
      }
      to.side(lens);
    }
  }
}
