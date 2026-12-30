part of "../story.dart";

/// Trees, built out of blocks as they grow in the game.
extension Trees on Blocks {
  /// A spruce of that height, with a skirt of leaves that gets wider and
  /// narrower.
  void spruce(int x, int y, int z, {int high = 7}) {
    for (var up = 0; up < high - 1; up++) {
      set(x, y + up, z, "spruce log");
    }
    for (var up = 2; up <= high; up++) {
      final from = high - up;
      final wide = from == 0 ? 0 : (from.isOdd ? 1 : 2);
      _ring(x, y + up, z, wide, "spruce leaves", corners: false);
    }
  }

  /// A slender birch with a round top.
  void birch(int x, int y, int z, {int high = 6}) {
    for (var up = 0; up < high; up++) {
      set(x, y + up, z, "birch log");
    }
    for (final (up, wide) in [
      (high - 2, 2),
      (high - 1, 2),
      (high, 1),
      (high + 1, 1),
    ]) {
      _ring(x, y + up, z, wide, "birch leaves", corners: up == high);
    }
  }

  void _ring(
    int x,
    int y,
    int z,
    int wide,
    String leaves, {
    required bool corners,
  }) {
    for (var dx = -wide; dx <= wide; dx++) {
      for (var dz = -wide; dz <= wide; dz++) {
        final corner = wide > 0 && dx.abs() == wide && dz.abs() == wide;
        if (corner && !corners) continue;
        if (!_has(x + dx, y, z + dz)) set(x + dx, y, z + dz, leaves);
      }
    }
  }
}
