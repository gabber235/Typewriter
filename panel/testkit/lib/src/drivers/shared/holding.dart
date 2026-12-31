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
    await _holdPointerFor(weight);
    await finger.up();
    await _afterHold();
  }

  /// Keeps [key] down until what it presses acts.
  Future<void> holdKey(
    LogicalKeyboardKey key, {
    HoldWeight weight = HoldWeight.heavy,
  }) async {
    await sendKeyDownEvent(key);
    await pump();
    await pump(weight.time + _margin);
    await sendKeyUpEvent(key);
    await _afterHold();
  }

  static const _claim = Duration(milliseconds: 130);
  static const _margin = Duration(milliseconds: 50);
  static const _after = Duration(milliseconds: 300);

  /// Advances past the long press claim threshold and [weight]'s real hold
  /// time in three frames instead of one per 16 ms, so a short press or a
  /// lighter [HoldWeight] still does nothing.
  Future<void> _holdPointerFor(HoldWeight weight) async {
    await pump();
    await pump(_claim);
    final remaining = weight.time + _margin - _claim;
    if (remaining > Duration.zero) await pump(remaining);
  }

  Future<void> _afterHold() async {
    await pump();
    await pump(_after);
  }

  /// Lets [end] pass in frames, so that what comes up on the way can be seen.
  Future<void> watchFor(Duration end) async {
    const frame = Duration(milliseconds: 100);
    for (var spent = Duration.zero; spent < end;) {
      final step = end - spent < frame ? end - spent : frame;
      await pump(step);
      spent += step;
    }
  }
}
