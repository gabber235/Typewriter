import "package:typewriter_panel/typewriter_panel.dart";

/// Shows a few rows out of an endless strip, and slides along it when [first]
/// changes.
///
/// Later rows come up from below and earlier ones down from above, so a person
/// sees which way time went. A long jump slides one screen, not every row in
/// between.
class SlidingRows extends StatefulWidget {
  const SlidingRows({
    required this.first,
    required this.shown,
    required this.height,
    required this.row,
    required this.onScrolled,
    this.scrollStep = 40,
    super.key,
  });

  /// The number of the row the strip rests on.
  final int first;

  /// How many rows are in view, and how high each is.
  final int shown;
  final double height;

  /// Draws the row with that number.
  final Widget Function(int number) row;

  /// Told how many steps a person scrolled, each as far as [scrollStep].
  final ValueChanged<int> onScrolled;
  final double scrollStep;

  @override
  State<SlidingRows> createState() => _SlidingRowsState();
}

class _SlidingRowsState extends State<SlidingRows>
    with SingleTickerProviderStateMixin {
  late final _place = AnimationController.unbounded(
    vsync: this,
    value: widget.first.toDouble(),
  );
  var _scrolled = 0.0;

  @override
  void didUpdateWidget(SlidingRows old) {
    super.didUpdateWidget(old);
    final target = widget.first.toDouble();
    if (target == old.first) return;
    final way = target - _place.value;
    if (way.abs() > widget.shown) {
      _place.value = target - widget.shown * way.sign;
    }
    Spring(
      _place,
      still: MediaQuery.disableAnimationsOf(context),
    ).to(target, stiffness: 420, damping: 41);
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  void _scroll(double distance) {
    _scrolled += distance;
    final steps = _scrolled ~/ widget.scrollStep;
    if (steps == 0) return;
    _scrolled -= steps * widget.scrollStep;
    widget.onScrolled(steps);
  }

  @override
  Widget build(BuildContext context) {
    // Kept while the strip slides, so only the places change.
    final rows = <int, Widget>{};
    Widget rowAt(int number) => rows[number] ??= widget.row(number);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        GestureBinding.instance.pointerSignalResolver.register(
          event,
          (event) => _scroll((event as PointerScrollEvent).scrollDelta.dy),
        );
      },
      onPointerPanZoomStart: (_) => _scrolled = 0,
      onPointerPanZoomUpdate: (event) => _scroll(-event.panDelta.dy),
      child: ClipRect(
        child: SizedBox(
          height: widget.shown * widget.height,
          child: AnimatedBuilder(
            animation: _place,
            builder: (context, _) {
              final at = _place.value;
              return Stack(
                children: [
                  for (
                    var number = at.floor();
                    number < at + widget.shown;
                    number++
                  )
                    Positioned(
                      key: ValueKey(number),
                      top: (number - at) * widget.height,
                      left: 0,
                      right: 0,
                      child: rowAt(number),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
