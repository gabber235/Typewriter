part of "../story.dart";

/// How a picture differs from its shot: how much smaller everything in it is,
/// and how far it is moved.
class Frame {
  const Frame(this.closer, this.by);

  final double closer;
  final Offset by;
}

/// Keeps everybody who matters inside the part of the picture that is really
/// seen, whatever its shape. A shot says where to look, a scene says
/// [Scene.whoMatters], and this moves the picture and goes further back until
/// they fit.
///
/// It looks a little ahead and back, so the picture is already right when
/// somebody comes and never moves at once. While the player is asked it stands
/// still and has room for what follows either answer, for an answer skips the
/// rest of the wait.
class Framing {
  Framing(this._scene);

  final Scene _scene;

  /// How often in a second it looks where everybody is.
  static const _rate = 30;

  /// How many of those looks it takes to go from one frame to another.
  static const _reach = 18;

  /// Every shot gets at least this much air.
  static const _closest = 0.92;

  /// Further back nobody can be told from anybody else.
  static const _furthest = 0.5;

  /// How much of the room that is left on one side goes to the other.
  static const _balance = 0.35;

  final _looks = <(int, int), _Extent>{};
  final _frames = <(int, int), Frame>{};
  Frame? _asking;
  Rect _stage = Rect.zero;
  Rect _inside = Rect.zero;

  /// The frame for one moment on a [stage] of which only what is [inside] is
  /// surely seen.
  Frame at(Take take, {required Rect stage, required Rect inside}) {
    if (stage != _stage || inside != _inside) {
      _stage = stage;
      _inside = inside;
      _frames.clear();
      _asking = null;
    }
    final now = take.at * _rate;
    var weights = 0.0;
    var closer = 0.0;
    var by = Offset.zero;
    // Each frame fits everybody who is seen as long as it counts, so what is
    // between them does as well.
    for (var i = (now - _reach).ceil(); i <= now + _reach; i++) {
      final weight = 1 + cos((i - now) / _reach * pi);
      final frame = _frameAt(i, take.chosen);
      weights += weight;
      closer += frame.closer * weight;
      by += frame.by * weight;
    }
    return Frame(closer / weights, by / weights);
  }

  Frame _frameAt(int look, int chosen) {
    const around = _reach + 1;
    if (_scene.tale.question case final question?) {
      final from = (question.from * _rate).floor() - _reach;
      final until = (question.until * _rate).ceil() + _reach;
      if (look >= from && look <= until) {
        return _asking ??= _fit([
          for (var answer = 0; answer < question.answers.length; answer++)
            for (var i = from - around; i <= until + around; i++)
              _lookAt(i, answer),
        ]);
      }
    }
    return _frames[(look, chosen)] ??= _fit([
      for (var i = look - around; i <= look + around; i++) _lookAt(i, chosen),
    ]);
  }

  /// The largest frame in which all of them are inside.
  Frame _fit(List<_Extent> extents) {
    var all = Rect.zero;
    var any = false;
    var titled = 0.0;
    for (final extent in extents) {
      final seen = extent.on(_stage.size);
      if (seen == null) continue;
      all = any ? all.expandToInclude(seen) : seen;
      any = true;
      titled = max(titled, extent.titled);
    }
    if (!any) return const Frame(_closest, Offset.zero);
    final room = Rect.fromLTRB(
      _inside.left,
      max(_inside.top, _stage.top + _stage.height * titled),
      _inside.right,
      _inside.bottom,
    ).shift(-_stage.center);
    final closer = min(
      min(room.width / all.width, room.height / all.height),
      _closest,
    ).clamp(_furthest, _closest);
    // No further than it must, and then a part of the way to their middle.
    double move(double low, double high) {
      final middle = (low + high) / 2;
      return low > high ? middle : _mix(0.0.clamp(low, high), middle, _balance);
    }

    return Frame(
      closer,
      Offset(
        move(room.left - all.left * closer, room.right - all.right * closer),
        move(room.top - all.top * closer, room.bottom - all.bottom * closer),
      ),
    );
  }

  _Extent _lookAt(int look, int chosen) => _looks[(look, chosen)] ??= () {
    final at = max(0, look) / _rate;
    final take = Take(at: at, life: at, chosen: chosen);
    _scene.play(take);
    return _Extent.of(
      _scene.shot,
      _scene.whoMatters(take),
      titled: _scene.titled(take),
    );
  }();
}

/// How far some of them reach in the picture of a shot, for each step away from
/// it.
class _Extent {
  const _Extent(this._shot, this._reaches, this.titled);

  factory _Extent.of(
    Shot shot,
    Iterable<Thing> things, {
    required double titled,
  }) {
    final lens = Lens(shot, size: Size.zero, middle: Offset.zero);
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    for (final thing in things) {
      if (!thing.shown) continue;
      thing.eachCorner((spot) {
        final far = max(Lens.near, lens.away(spot.x, spot.y, spot.z));
        final x = lens.right(spot.x, spot.y, spot.z) / far;
        final y = -lens.up(spot.x, spot.y, spot.z) / far;
        left = min(left, x);
        right = max(right, x);
        top = min(top, y);
        bottom = max(bottom, y);
      });
    }
    return _Extent(
      shot,
      left > right ? null : Rect.fromLTRB(left, top, right, bottom),
      titled,
    );
  }

  final Shot _shot;
  final Rect? _reaches;
  final double titled;

  /// Where they are from the middle of a picture of that size.
  Rect? on(Size size) {
    if (_reaches case final reaches?) {
      final zoom = _shot.zoomOn(size);
      return Rect.fromLTRB(
        reaches.left * zoom,
        reaches.top * zoom,
        reaches.right * zoom,
        reaches.bottom * zoom,
      );
    }
    return null;
  }
}
