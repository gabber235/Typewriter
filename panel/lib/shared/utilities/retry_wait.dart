import "package:typewriter_panel/typewriter_panel.dart";

/// For a provider whose attempts a [RetryWait] owns. Riverpod would retry on its
/// own beside it, and does not tell when.
Duration? noAutomaticRetry(int retryCount, Object error) => null;

/// The waiting between the attempts of one thing that keeps failing.
///
/// Its value is the moment of the next attempt, or null while none is planned.
/// Each pause is twice the one before, up to a limit. Chance picks a moment in
/// its second half, so not every panel returns at once after an outage. When
/// [onlineAgain] tells that the network is back, waiting further makes no
/// sense and the next attempt starts right away.
class RetryWait extends ValueNotifier<DateTime?> {
  RetryWait(this._attempt, {Random? random, Stream<void>? onlineAgain})
    : _random = random ?? Random(),
      super(null) {
    _online = onlineAgain?.listen((_) {
      if (value == null) return;
      _failures = 0;
      now();
    });
  }

  static const _first = Duration(seconds: 2);
  static const _longest = Duration(seconds: 30);

  final VoidCallback _attempt;
  final Random _random;
  StreamSubscription<void>? _online;
  Timer? _timer;
  int _failures = 0;
  bool _attempting = false;

  /// Plans the next attempt, because the last one failed.
  void failed() {
    _attempting = false;
    final whole = _first * pow(2, min(_failures, 10));
    _failures++;
    final pause =
        (whole < _longest ? whole : _longest) *
        (0.5 + _random.nextDouble() / 2);
    _timer?.cancel();
    _timer = Timer(pause, now);
    value = clock.now().add(pause);
  }

  /// Starts the next attempt without waiting any further. One that runs
  /// already goes on until it [failed] or [succeeded].
  void now() {
    if (_attempting) return;
    _attempting = true;
    _forget();
    _attempt();
  }

  /// Forgets every failure, because it works.
  void succeeded() {
    _attempting = false;
    _failures = 0;
    _forget();
  }

  void _forget() {
    _timer?.cancel();
    _timer = null;
    value = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_online?.cancel());
    super.dispose();
  }
}
