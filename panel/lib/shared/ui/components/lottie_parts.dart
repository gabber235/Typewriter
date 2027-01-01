// The package shows no single layer to the outside, only whole drawings.
// ignore_for_file: implementation_imports
import "package:lottie/src/animation/content/content_group.dart";
import "package:lottie/src/model/content/shape_group.dart";
import "package:lottie/src/model/layer/layer.dart" show Layer, MatteType;
import "package:lottie/src/model/layer/shape_layer.dart";
import "package:lottie/src/value/keyframe.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Layer;

/// How far something else than the file moves a joint.
class JointMove {
  const JointMove({
    this.place = Offset.zero,
    this.turn = 0,
    this.size = const Offset(1, 1),
  });

  final Offset place;
  final double turn;
  final Offset size;
}

/// Draws a file of `tools/lottie`, which has named parts that move its layers.
///
/// Another part may cut in at any moment, see [cut]. Everything that moves then
/// leaves from where it was last drawn, so nothing ever jumps, whichever two
/// parts meet. It knows nothing about time: who draws it says at which frame of
/// which part it is.
///
/// What is on a layer never changes, only where the layer is. So it is drawn
/// once and kept, and a frame only moves it.
class LottieParts {
  LottieParts(LottieComposition file)
    : frameRate = file.frameRate,
      _bounds = file.bounds,
      _parts = {
        for (final marker in file.markers)
          marker.name: (from: marker.startFrame, frames: marker.durationFrames),
      } {
    final drawing = LottieDrawable(file, frameRate: FrameRate.max);
    for (final layer in file.layers) {
      _layers[layer.id] = _Layer(layer, drawing, _track);
    }
    for (final layer in _layers.values) {
      layer.parent = _layers[layer.file.parentId];
    }
    // The first one in the file lies on top. What only lets a part of another
    // one through comes right before it there, and is not drawn itself.
    _Layer? above;
    for (final layer in _layers.values) {
      if (layer.file.matteType == MatteType.add) {
        layer.window = above;
        _drawn.remove(above);
      }
      _drawn.add(layer);
      above = layer;
    }
    _drawn.removeWhere((layer) => !layer.hasShapes);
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

  /// Those with something to see, from the top down.
  final _drawn = <_Layer>[];
  final Map<String, ({double from, double frames})> _parts;
  final Rectangle<int> _bounds;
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

  /// Draws everything where it is, with the [joints] that something else moves.
  void draw(
    Canvas canvas,
    Size size, {
    Map<String, JointMove> joints = const {},
  }) {
    final wide = _bounds.width.toDouble();
    final high = _bounds.height.toDouble();
    final scale = min(size.width / wide, size.height / high);
    canvas
      ..save()
      ..translate(
        (size.width - wide * scale) / 2,
        (size.height - high * scale) / 2,
      )
      ..scale(scale)
      ..clipRect(Rect.fromLTWH(0, 0, wide, high));
    for (final layer in _layers.values) {
      layer.placed = false;
    }
    for (final layer in _drawn.reversed) {
      layer.draw(canvas, joints);
    }
    canvas.restore();
  }

  /// How far [layer] is from where the first frame of the file has it, in
  /// the measures of the drawing. Something else can move along with it.
  Matrix4 movedFrom(String layer, {Map<String, JointMove> joints = const {}}) {
    final chain = [
      for (
        var at = _layers.values
            .where((it) => it.file.name == layer)
            .firstOrNull;
        at != null;
        at = at.parent
      )
        at,
    ];
    final now = _Place();
    final first = _Place();
    for (final it in chain.reversed) {
      it
        ..lieOn(now, now, joints[it.file.name] ?? const JointMove())
        ..lieOn(first, first, const JointMove(), atFirst: true);
    }
    return now.matrix..multiply(Matrix4.inverted(first.matrix));
  }

  void dispose() {
    for (final layer in _drawn) {
      layer.forget();
    }
  }

  /// Null for what holds still all the time.
  _Moving? _track(List<_Key> keys) {
    if (keys.length < 2) return null;
    final moving = _Moving(keys);
    _moving.add(moving);
    return moving;
  }
}

/// A layer of the file: what is on it, and how it lies on its parent.
class _Layer {
  factory _Layer(
    Layer file,
    LottieDrawable drawing,
    _Moving? Function(List<_Key> keys) track,
  ) {
    final moves = file.transform;
    (_Moving?, Offset) read(List<Keyframe<Object>>? keys, Offset rests) => (
      track([for (final key in keys ?? const <Keyframe<Object>>[]) _Key(key)]),
      keys == null || keys.isEmpty ? rests : _Key._read(keys.first.startValue),
    );
    return _Layer._(
      file: file,
      drawing: drawing,
      around: read(moves.anchorPoint?.keyframes, Offset.zero).$2,
      place: read(moves.position?.keyframes, Offset.zero),
      turn: read(moves.rotation?.keyframes, Offset.zero),
      size: read(moves.scale?.keyframes, const Offset(1, 1)),
      strength: read(moves.opacity?.keyframes, const Offset(100, 0)),
    );
  }

  _Layer._({
    required this.file,
    required this._drawing,
    required this._around,
    required this._place,
    required this._turn,
    required this._size,
    required this._strength,
  });

