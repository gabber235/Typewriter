import "package:typewriter_panel/typewriter_panel.dart";

/// Plays the parts of the character's file, and draws it.
///
/// The file names its parts after the values of [TypewriterAct]. An act has a
/// part it does once, one it goes on with as long as it takes, or both. After an
/// act that does not go on it is idle.
///
/// Another act may cut in at any moment, see [LottieParts]. All it knows about
/// time is what [advance] tells.
class CharacterPlay extends ChangeNotifier {
  CharacterPlay(this._file);

  final LottieComposition _file;
  late final _parts = LottieParts(
    _file,
    joints: [
      for (final MapEntry(key: joint, value: reach) in _reaches.entries)
        ValueDelegate.transformPosition([
          joint,
        ], callback: (_) => Offset(reach.dx * _gaze.dx, reach.dy * _gaze.dy)),
      ValueDelegate.transformRotation([
        "lookLean",
      ], callback: (_) => _lean * _gaze.dx),
      ValueDelegate.transformScale([
        "page",
      ], callback: (_) => Offset(1, Curves.easeInOut.transform(_page))),
    ],
  );

  /// How far each joint follows the gaze. What is near moves along with it,
  /// what is far moves against it.
  static const _reaches = {
    "lookFace": Offset(15, 5),
    "lookVisor": Offset(8, 5),
    "lookShades": Offset(12, 7),
    "lookMask": Offset(8, 5),
    "lookCarriage": Offset(-7, -3),
  };

  static const _lean = 1.3;

  /// How far its roller is from its own place, in the measures of the drawing.
  /// It is that of the frame that comes now, also before that is drawn.
  Matrix4 get rollerMoved {
    _goToNow();
    return _parts.movedFrom(
      "carriage",
      joints: {
        for (final MapEntry(key: joint, value: reach) in _reaches.entries)
          joint: (
            place: Offset(reach.dx * _gaze.dx, reach.dy * _gaze.dy),
            turn: 0.0,
          ),
        "lookLean": (place: Offset.zero, turn: _lean * _gaze.dx),
      },
    );
  }

  /// The longest step it takes at once, after a time without frames.
  static const _longestStep = 0.1;

  /// How long its page takes to go down behind the roller, in seconds.
  static const _pageTakes = 0.3;

  TypewriterAct _act = TypewriterAct.idle;
  late String _part = _rest;

  /// The frame of [_part] it is at.
  double _frame = 0;

  /// The frame of the hop it is at, or null when it is not pressed.
  double? _hop;

  /// The seconds since [_part] cut in.
  double _since = LottieParts.easesFor;
  bool _still = false;
  Offset _gaze = Offset.zero;

  /// Where its eyes turn to, at most 1 away from ahead.
  Offset lookingAt = Offset.zero;

  /// Whether it has its own page in its roller, or leaves room for another one.
  bool get ownPage => _ownPage;
  bool _ownPage = true;
  set ownPage(bool ownPage) {
    if (_ownPage == ownPage) return;
    _ownPage = ownPage;
    if (!_still) return;
    _page = ownPage ? 1 : 0;
    notifyListeners();
  }

  /// How much of its own page is up.
  double _page = 1;

  /// The part [_act] starts with.
  String get _opening => _parts.has(_act.name) ? _act.name : _rest;

  /// The part it goes on with after that, for as long as it takes.
  String get _rest {
    final on = "${_act.name} on";
    return _parts.has(on) ? on : "${TypewriterAct.idle.name} on";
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

  /// Does [act] as if it began [since] seconds ago.
  void performSince(TypewriterAct act, double since) {
    _act = act;
    if (_still) return _pose();
    // It idles without a beginning when it was there from the start.
    _part = act == TypewriterAct.idle ? _rest : _opening;
    var frame = since * _parts.frameRate;
    final opens = _parts.framesOf(_part);
    if (_part != _rest && frame >= opens) {
      _part = _rest;
      frame -= opens;
    }
    _since = frame / _parts.frameRate;
    _frame = _part == _rest ? frame % _parts.framesOf(_part) : frame;
    _parts.settle();
    notifyListeners();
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
    final page = seconds / _pageTakes;
    _page = clampDouble(_page + (ownPage ? page : -page), 0, 1);
    // What it does not look at stays private, wherever the pointer goes.
    final looks = _act == TypewriterAct.coveringEyes ? Offset.zero : lookingAt;
    _gaze = Offset.lerp(_gaze, looks, 1 - exp(-9 * seconds))!;
    if (_hop case final hop?) {
      final next = hop + seconds * _parts.frameRate;
      _hop = next < _parts.framesOf(_poke) ? next : null;
    }
    final next = _frame + seconds * _parts.frameRate;
    final over = next - _parts.framesOf(_part);
    if (over < 0) {
      _frame = next;
    } else {
      if (_part != _rest) _start(_rest);
      _frame = over;
    }
    notifyListeners();
  }

  void draw(Canvas canvas, Size size) {
    _goToNow();
    _parts.draw(canvas, size);
  }

  void _goToNow() => _parts.goTo(
    part: _part,
    frame: _frame,
    since: _since,
    extra: switch (_hop) {
      final hop? => (part: _poke, frame: hop),
      null => null,
    },
  );

  static const _poke = "poke";

  void _start(String part) {
    // It eases from here to there, also when nobody drew one of the two.
    _goToNow();
    _part = part;
    _frame = 0;
    _since = 0;
    _parts.cut();
    _goToNow();
    notifyListeners();
  }

  void _pose() {
    final pose = _parts.startOf("${_act.name} still");
    _part = _rest;
    _frame = pose - _parts.startOf(_rest);
    _hop = null;
    _since = LottieParts.easesFor;
    _gaze = lookingAt = Offset.zero;
    _page = ownPage ? 1 : 0;
    _parts.settle();
    notifyListeners();
  }
}
