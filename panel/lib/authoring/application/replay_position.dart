import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Where a person is in a replay of [count] events: 0 at the first, 1 at the
/// second, and between those while light goes from one to the other.
///
/// It counts events and not seconds. Events often come at the same instant, and
/// a wait of five minutes would leave no room for the rest.
class ReplayPosition extends ChangeNotifier implements ValueListenable<double> {
  ReplayPosition(this.count, {this.turns = const {}, this.still = false}) {
    _ticker = Ticker(_tick);
  }

  final int count;

  /// The events on another page than the one before, which a person needs a
  /// moment longer for.
  final Set<int> turns;

  /// Whether it goes from event to event without what is between.
  final bool still;

  /// How far on its way to an event the light gets there. The rest of the way
  /// its tail comes in.
  static const arrives = 0.8;

  /// How long an event takes when it plays, and all of a long run with its
  /// [turns], in seconds.
  static const _pace = 1.15;
  static const _fastest = 0.1;
  static const _longest = 60.0;
  static const _turn = 0.6;

  /// How fast it answers a person.
  static const _quick = 16.0;

  late final Ticker _ticker;
  var _before = Duration.zero;
  var _ended = false;

  var _value = 0.0;

  /// Where it goes, and how it gets there.
  double? _goal;
  Simulation? _way;
  var _since = 0.0;

  var _plays = false;
  var _left = 0.0;
  var _held = false;

  int get _last => max(0, count - 1);

  @override
  double get value => _value;

  /// The last event that happened by now.
  int get reached =>
      min(_last, (_value + 1 - arrives + precisionErrorTolerance).floor());

  bool get plays => _plays;

  /// Whether a person drags it now.
  bool get held => _held;

  /// Whether it is only on its way over the event it is at.
  bool get passesBy => switch (_goal) {
    final goal? => (goal - reached).abs() >= 1,
    null => false,
  };

  double get _step =>
      clampDouble((_longest - turns.length * _turn) / count, _fastest, _pace);

  /// Goes on by itself, after [wait] seconds. From the last event it starts
  /// over.
  void play({double wait = 0.15}) {
    if (_ended || count < 2) return;
    if ((_goal ?? _value) >= _last) _rest(0);
    _plays = true;
    _left = wait;
    _run();
    notifyListeners();
  }

  void pause() {
    if (!_plays) return;
    _plays = false;
    notifyListeners();
  }

  /// Rests where it is, also when it was on its way to another event.
  void stay() {
    if (_ended) return;
    _plays = _held = false;
    _rest(reached.toDouble());
    notifyListeners();
  }

  /// Goes [by] events on, or back below zero, from where it is on its way to.
  void stepBy(int by) {
    final from = _goal ?? _value;
    final next = by > 0
        ? (from + precisionErrorTolerance).floor() + by
        : (from - precisionErrorTolerance).ceil() + by;
    goTo(next);
  }

  void goTo(int event) {
    pause();
    _goTo(event, _quick);
  }

  /// Follows the hand, by a part of an event.
  void dragBy(double events) {
    if (_ended) return;
    pause();
    _held = true;
    _rest(clampDouble(_value + events, 0, _last.toDouble()));
    notifyListeners();
  }

  /// Glides on with [speed], in events a second, and rests on an event.
  void letGo(double speed) {
    if (!_held) return;
    _held = false;
    _goTo((_value + speed * 0.22).round(), _quick * 0.7, speed: speed);
  }

  void _rest(double at) {
    _way = _goal = null;
    _value = at;
  }

  void _goTo(int event, double haste, {double? speed}) {
    if (_ended) return;
    final goal = event.clamp(0, _last).toDouble();
    if (still) {
      _rest(goal);
      return notifyListeners();
    }
    _way = SpringSimulation(
      SpringDescription(mass: 1, stiffness: haste * haste, damping: 2 * haste),
      _value,
      goal,
      speed ?? _way?.dx(_since) ?? 0,
    );
    _goal = goal;
    _since = 0;
    _run();
  }

  void _run() {
    if (_ticker.isActive) return;
    _before = Duration.zero;
    unawaited(_ticker.start());
  }

  void _tick(Duration elapsed) {
    final passed =
        (elapsed - _before).inMicroseconds / Duration.microsecondsPerSecond;
    _before = elapsed;
    if (_way case final way?) {
      _since += passed;
      way.isDone(_since)
          ? _rest(_goal!)
          : _value = clampDouble(way.x(_since), 0, _last.toDouble());
    }
    if (_plays && (_left -= passed) <= 0) _playOn();
    if (_way == null && !_plays) _ticker.stop();
    notifyListeners();
  }

  void _playOn() {
    final next = ((_goal ?? _value) + precisionErrorTolerance).floor() + 1;
    if (next > _last) {
      _plays = false;
      return;
    }
    _goTo(next, 10 / _step);
    _left += _step + (turns.contains(next) ? _turn : 0);
  }

  /// It stays where it is from now on.
  void end() {
    if (_ended) return;
    _ended = true;
    _plays = false;
    _ticker.dispose();
  }
}
