import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/support/film/film_time.dart";

/// A story that moves by itself, which a person can go through to any moment.
class Film {
  Film({
    required this.seconds,
    this.marks = const [],
    this.isReady = _always,
    this.leap,
    this.opens = 0,
  });

  static bool _always(World world) => true;

  /// Whether this app can play one. It needs a clock of its own for that.
  static bool get canPlay => FilmTime.maybe != null;

  /// How long it lasts.
  final double seconds;

  /// The moments worth going to, by what happens there.
  final List<({String name, double at})> marks;

  /// Whether everything it shows is loaded. It begins only then.
  final bool Function(World world) isReady;

  /// How it gets to another moment without making the frames before it, or null
  /// when only playing up to there tells what it looks like.
  final FilmLeap? leap;

  /// How many seconds the page does something else at first, such as greeting
  /// who comes. The film begins after that, so it is the same every time.
  final double opens;

  FilmReel? _reel;

  /// Does what a person asked for between two frames, and does it there again
  /// whenever the film is played again. [skips] is how many seconds of the film
  /// that leaves out.
  void act(void Function(World world) act, {double skips = 0}) =>
      _reel?._add(act, skips);

  /// Whether it does one of those right now.
  bool get acts => _reel?._acts ?? false;
}

/// Runs through a story without showing it. `restart` brings what tells the
/// time back to the beginning, and `advance` lets it go on.
typedef FilmLeap = ({
  void Function(World world) restart,
  void Function(World world, Duration time) advance,
});

typedef _Deed = ({int frame, void Function(World world) act, double skips});

/// Plays a [film]. Every frame is one sixtieth of a second, and is made from the
/// one before it. To go somewhere else it leaps to right before that, see
/// [Film.leap], and makes only the last frames, so what fades or slides is where
/// it would be after playing up to there. A film without that starts again and
/// makes all of them.
class FilmReel extends ChangeNotifier {
  FilmReel({
    required this.film,
    required this.buildWorld,
    required this._time,
  }) {
    film._reel = this;
    _time.openFilm();
    unawaited(_work());
  }

  static const perSecond = 60;
  static final Duration _one = Duration(
    microseconds: (Duration.microsecondsPerSecond / perSecond).round(),
  );

  /// The most frames between two of the screen. A film that cannot keep up
  /// plays slower, and never leaves one out.
  static const _most = 4;

  /// How long it makes frames before the screen gets a turn.
  static const _turn = Duration(milliseconds: 24);

  /// How many frames it makes after a leap. Whatever fades, slides or swings in a
  /// film is done with it by then.
  static const _settles = 40;

  static const speeds = [1.0, 0.5, 0.25, 0.1];

  final Film film;
  final World Function() buildWorld;
  final FilmTime _time;

  final _deeds = <_Deed>[];
  World? _world;
  int _starts = 0;
  int _frame = 0;
  int? _asked = 0;
  int _shows = 0;
  bool _covers = false;
  bool _waits = false;
  bool _plays = true;
  bool _runs = true;
  bool _acts = false;
  bool _hasNew = false;
  bool _closed = false;
  double _speed = 1;
  Completer<void>? _idle;

  /// The world of this start, or null right before one.
  World? get world => _world;

  /// Another number for each start.
  int get starts => _starts;

  /// Whether what is in it may move.
  bool get runs => _runs;

  bool get plays => _plays;
  double get speed => _speed;

  /// The frame that shows.
  int get frame => _shows;

  /// Whether it is on its way to another frame.
  bool get seeks => _asked != null;

  /// Whether that takes so long that what it makes meanwhile could show.
  bool get covers => _covers;

  int get length => _placeOf(film.seconds) - 1;

  /// The marks with the frame each is at now.
  List<({String name, int frame})> get marks => [
    for (final (:name, :at) in film.marks) (name: name, frame: _placeOf(at)),
  ];

  /// The last mark before or at the frame that shows.
  String? get beat =>
      marks.where((mark) => mark.frame <= frame).lastOrNull?.name;

  /// What a person left out makes everything after it come sooner.
  int _placeOf(double seconds) {
    var place = seconds * perSecond;
    for (final deed in _deeds) {
      if (place <= deed.frame) break;
      place = max(deed.frame.toDouble(), place - deed.skips * perSecond);
    }
    return place.round();
  }

  void play() {
    if ((_asked ?? _frame) >= length) _asked = 0;
    _plays = true;
    _wake();
  }

  void pause() {
    _plays = false;
    _wake();
  }

  void playAt(double speed) {
    _speed = speed;
    notifyListeners();
  }

  /// Goes to [frame]. It plays on from there if it did before.
  void goTo(int frame) {
    _asked = frame.clamp(0, length);
    _wake();
  }

  /// Goes some frames on or back, and stays there. Also when it is not there yet
  /// after the last time.
  void step(int frames) {
    _plays = false;
    goTo((_asked ?? _frame) + frames);
  }

  /// Whether somebody holds it, so it does not play on before they let go.
  bool get held => _waits;
  set held(bool held) {
    if (_waits == held) return;
    _waits = held;
    _wake();
  }

  void _wake() {
    _idle?.complete();
    _idle = null;
    notifyListeners();
  }

  void _add(void Function(World world) act, double skips) {
    _deeds
      ..removeWhere((deed) => deed.frame >= _frame)
      ..add((frame: _frame, act: act, skips: skips));
    _hasNew = true;
    _wake();
  }

