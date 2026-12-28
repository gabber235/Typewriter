import "dart:ui" show Rect;

import "package:typewriter_panel/typewriter_panel.dart" show cos, sin;

/// Where something is in the world: turned, scaled and then moved.
///
/// In the world x goes right, y goes up and z comes towards who looks at the
/// gate. One is the side of a block.
class Place {
  const Place._(
    this.xx,
    this.xy,
    this.xz,
    this.yx,
    this.yy,
    this.yz,
    this.zx,
    this.zy,
    this.zz,
    this.x,
    this.y,
    this.z,
  );

  /// Rolls around z, then nods around x, then turns around y.
  factory Place.at(
    double x,
    double y,
    double z, {
    double turn = 0,
    double nod = 0,
    double roll = 0,
    double wide = 1,
    double high = 1,
    double deep = 1,
  }) {
    final st = sin(turn);
    final ct = cos(turn);
    final sn = sin(nod);
    final cn = cos(nod);
    final sr = sin(roll);
    final cr = cos(roll);
    return Place._(
      (ct * cr + st * sn * sr) * wide,
      (st * sn * cr - ct * sr) * high,
      st * cn * deep,
      cn * sr * wide,
      cn * cr * high,
      -sn * deep,
      (ct * sn * sr - st * cr) * wide,
      (st * sr + ct * sn * cr) * high,
      ct * cn * deep,
      x,
      y,
      z,
    );
  }

  static const origin = Place._(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0);

  final double xx;
  final double xy;
  final double xz;
  final double yx;
  final double yy;
  final double yz;
  final double zx;
  final double zy;
  final double zz;
  final double x;
  final double y;
  final double z;

  /// What is at [inner] in here, in the world.
  Place operator *(Place inner) => Place._(
    xx * inner.xx + xy * inner.yx + xz * inner.zx,
    xx * inner.xy + xy * inner.yy + xz * inner.zy,
    xx * inner.xz + xy * inner.yz + xz * inner.zz,
    yx * inner.xx + yy * inner.yx + yz * inner.zx,
    yx * inner.xy + yy * inner.yy + yz * inner.zy,
    yx * inner.xz + yy * inner.yz + yz * inner.zz,
    zx * inner.xx + zy * inner.yx + zz * inner.zx,
    zx * inner.xy + zy * inner.yy + zz * inner.zy,
    zx * inner.xz + zy * inner.yz + zz * inner.zz,
    xx * inner.x + xy * inner.y + xz * inner.z + x,
    yx * inner.x + yy * inner.y + yz * inner.z + y,
    zx * inner.x + zy * inner.y + zz * inner.z + z,
  );

  Spot call(double px, double py, double pz) => Spot(
    x: xx * px + xy * py + xz * pz + x,
    y: yx * px + yy * py + yz * pz + y,
    z: zx * px + zy * py + zz * pz + z,
  );
}

/// A point in the world.
class Spot {
  const Spot({required this.x, required this.y, required this.z});

  final double x;
  final double y;
  final double z;
}

/// The sides of a box, seen by who it faces: its front is towards z.
enum Side { front, back, left, right, top, bottom }

/// What the sides of a box look like: a place in the picture with all pixels.
class Skin {
  const Skin(
    this.front, {
    this._back,
    this._left,
    this._right,
    this._top,
    this._bottom,
  });

  final Rect front;
  final Rect? _back;
  final Rect? _left;
  final Rect? _right;
  final Rect? _top;
  final Rect? _bottom;

  Rect on(Side side) => switch (side) {
    Side.front => front,
    Side.back => _back ?? front,
    Side.left => _left ?? front,
    Side.right => _right ?? _left ?? front,
    Side.top => _top ?? front,
    Side.bottom => _bottom ?? _top ?? front,
  };
}

/// One box, in sixteenths of a block around the joint that carries it.
class Box {
  Box(
    this.x,
    this.y,
    this.z,
    this.wide,
    this.high,
    this.deep,
    this.skin, {
    this.shines = 0,
    this.stuck = const [],
  });

  /// The middle of its bottom.
  double x;
  double y;
  double z;
  double wide;
  double high;
  double deep;
  Skin skin;

  /// How much it gives light instead of getting it, up to one.
  double shines;

  /// How far it leans to the side, around its own middle.
  double tilt = 0;

  /// Thin things on its sides, such as eyes, that are always drawn over it.
  final List<Box> stuck;

  bool shown = true;
}

/// A part of a figure that turns around one point and carries other parts.
class Joint {
  Joint({
    this.x = 0,
    this.y = 0,
    this.z = 0,
    this.turn = 0,
    this.boxes = const [],
    this.joints = const [],
  });

  /// Where it is on the joint that carries it, in sixteenths of a block.
  double x;
  double y;
  double z;
  double turn;
  double nod = 0;
  double roll = 0;
  double wide = 1;
  double high = 1;
  double deep = 1;
  bool shown = true;

  final List<Box> boxes;
  final List<Joint> joints;

  /// Its size, the same in every direction.
  void resize(double size) => wide = high = deep = size;

  /// Shows every box in it at its place in the world.
  void visit(Place carrier, void Function(Box box, Place place) show) {
    if (!shown || wide == 0 || high == 0 || deep == 0) return;
    final place =
        carrier *
        Place.at(
          x / 16,
          y / 16,
          z / 16,
          turn: turn,
          nod: nod,
          roll: roll,
          wide: wide,
          high: high,
          deep: deep,
        );
    for (final box in boxes) {
      if (box.shown) show(box, place);
    }
    for (final joint in joints) {
      joint.visit(place, show);
    }
  }
}
