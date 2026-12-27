import "package:typewriter_panel/typewriter_panel.dart";

/// What the [TypewriterCharacter] is doing.
enum TypewriterAct {
  /// It breathes and looks around.
  idle,

  /// It types until something else happens.
  loading,

  /// It celebrates once, and is [idle] after.
  succeeded,

  /// One of its keys jumps out, and it stays sad.
  failed,
}

/// Plays the parts of the character's file, and draws it.
///
/// Another part may cut in at any moment. Everything that moves then leaves
/// from where it was last drawn, so nothing ever jumps. All it knows about time
/// is what [advance] tells.
class CharacterPlay extends ChangeNotifier {
  CharacterPlay(LottieComposition file)
    : _parts = {
        for (final marker in file.markers)
          marker.name: (from: marker.startFrame, frames: marker.durationFrames),
      },
      _frames = file.durationFrames,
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
    // For all but a position, the player hands over the eased progress as
    // `linearKeyframeProgress` and the other way around.
    for (final layer in file.layers) {
      final path = [layer.name];
      final moves = layer.transform;
      if (moves.position case final place? when !place.isStatic) {
        final keys = place.keyframes;
        Offset wanted() {
          final key = keys.lastWhere(
            (key) => key.startFrame <= _fileFrame,
            orElse: () => keys.first,
          );
          final (end, frame) = (key.endValue, key.endFrame);
          if (end == null || frame == null) return key.startValue!;
          final along =
              (_fileFrame - key.startFrame) / (frame - key.startFrame);
          return Offset.lerp(
            key.startValue,
            end,
            key.interpolator?.transform(along.clamp(0, 1)) ?? 0,
          )!;
        }

        final ease = _ease();
        // The player does not ask where a layer goes while it holds still, so
        // the distance hangs on a joint of its own.
        values.add(
          ValueDelegate.transformPosition(
            ["carry ${layer.name}"],
            callback: (_) {
              final place = wanted();
              return ease.through(place) - place;
            },
          ),
        );
      }
      if (moves.scale case final size? when !size.isStatic) {
        final ease = _ease();
        values.add(
          ValueDelegate.transformScale(
            path,
            callback: (now) => ease.through(
              Offset.lerp(
                now.startValue,
                now.endValue,
                now.linearKeyframeProgress,
              )!,
            ),
          ),
        );
      }
      if (moves.rotation case final turn? when !turn.isStatic) {
        final ease = _ease();
        values.add(
          ValueDelegate.transformRotation(
            path,
            callback: (now) => ease.number(
              lerpDouble(
                now.startValue,
                now.endValue,
                now.linearKeyframeProgress,
              )!,
            ),
          ),
        );
      }
      if (moves.opacity case final strength? when !strength.isStatic) {
        final ease = _ease();
        values.add(
          ValueDelegate.transformOpacity(
            path,
            callback: (now) => ease
                .number(
                  lerpDouble(
                    now.startValue,
                    now.endValue,
                    now.linearKeyframeProgress,
                  )!,
                )
                .round()
                .clamp(0, 100),
          ),
        );
      }
    }
    _character.delegates = LottieDelegates(values: values);
  }

  /// How far each joint follows the gaze. What is near moves along with it,
  /// what is far moves against it.
  static const _reaches = {
    "lookFace": Offset(15, 9),
    "lookVisor": Offset(8, 5),
    "lookCarriage": Offset(-7, -3),
  };

  /// How long a part that cuts in takes to let go of the one before.
  static const _easesFor = 0.28;

  /// The longest step it takes at once, after a time without frames.
  static const _longestStep = 0.1;

  final LottieDrawable _character;
  final Map<String, ({double from, double frames})> _parts;
  final double _frames;
  final double _frameRate;
  final _eases = <_Ease>[];

  TypewriterAct _act = TypewriterAct.idle;
  String _part = TypewriterAct.idle._opening;

  /// The frame of [_part] it is at.
  double _frame = 0;

  /// Where that is in the whole file.
  double get _fileFrame => _parts[_part]!.from + _frame;

  /// The seconds since [_part] cut in.
  double _since = _easesFor;
  bool _still = false;
  Offset _gaze = Offset.zero;

  /// Where its eyes turn to, at most 1 away from ahead.
  Offset lookingAt = Offset.zero;

  /// Whether it holds one pose that says what it does, instead of moving.
  bool get still => _still;
  set still(bool still) {
    if (_still == still) return;
    _still = still;
    still ? _pose() : _start(_act._rest);
  }

  void perform(TypewriterAct act) {
    if (_act == act) return;
    _act = act;
    _still ? _pose() : _start(act._opening);
  }

  /// Makes it hop. It finishes what it does only once first.
  void press() {
    if (!_still && _part == _act._rest) _start(_poke);
  }

  void advance(Duration time) {
    if (_still) return;
    final seconds = min(
      time.inMicroseconds / Duration.microsecondsPerSecond,
      _longestStep,
    );
    _since += seconds;
    _gaze = Offset.lerp(_gaze, lookingAt, 1 - exp(-9 * seconds))!;
    _frame += seconds * _frameRate;
    final over = _frame - _parts[_part]!.frames;
    if (over >= 0) {
      if (_part != _act._rest) _start(_act._rest);
      _frame = over;
    }
    notifyListeners();
  }

  void draw(Canvas canvas, Size size) {
    final left = 1 - Curves.easeOutCubic.transform(min(1, _since / _easesFor));
    for (final ease in _eases) {
      ease.left = left;
    }
    _character
      ..setProgress(_fileFrame / _frames)
      ..draw(canvas, Offset.zero & size, fit: BoxFit.contain);
  }

  static const _poke = "poke";

  void _start(String part) {
    _part = part;
    _frame = 0;
    _since = 0;
    for (final ease in _eases) {
      ease.cut = true;
    }
    notifyListeners();
  }

  void _pose() {
    final (part, frame) = _act._pose;
    _part = part;
    _frame = frame;
    _since = _easesFor;
    _gaze = lookingAt = Offset.zero;
    notifyListeners();
  }

  _Ease _ease() {
    final ease = _Ease();
    _eases.add(ease);
    return ease;
  }
}

/// One thing that moves. When another part cuts in, it leaves from where it was
/// drawn last and lets go of that distance bit by bit.
class _Ease {
  bool cut = false;

  /// How much of the distance is left, from 1 to 0.
  double left = 0;

  Offset? _drawn;
  Offset _distance = Offset.zero;

  /// Where it is drawn while the part wants it at [place].
  Offset through(Offset place) {
    if (cut) {
      _distance = (_drawn ?? place) - place;
      cut = false;
    }
    return _drawn = place + _distance * left;
  }

  double number(double value) => through(Offset(value, 0)).dx;
}

extension on TypewriterAct {
  /// The part it starts with.
  String get _opening => switch (this) {
    TypewriterAct.idle => "idle",
    TypewriterAct.loading => "typing",
    TypewriterAct.succeeded => "success",
    TypewriterAct.failed => "fail",
  };

  /// The part it goes on with for as long as it takes.
  String get _rest => switch (this) {
    TypewriterAct.idle || TypewriterAct.succeeded => "idle",
    TypewriterAct.loading => "typing",
    TypewriterAct.failed => "sad",
  };

  /// The frame that tells the most, for whoever wants nothing to move.
  (String, double) get _pose => switch (this) {
    TypewriterAct.idle => ("idle", 0),
    TypewriterAct.loading => ("typing", 166),
    TypewriterAct.succeeded => ("success", 130),
    TypewriterAct.failed => ("sad", 50),
  };
}
