import "package:typewriter_panel/typewriter_panel.dart";

/// Draws a file of `tools/lottie`, which has named parts that move its layers.
///
/// Another part may cut in at any moment, see [cut]. Everything that moves then
/// leaves from where it was last drawn, so nothing ever jumps, whichever two
/// parts meet. It knows nothing about time: who draws it says at which frame of
/// which part it is.
class LottieParts {
  /// The [joints] get their place from the panel instead of from the file.
  LottieParts(
    LottieComposition file, {
    List<ValueDelegate<Object>> joints = const [],
  }) : frameRate = file.frameRate,
       _parts = {
         for (final marker in file.markers)
           marker.name: (
             from: marker.startFrame,
             frames: marker.durationFrames,
           ),
       },
       _drawing = LottieDrawable(file, frameRate: FrameRate.max) {
    final values = [...joints];
    for (final layer in file.layers) {
      final path = [layer.name];
      final moves = layer.transform;
      final place = _track([
        for (final key in moves.position?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      final size = _track([
        for (final key in moves.scale?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      final turn = _track([
        for (final key in moves.rotation?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      final strength = _track([
        for (final key in moves.opacity?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      Offset? still(Iterable<Object?>? starts) => switch (starts?.firstOrNull) {
        final start? => _Key._read(start),
        null => null,
      };
      _layers[layer.id] = _Layer(
        name: layer.name,
        parent: layer.parentId,
        around:
            still(moves.anchorPoint?.keyframes.map((it) => it.startValue)) ??
            Offset.zero,
        place: (
          place,
          still(moves.position?.keyframes.map((it) => it.startValue)) ??
              Offset.zero,
        ),
        turn: (
          turn,
          still(moves.rotation?.keyframes.map((it) => it.startValue)) ??
              Offset.zero,
        ),
        size: (
          size,
          still(moves.scale?.keyframes.map((it) => it.startValue)) ??
              const Offset(1, 1),
        ),
      );
      values.addAll([
        // The drawing itself stays on its first frame, and does not ask where a
        // layer is while it holds still. A joint of its own takes it from there.
        if (place != null)
          ValueDelegate.transformPosition([
            "carry ${layer.name}",
          ], callback: (_) => place.drawn - place.first),
        if (size != null)
          ValueDelegate.transformScale(path, callback: (_) => size.drawn),
        if (turn != null)
          ValueDelegate.transformRotation(path, callback: (_) => turn.drawn.dx),
        if (strength != null)
          ValueDelegate.transformOpacity(
            path,
            callback: (_) => strength.drawn.dx.round().clamp(0, 100),
          ),
      ]);
    }
    _drawing.delegates = LottieDelegates(values: values);
  }

  /// How long a part that cuts in takes to let go of the one before, in seconds.
  static const easesFor = 0.42;

  /// How much is left of the way to go after so many seconds, from 1 to 0. It
  /// sets off gently and gets there without swinging past it.
  static double _left(double since) {
    if (since >= easesFor) return 0;
    const pull = 20.0;
    return (1 + pull * since) * exp(-pull * since);
  }

  final double frameRate;

  /// The layers of the file, by their number in it.
  final _layers = <int, _Layer>{};
  final Map<String, ({double from, double frames})> _parts;
  final LottieDrawable _drawing;
  final _moving = <_Moving>[];

  bool has(String part) => _parts.containsKey(part);

  /// The frame of the file a part starts at.
  double startOf(String part) => _parts[part]!.from;

  /// How many frames a part lasts.
  double framesOf(String part) => _parts[part]!.frames;

  /// Lets everything leave from where it was last.
  void cut() => _cutting(true);

  /// Takes everything to its own place at once.
  void settle() => _cutting(false);

  void _cutting(bool cut) {
    for (final moving in _moving) {
      moving.cut = cut;
    }
  }

  /// Puts everything where [frame] of [part] has it, [since] seconds after the
  /// last [cut].
  ///
  /// The [extra] part adds how far it moves everything from how that rests at
  /// its first frame.
  void goTo({
    required String part,
    required double frame,
    required double since,
    ({String part, double frame})? extra,
  }) {
    final left = _left(since);
    final at = startOf(part) + frame;
    final rest = extra == null ? 0.0 : startOf(extra.part);
    for (final moving in _moving) {
      moving.go(
        at,
        left,
        extra: extra == null ? null : (rest: rest, frame: rest + extra.frame),
      );
    }
  }

  /// Draws everything where it is.
  void draw(Canvas canvas, Size size) =>
      _drawing.draw(canvas, Offset.zero & size, fit: BoxFit.contain);

  /// How far [layer] is from where the first frame of the file has it, in
  /// the measures of the drawing. Something else can move along with it.
  ///
  /// The [joints] are the ones that the panel moves. They rest at nothing.
  Matrix4 movedFrom(
    String layer, {
    Map<String, ({Offset place, double turn})> joints = const {},
  }) {
    final now = _placeOf(layer, joints);
    final first = _placeOf(layer, null);
    return now..multiply(Matrix4.inverted(first));
  }

  /// Without [joints] it is the first frame.
  Matrix4 _placeOf(
    String layer,
    Map<String, ({Offset place, double turn})>? joints,
  ) {
    final chain = <_Layer>[];
    for (
      var at = _layers.values.where((it) => it.name == layer).firstOrNull;
      at != null;
      at = _layers[at.parent]
    ) {
      chain.add(at);
    }
    Offset of((_Moving?, Offset) it) => switch (it.$1) {
      null => it.$2,
      final moving => joints == null ? moving.first : moving.drawn,
    };
    final place = Matrix4.identity();
    for (final it in chain.reversed) {
      final joint = joints?[it.name];
      final at = of(it.place) + (joint?.place ?? Offset.zero);
      final turn = of(it.turn).dx + (joint?.turn ?? 0);
      final size = of(it.size);
      place
        ..translateByDouble(at.dx, at.dy, 0, 1)
        ..rotateZ(turn * pi / 180)
        ..scaleByDouble(size.dx, size.dy, 1, 1)
        ..translateByDouble(-it.around.dx, -it.around.dy, 0, 1);
    }
    return place;
  }

  /// Null for what holds still all the time.
  _Moving? _track(List<_Key> keys) {
    if (keys.length < 2) return null;
    final moving = _Moving(keys);
    _moving.add(moving);
    return moving;
  }
}

/// How a layer lies on its parent. Each comes with where it is without moving.
@immutable
class _Layer {
  const _Layer({
    required this.name,
    required this.parent,
    required this.around,
    required this.place,
    required this.turn,
    required this.size,
  });

  final String name;
  final int? parent;

  /// The point it turns and grows around.
  final Offset around;
  final (_Moving?, Offset) place;
  final (_Moving?, Offset) turn;
  final (_Moving?, Offset) size;
}

/// A stretch of the timeline of one thing that moves.
class _Key {
  _Key(this.from, this._to, Object? start, Object? end, this._curve)
    : _start = _read(start),
      _end = _read(end ?? start);

  final double from;
  final double? _to;
  final Offset _start;
  final Offset _end;
  final Curve? _curve;

  /// A single number becomes the first of two.
  static Offset _read(Object? value) => switch (value) {
    final Offset both => both,
    final num one => Offset(one.toDouble(), 0),
    _ => throw ArgumentError.value(value, "value", "cannot move"),
  };

  Offset at(double frame) {
    final (to, curve) = (_to, _curve);
    if (to == null || curve == null || _start == _end) return _start;
    final along = ((frame - from) / (to - from)).clamp(0.0, 1.0);
    return Offset.lerp(_start, _end, curve.transform(along))!;
  }
}

/// One thing that moves. When another part cuts in, it leaves from where it was
/// drawn last and lets go of that distance bit by bit.
class _Moving {
  _Moving(this._keys);

  final List<_Key> _keys;
  bool cut = false;

  /// Where it is drawn now. What only moves in one direction uses the first of
  /// the two.
  Offset drawn = Offset.zero;

  /// Where it is on the first frame of the file.
  late final Offset first = _at(0);

  Offset? _eased;
  Offset _distance = Offset.zero;

  /// Goes to [frame] with [left] of the distance to go, from 1 to 0, and adds
  /// how far [extra] moves it from where that rests.
  void go(double frame, double left, {({double rest, double frame})? extra}) {
    final place = _at(frame);
    if (cut) {
      _distance = (_eased ?? place) - place;
      cut = false;
    }
    final eased = _eased = place + _distance * left;
    drawn = extra == null ? eased : eased + _at(extra.frame) - _at(extra.rest);
  }

  /// Where the file wants it at [frame].
  Offset _at(double frame) {
    var (low, high) = (0, _keys.length - 1);
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      _keys[middle].from <= frame ? low = middle : high = middle - 1;
    }
    return _keys[low].at(frame);
  }
}
