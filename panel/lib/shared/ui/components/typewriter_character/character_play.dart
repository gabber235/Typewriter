import "package:typewriter_panel/typewriter_panel.dart";

/// Plays the parts of the character's file, and draws it.
///
/// The file names its parts after the values of [TypewriterAct]. An act has a
/// part it does once, one it goes on with as long as it takes, or both. After an
/// act that does not go on it is idle.
///
/// Another act may cut in at any moment. Everything that moves then leaves from
/// where it was last drawn, so nothing ever jumps, whichever two acts meet. All
/// it knows about time is what [advance] tells.
class CharacterPlay extends ChangeNotifier {
  CharacterPlay(LottieComposition file)
    : _parts = {
        for (final marker in file.markers)
          marker.name: (from: marker.startFrame, frames: marker.durationFrames),
      },
      _frameRate = file.frameRate,
      _character = LottieDrawable(file, frameRate: FrameRate.max) {
    final values = <ValueDelegate<Object>>[
      for (final MapEntry(key: joint, value: reach) in _reaches.entries)
        ValueDelegate.transformPosition([
          joint,
        ], callback: (_) => Offset(reach.dx * _gaze.dx, reach.dy * _gaze.dy)),
      ValueDelegate.transformRotation([
        "lookLean",
      ], callback: (_) => 1.3 * _gaze.dx),
    ];
    for (final layer in file.layers) {
      final path = [layer.name];
      final moves = layer.transform;
      final place = _Moving.of([
        for (final key in moves.position?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      final size = _Moving.of([
        for (final key in moves.scale?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      final turn = _Moving.of([
        for (final key in moves.rotation?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      final strength = _Moving.of([
        for (final key in moves.opacity?.keyframes ?? const [])
          _Key(
            key.startFrame,
            key.endFrame,
            key.startValue,
            key.endValue,
            key.interpolator,
          ),
      ]);
      _moving.addAll([place, size, turn, strength].nonNulls);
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
    _character.delegates = LottieDelegates(values: values);
  }

  /// How far each joint follows the gaze. What is near moves along with it,
  /// what is far moves against it.
  static const _reaches = {
    "lookFace": Offset(15, 9),
    "lookVisor": Offset(8, 5),
    "lookShades": Offset(12, 7),
    "lookCarriage": Offset(-7, -3),
  };

  /// How long an act that cuts in takes to let go of the one before.
  static const _easesFor = 0.28;

  /// The longest step it takes at once, after a time without frames.
  static const _longestStep = 0.1;

  final LottieDrawable _character;
  final Map<String, ({double from, double frames})> _parts;
  final double _frameRate;
  final _moving = <_Moving>[];

  TypewriterAct _act = TypewriterAct.idle;
  late String _part = _rest;

  /// The frame of [_part] it is at.
  double _frame = 0;

  /// The frame of the hop it is at, or null when it is not pressed.
  double? _hop;

  /// The seconds since [_part] cut in.
  double _since = _easesFor;
  bool _still = false;
  Offset _gaze = Offset.zero;

  /// Where its eyes turn to, at most 1 away from ahead.
  Offset lookingAt = Offset.zero;

  /// The part [_act] starts with.
  String get _opening => _parts.containsKey(_act.name) ? _act.name : _rest;

  /// The part it goes on with after that, for as long as it takes.
  String get _rest {
    final on = "${_act.name} on";
    return _parts.containsKey(on) ? on : "${TypewriterAct.idle.name} on";
  }

  /// Whether it holds one pose that says what it does, instead of moving.
  bool get still => _still;
  set still(bool still) {
    if (_still == still) return;
    _still = still;
    still ? _pose() : _start(_rest);
  }

  void perform(TypewriterAct act) {
    if (_act == act) return;
    _act = act;
    _still ? _pose() : _start(_opening);
  }

  /// Makes it hop, on top of what it does. It finishes what it does only once
  /// first.
  void press() {
    if (!_still && _part == _rest) _hop ??= 0;
  }

  void advance(Duration time) {
    if (_still) return;
    final seconds = min(
      time.inMicroseconds / Duration.microsecondsPerSecond,
      _longestStep,
    );
    _since += seconds;
    _gaze = Offset.lerp(_gaze, lookingAt, 1 - exp(-9 * seconds))!;
    if (_hop case final hop?) {
      final next = hop + seconds * _frameRate;
      _hop = next < _parts[_poke]!.frames ? next : null;
    }
    _frame += seconds * _frameRate;
    final over = _frame - _parts[_part]!.frames;
    if (over >= 0) {
      if (_part != _rest) _start(_rest);
      _frame = over;
    }
    notifyListeners();
  }

  void draw(Canvas canvas, Size size) {
    final left = 1 - Curves.easeOutCubic.transform(min(1, _since / _easesFor));
    final frame = _parts[_part]!.from + _frame;
    final poke = _parts[_poke]!.from;
    for (final moving in _moving) {
      moving.go(frame, left, poke: poke, hop: _hop);
    }
    _character.draw(canvas, Offset.zero & size, fit: BoxFit.contain);
  }

  static const _poke = "poke";

  void _start(String part) {
    _part = part;
    _frame = 0;
    _since = 0;
    for (final moving in _moving) {
      moving.cut = true;
    }
    notifyListeners();
  }

  void _pose() {
    final pose = _parts["${_act.name} still"]!.from;
    _part = _rest;
    _frame = pose - _parts[_rest]!.from;
    _hop = null;
    _since = _easesFor;
    _gaze = lookingAt = Offset.zero;
    for (final moving in _moving) {
      moving.cut = false;
    }
    notifyListeners();
  }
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
  _Moving._(this._keys);

  /// Null for what holds still all the time.
  static _Moving? of(List<_Key> keys) =>
      keys.length < 2 ? null : _Moving._(keys);

  final List<_Key> _keys;
  bool cut = false;

  /// Where it is drawn now. What only moves in one direction uses the first of
  /// the two.
  Offset drawn = Offset.zero;

  /// Where it is on the first frame of the file.
  late final Offset first = _at(0);

  Offset? _eased;
  Offset _distance = Offset.zero;

  /// Goes to [frame] with [left] of the distance to go, from 1 to 0. A [hop]
  /// adds how far that moves it from how it rests at [poke].
  void go(double frame, double left, {required double poke, double? hop}) {
    final place = _at(frame);
    if (cut) {
      _distance = (_eased ?? place) - place;
      cut = false;
    }
    final eased = _eased = place + _distance * left;
    drawn = hop == null ? eased : eased + _at(poke + hop) - _at(poke);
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
