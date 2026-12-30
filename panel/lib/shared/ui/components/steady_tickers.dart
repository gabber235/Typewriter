import "package:typewriter_panel/typewriter_panel.dart";

/// Gives animations a clock that goes on with small steps only.
///
/// Building something large can take longer than the whole animation that shows
/// it. On the usual clock that animation then starts near its end, so it looks
/// like a jump. On this one it waits, and every part of it shows.
final class SteadyTickers implements TickerProvider {
  const SteadyTickers(this._vsync);

  final TickerProvider _vsync;

  /// The most one frame moves the clock, for thirty frames a second.
  static const step = Duration(milliseconds: 34);

  @override
  Ticker createTicker(TickerCallback onTick) {
    var last = Duration.zero;
    var shown = Duration.zero;
    return _vsync.createTicker((elapsed) {
      // It started again.
      if (elapsed < last || elapsed == Duration.zero) {
        last = shown = Duration.zero;
      }
      final passed = elapsed - last;
      last = elapsed;
      shown += passed > step ? step : passed;
      onTick(shown);
    });
  }
}