  Future<void> _work() async {
    // The world cannot change while the page of the story is built.
    await _time.painted;
    while (!_closed) {
      if (_asked case final asked?) {
        await _goOnTo(asked);
      } else if (_hasNew) {
        await _moves();
        await _act();
      } else if (_plays && !_waits) {
        await _playOn();
      } else {
        await _holds();
        if (_closed || _asked != null || _hasNew) continue;
        if (_plays && !_waits) continue;
        await (_idle ??= Completer()).future;
      }
    }
  }

  Future<void> _goOnTo(int asked) async {
    final opens = _world == null;
    if (opens) await _start();
    if (film.leap case final leap?
        when !opens && (asked < _frame || asked > _frame + _settles)) {
      await _moves();
      await _leapTo(max(0, asked - _settles), leap);
      while (!_closed && _frame < asked) {
        await _next();
      }
    } else {
      if (asked < _frame) await _start();
      await _moves();
      final turn = Stopwatch()..start();
      while (!_closed && _frame < (_asked ?? 0)) {
        await _next();
        if (turn.elapsed < _turn) continue;
        _covers = true;
        notifyListeners();
        _time.scheduleFrame();
        await Future<void>.delayed(Duration.zero);
        turn.reset();
      }
    }
    if (_closed) return;
    _shows = _frame;
    _covers = false;
    if (_asked == _frame) _asked = null;
    notifyListeners();
    // Whoever drags asks for more than the screen shows, and only the last of
    // that counts.
    _time.scheduleFrame();
    await _time.painted;
  }

  /// Goes to [frame] without making any of those before it.
  Future<void> _leapTo(int frame, FilmLeap leap) async {
    final world = _world!;
    await _calm(leap, frame > 0 ? 0 : _settles / perSecond);
    _time.within(() => leap.restart(world));
    for (var at = 0; at <= frame; at++) {
      if (at > 0) _time.within(() => leap.advance(world, _one));
      for (final deed in _deeds) {
        if (deed.frame != at) continue;
        _acts = true;
        _time.within(() => deed.act(world));
        _acts = false;
      }
    }
    _frame = frame;
    // Whatever moves begins to count with the first frame it gets.
    await _step(Duration.zero);
    await _step(Duration.zero);
  }

  /// Stays at the first frame until what came before it has faded away.
  Future<void> _calm(FilmLeap leap, double seconds) async {
    final world = _world!;
    const step = Duration(milliseconds: 100);
    for (var gone = Duration.zero; gone.inMilliseconds < seconds * 1000;) {
      _time.within(() => leap.restart(world));
      await _step(step);
      gone += step;
    }
  }

  Future<void> _playOn() async {
    await _moves();
    var due = 0.0;
    var before = _time.screen;
    while (!_closed && _plays && !_waits && _asked == null && !_hasNew) {
      _time.scheduleFrame();
      await _time.painted;
      final now = _time.screen;
      due += (now - before).inMicroseconds / _one.inMicroseconds * _speed;
      before = now;
      if (_closed || !_plays || _waits || _asked != null || _hasNew) return;
      final frames = min(_most, (due + 0.01).floor());
      due = frames == _most ? 0 : due - frames;
      for (var i = 0; i < frames && _frame < length; i++) {
        await _next();
      }
      _shows = _frame;
      if (_frame >= length) _plays = false;
      if (frames > 0) notifyListeners();
    }
  }

  Future<void> _step(Duration time) async {
    if (!_closed) await _time.step(time);
  }

  Future<void> _next() async {
    await _step(_one);
    _frame++;
    await _act();
  }

  Future<void> _act() async {
    _hasNew = false;
    final world = _world;
    for (final deed in [..._deeds]) {
      if (deed.frame != _frame || world == null) continue;
      _acts = true;
      _time.within(() => deed.act(world));
      _acts = false;
      await _step(Duration.zero);
    }
  }

  /// Begins again, with a new world. No time passes until all of it is there.
  Future<void> _start() async {
    _world = null;
    notifyListeners();
    await _step(Duration.zero);
    if (_closed) return;
    _runs = true;
    _time
      ..release()
      ..forget();
    final world = _time.within(buildWorld);
    _world = world;
    _starts++;
    _frame = 0;
    notifyListeners();
    var settled = 0;
    while (!_closed && settled < 4) {
      await _step(Duration.zero);
      if (film.isReady(world)) {
        settled++;
      } else {
        settled = 0;
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }
    if (_closed) return;
    if (film.leap case final leap?) {
      await _calm(leap, film.opens);
      _time.within(() => leap.restart(world));
      await _step(Duration.zero);
      await _step(Duration.zero);
    }
    await _act();
  }

  Future<void> _moves() async {
    if (_runs || _closed) return;
    _runs = true;
    _time.release();
    notifyListeners();
    await _step(Duration.zero);
  }

  Future<void> _holds() async {
    if (!_runs || _closed) return;
    _runs = false;
    notifyListeners();
    await _step(Duration.zero);
    if (_closed) return;
    _time
      ..hold()
      ..scheduleFrame();
  }

  @override
  void dispose() {
    _closed = true;
    film._reel = null;
    _idle?.complete();
    _time.closeFilm();
    super.dispose();
  }
}
