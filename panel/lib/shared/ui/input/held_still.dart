import "package:typewriter_panel/typewriter_panel.dart";

/// Waits until a person holds something still over one thing, such as a dragged
/// card over a place to open. It rests a moment first, so that passing by or
/// thinking for a second shows nothing. [filling] then tells how close it is.
class HeldStill<T extends Object> {
  HeldStill({required TickerProvider vsync, required this.onFull})
    : _fill = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 600),
        reverseDuration: const Duration(milliseconds: 140),
        // It measures how long a person holds still, which reduced motion would
        // cut short.
        animationBehavior: AnimationBehavior.preserve,
      );

  static const rests = Duration(milliseconds: 350);

  /// A hand that holds still still moves this much.
  static const _trembles = 8.0;

  final ValueChanged<T> onFull;
  final AnimationController _fill;
  Timer? _rest;
  T? _over;
  Offset _at = Offset.zero;

  Animation<double> get filling => _fill;

  /// What [filling] is about, also while it empties again.
  T? get target => _target;
  T? _target;

  /// What a person waits for right now: they rested over it and still hold it
  /// there. It is null again as soon as they go on.
  ValueListenable<T?> get due => _due;
  final _due = ValueNotifier<T?>(null);

  /// Tells that the pointer is [at] now, over [thing] or over nothing to wait
  /// for.
  void over(T? thing, [Offset at = Offset.zero]) {
    if (thing == _over && (at - _at).distance <= _trembles) return;
    _rest?.cancel();
    if (_fill.value > 0) unawaited(_fill.reverse());
    _due.value = null;
    _over = thing;
    _at = at;
    if (thing == null) return;
    _rest = Timer(rests, () {
      _target = _due.value = thing;
      _fill.forward(from: 0).whenComplete(() {
        if (!_fill.isCompleted || _over != thing) return;
        onFull(thing);
      });
    });
  }

  void dispose() {
    _rest?.cancel();
    _fill.dispose();
    _due.dispose();
  }
}
