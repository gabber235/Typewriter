import "package:typewriter_panel/typewriter_panel.dart";

/// Shows six weeks out of an endless strip, and slides along it when [first]
/// changes.
///
/// A later month comes up from below and an earlier one down from above, so a
/// person sees which way time went. A long jump slides one screen, not every
/// week in between.
class SlidingWeeks extends StatefulWidget {
  const SlidingWeeks({required this.first, required this.week, super.key});

  static const shown = 6;

  /// The Monday the strip rests on.
  final DateTime first;

  /// Draws the week that starts on the given Monday.
  final Widget Function(DateTime monday) week;

  @override
  State<SlidingWeeks> createState() => _SlidingWeeksState();
}

class _SlidingWeeksState extends State<SlidingWeeks>
    with SingleTickerProviderStateMixin {
  /// A Monday far before every date a person can pick.
  static final _start = DateTime.utc(1);

  late final _place = AnimationController.unbounded(
    vsync: this,
    value: _numberOf(widget.first).toDouble(),
  );

  static int _numberOf(DateTime monday) =>
      monday.difference(_start).inDays ~/ DateTime.daysPerWeek;

  @override
  void didUpdateWidget(SlidingWeeks old) {
    super.didUpdateWidget(old);
    final target = _numberOf(widget.first).toDouble();
    if (target == _numberOf(old.first)) return;
    final way = target - _place.value;
    if (way.abs() > SlidingWeeks.shown) {
      _place.value = target - SlidingWeeks.shown * way.sign;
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

  @override
  Widget build(BuildContext context) {
    // Kept while the strip slides, so only the places change.
    final weeks = <int, Widget>{};
    Widget weekAt(int number) => weeks[number] ??= widget.week(
      _start.add(Duration(days: number * DateTime.daysPerWeek)),
    );
    return ClipRect(
      child: SizedBox(
        height: SlidingWeeks.shown * CalendarCell.height,
        child: AnimatedBuilder(
          animation: _place,
          builder: (context, _) {
            final at = _place.value;
            return Stack(
              children: [
                for (
                  var number = at.floor();
                  number < at + SlidingWeeks.shown;
                  number++
                )
                  Positioned(
                    key: ValueKey(number),
                    top: (number - at) * CalendarCell.height,
                    left: 0,
                    right: 0,
                    child: weekAt(number),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