  final Layer file;
  final LottieDrawable _drawing;
  bool get hasShapes => file.shapes.isNotEmpty;

  late final _shapes = ContentGroup(
    _drawing,
    ShapeLayer(_drawing, file, _drawing.compositionLayer),
    ShapeGroup(null, file.shapes, hidden: false),
  )..setContents([], []);

  /// The edge of what is on it, and how much room that takes.
  late final Path _outline = _shapes.getPath();
  late final Rect _room = _shapes.getBounds(
    Matrix4.identity(),
    applyParents: false,
  );

  _Layer? parent;

  /// What this one is only seen through.
  _Layer? window;

  /// The point it turns and grows around.
  final Offset _around;
  final (_Moving?, Offset) _place;
  final (_Moving?, Offset) _turn;
  final (_Moving?, Offset) _size;
  final (_Moving?, Offset) _strength;

  /// Where it lies in the drawing, once it is [placed] in this frame.
  final _at = _Place();
  bool placed = false;

  static Offset _now((_Moving?, Offset) it, {bool atFirst = false}) =>
      switch (it.$1) {
        null => it.$2,
        final moving => atFirst ? moving.first : moving.drawn,
      };

  /// Puts [to] where this layer is when its parent is at [under].
  void lieOn(_Place under, _Place to, JointMove joint, {bool atFirst = false}) {
    final size = _now(_size, atFirst: atFirst);
    to.lie(
      under,
      at: _now(_place, atFirst: atFirst) + joint.place,
      turn: _now(_turn, atFirst: atFirst).dx + joint.turn,
      size: size.scale(joint.size.dx, joint.size.dy),
      around: _around,
    );
  }

  _Place _placeIn(Map<String, JointMove> joints) {
    if (placed) return _at;
    placed = true;
    lieOn(
      parent?._placeIn(joints) ?? _Place.page,
      _at,
      joints[file.name] ?? const JointMove(),
    );
    return _at;
  }

  Picture? _kept;

  /// How strong the kept one is, from 0 to 255. Each shape on a layer has the
  /// strength of the layer, so another strength is another drawing.
  int _keptStrength = 0;

  Picture _pictureAt(int strength) {
    if (_kept case final kept? when _keptStrength == strength) return kept;
    forget();
    final recorder = PictureRecorder();
    _shapes.draw(Canvas(recorder), Matrix4.identity(), parentAlpha: strength);
    _keptStrength = strength;
    return _kept = recorder.endRecording();
  }

  void forget() {
    _kept?.dispose();
    _kept = null;
  }

  void draw(Canvas canvas, Map<String, JointMove> joints) {
    final share = _now(_strength).dx.round().clamp(0, 100);
    final strength = (share / 100 * 255).toInt();
    if (strength == 0) return;
    final place = _placeIn(joints);
    if (place.isFlat) return;
    final window = this.window;
    final open = window?._outline.transform(window._placeIn(joints).storage);
    if (open != null) {
      final room = MatrixUtils.transformRect(place.matrix, _room);
      if (!room.overlaps(open.getBounds())) return;
    }
    canvas.save();
    if (open != null) canvas.clipPath(open);
    canvas
      ..transform(place.storage)
      ..drawPicture(_pictureAt(strength))
      ..restore();
  }
}

/// Where something lies on a flat page, and how it is turned and how large.
class _Place {
  /// The page itself.
  static final page = _Place();

  /// As a matrix in the order of [Matrix4], of which only six numbers change.
  final storage = Float64List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1;

  /// Whether it has no size, so there is nothing of it to see.
  bool get isFlat => storage[0] * storage[5] == storage[1] * storage[4];

  Matrix4 get matrix => Matrix4.fromFloat64List(Float64List.fromList(storage));

  /// Lies with the point [around] of its own [at] that place of [under].
  void lie(
    _Place under, {
    required Offset at,
    required double turn,
    required Offset size,
    required Offset around,
  }) {
    final angle = turn * pi / 180;
    final c = turn == 0 ? 1.0 : cos(angle);
    final s = turn == 0 ? 0.0 : sin(angle);
    final rightX = c * size.dx;
    final rightY = s * size.dx;
    final downX = -s * size.dy;
    final downY = c * size.dy;
    final x = at.dx - rightX * around.dx - downX * around.dy;
    final y = at.dy - rightY * around.dx - downY * around.dy;
    final a = under.storage[0];
    final b = under.storage[1];
    final d = under.storage[4];
    final e = under.storage[5];
    final left = under.storage[12];
    final top = under.storage[13];
    storage
      ..[0] = a * rightX + d * rightY
      ..[1] = b * rightX + e * rightY
      ..[4] = a * downX + d * downY
      ..[5] = b * downX + e * downY
      ..[12] = a * x + d * y + left
      ..[13] = b * x + e * y + top;
  }
}

/// A stretch of the timeline of one thing that moves.
class _Key {
  _Key(Keyframe<Object> file)
    : from = file.startFrame,
      _to = file.endFrame,
      _start = _read(file.startValue),
      _end = _read(file.endValue ?? file.startValue),
      _curve = file.interpolator;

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
