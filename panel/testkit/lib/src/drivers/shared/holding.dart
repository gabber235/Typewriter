import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Holding what a click alone does not start, as a user does with a finger, a
/// mouse button or a key.
///
/// These let frames pass instead of settling: what a hold starts may keep the
/// panel busy until a test answers it.
extension Holding on WidgetTester {
  /// Holds [target] until it acts.
  Future<void> hold(Finder target, {HoldWeight weight = HoldWeight.heavy}) =>
      holdAt(getCenter(target), weight: weight);

  /// Holds the spot at [position] until what lies there acts.
  Future<void> holdAt(
    Offset position, {
    HoldWeight weight = HoldWeight.heavy,
  }) async {
    final finger = await startGesture(position);
    await _wait(weight.time);
    await finger.up();
    await _wait(Duration.zero);
  }

  /// Keeps [key] down until what it presses acts.
  Future<void> holdKey(
    LogicalKeyboardKey key, {
    HoldWeight weight = HoldWeight.heavy,
  }) async {
    await sendKeyDownEvent(key);
    await _wait(weight.time);
    await sendKeyUpEvent(key);
    await _wait(Duration.zero);
  }

  Future<void> _wait(Duration time) =>
      watchFor(time + const Duration(milliseconds: 300));

  /// Lets [end] pass in frames, so that what comes up on the way can be seen.
  Future<void> watchFor(Duration end) async {
    const frame = Duration(milliseconds: 16);
    for (var spent = Duration.zero; spent < end; spent += frame) {
      await pump(frame);
    }
  }
}
