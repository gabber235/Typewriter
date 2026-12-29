import "package:typewriter_panel/typewriter_panel.dart";

/// Lets light go along what is new on a [GraphTrail], once: from each step to
/// those it led to, all that one step led to at the same time. Then everything
/// is still.
class GraphTrailMotion extends ChangeNotifier {
  GraphTrailMotion(TickerProvider provider) {
    _ticker = provider.createTicker(_tick);
  }

  /// How long the light takes from one step to the next, and for a whole way at
  /// most, in seconds.
  static const _leg = 0.42;
  static const _longest = 1.9;

  /// How long an element flashes once the light is there.
  static const flash = 0.55;

  late final Ticker _ticker;
  var _now = 0.0;
  var _before = 0.0;
  Map<String, GraphWay>? _shown;
  final _plays = <String, GraphPlay>{};

  Iterable<GraphPlay> get plays => _plays.values;
  bool get moves => _ticker.isActive;

  /// Plays what [trail] has that it did not have before. What is there when a
  /// graph opens is not news.
  void follow(GraphTrail? trail, {required bool still}) {
    final before = _shown;
    if (trail == null) {
      _plays.clear();
      _shown = null;
      return;
    }
    final now = _shown = {for (final way in trail.ways) way.id: way};
    _plays.removeWhere((id, _) => !now.containsKey(id));
    if (before == null) return;
    if (still) return _plays.clear();
    for (final way in trail.ways) {
      final known = before[way.id];
      if (known == way) continue;
      // One that is taken again and again stays calm.
      if (known != null && way.run.isEmpty) continue;
      final seen = known?.run == way.run
          ? {for (final step in known!.steps) step.id}
          : const <String>{};
      _play(way, seen);
    }
  }

  /// Shows once more how [way] went.
  void again(GraphWay way) => _play(way, const {});

  void _play(GraphWay way, Set<String> seen) {
    final going = _plays[way.id];
    final depths = <String, int>{};
    for (final step in way.steps) {
      if (seen.contains(step.id)) continue;
      final causes = [for (final cause in step.after) ?depths[cause]];
      depths[step.id] = causes.isEmpty
          ? (step.lines.isEmpty ? 0 : 1)
          : causes.max + 1;
    }
    if (depths.isEmpty) return;
    final leg = min(_leg, _longest / max(1, depths.values.max));
    _plays[way.id] = GraphPlay(
      way: way,
      leg: leg,
      arrivals: {
        // What is still on its way gets there as well.
        if (going != null && going.way.run == way.run) ...going.arrivals,
        for (final MapEntry(key: step, value: depth) in depths.entries)
          step: _now + depth * leg,
      },
    );
    if (!_ticker.isActive) {
      _before = _now;
      unawaited(_ticker.start());
    }
  }

  void _tick(Duration elapsed) {
    _now = _before + elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    _plays.removeWhere((_, play) => play.arrivals.values.max + flash < _now);
    if (_plays.isEmpty) _ticker.stop();
    notifyListeners();
  }

  /// How long ago, in seconds, the light came to [element], below zero while it
  /// is on its way, or null when it stands there already.
  double? sinceArrival(GraphIdentifier element) {
    double? last;
    for (final play in plays) {
      for (final step in play.way.steps) {
        final at = play.arrivals[step.id];
        if (at == null || step.element != element) continue;
        final since = _now - at;
        // The first time counts until it is there, and then each next one.
        if (last == null || (since >= 0 && (last < 0 || since < last))) {
          last = since;
        }
      }
    }
    return last;
  }

  /// Every line that light is on now, with how far it is.
  Iterable<(String line, double gone)> get travels sync* {
    for (final play in plays) {
      for (final step in play.way.steps) {
        final at = play.arrivals[step.id];
        if (at == null) continue;
        final gone = 1 - (at - _now) / play.leg;
        // The tail still comes in when the head is there.
        if (gone <= 0 || gone > 1.5) continue;
        for (final line in step.lines) {
          yield (line, gone);
        }
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// The light on its way along a [way].
@immutable
class GraphPlay {
  const GraphPlay({
    required this.way,
    required this.leg,
    required this.arrivals,
  });

  final GraphWay way;

  /// How long it takes for one line, in seconds.
  final double leg;

  /// When it comes to each step.
  final Map<String, double> arrivals;
}
