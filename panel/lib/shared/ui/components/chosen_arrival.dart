import "package:typewriter_panel/typewriter_panel.dart";

/// Brings in what belongs to a new choice, in a place that changes without
/// going to another page, such as beside a list. Pages do this by themselves,
/// see [PageArrival] and [PageSwitch].
///
/// [chosen] is what the content belongs to. Another value lets the front of
/// light pass over [child] once. It can be read and used from the start, and
/// only its look changes: its state and the keyboard focus stay as they are.
/// Whoever steps quickly through the choices sees each at once, without the
/// light starting over every time.
class ChosenArrival extends StatefulWidget {
  const ChosenArrival({required this.chosen, required this.child, super.key});

  final Object? chosen;
  final Widget child;

  @override
  State<ChosenArrival> createState() => _ChosenArrivalState();
}

class _ChosenArrivalState extends State<ChosenArrival>
    with SingleTickerProviderStateMixin {
  /// Well readable, and still clearly on its way.
  static const _least = 0.45;

  late final _presence = AnimationController(
    vsync: SteadyTickers(this),
    duration: _takes,
    value: 1,
  );

  /// Shorter than a page, since the eye is already there.
  static const _takes = Duration(milliseconds: 280);

  DateTime? _choseLast;

  /// Several things can be chosen at once, in a list that is made again.
  static final _same = const DeepCollectionEquality().equals;

  @override
  void didUpdateWidget(ChosenArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_same(widget.chosen, oldWidget.chosen)) return;
    final now = clock.now();
    final last = _choseLast;
    _choseLast = now;
    if (last != null && now.difference(last) < _takes) return;
    unawaited(_presence.forward(from: 0));
  }

  @override
  void dispose() {
    _presence.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LightSweep(
    presence: _presence,
    side: LightSide.behind,
    least: _least,
    // Beside a list the eye is already there, so only the light passes.
    inPlace: true,
    child: widget.child,
  );
}
