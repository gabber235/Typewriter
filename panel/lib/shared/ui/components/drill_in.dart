import "package:typewriter_panel/typewriter_panel.dart";

/// One place that shows pages of different depth, such as a list and what is in
/// one of its items. Going deeper pushes the page before it aside, and going
/// back brings it back from there, so a person always knows where it went.
class DrillIn extends StatefulWidget {
  const DrillIn({
    required this.page,
    required this.depth,
    required this.child,
    super.key,
  });

  /// What [child] shows. Another page moves in, the same one only updates.
  final Object page;
  final int depth;
  final Widget child;

  @override
  State<DrillIn> createState() => _DrillInState();
}

class _DrillInState extends State<DrillIn> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  )..addStatusListener(_settled);

  /// The page to show, and below it those that still leave.
  late final List<_DrillPage> _pages = [_page()];

  _DrillPage _page() =>
      _DrillPage(id: widget.page, depth: widget.depth, child: widget.child);

  @override
  void didUpdateWidget(DrillIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final top = _pages.last;
    if (top.id == widget.page) {
      top.child = widget.child;
      return;
    }
    final hadFocus = top.focus.hasFocus;
    final direction = (widget.depth - top.depth).sign * 0.32;
    for (final page in _pages) {
      page.go(_motion.value, to: (-direction, 0));
    }
    final next = _page()
      ..from = (direction, 0)
      ..to = (0, 1);
    _pages.add(next);
    // The keyboard goes along, or it would be lost with the page it was on.
    if (hadFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Whoever took the keyboard meanwhile keeps it, such as a field that
        // was opened for the person.
        if (!mounted || !_lostOr(top)) return;
        next.focus.traversalDescendants.firstOrNull?.requestFocus();
      });
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _motion.value = 1;
      });
    } else {
      unawaited(_motion.forward(from: 0));
    }
  }

  /// Whether the keyboard is still on [page], or nowhere since it left.
  bool _lostOr(_DrillPage page) =>
      page.focus.hasFocus ||
      FocusManager.instance.primaryFocus is FocusScopeNode?;

  void _settled(AnimationStatus status) {
    if (!status.isCompleted || _pages.length == 1) return;
    final gone = _pages.sublist(0, _pages.length - 1);
    setState(() => _pages.removeRange(0, _pages.length - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final page in gone) {
        page.focus.dispose();
      }
    });
  }

  @override
  void dispose() {
    _motion.dispose();
    for (final page in _pages) {
      page.focus.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (final page in _pages)
          ExcludeInteraction(
            key: ObjectKey(page),
            excluding: page != _pages.last,
            child: FadeTransition(
              opacity: _motion.drive(_Progress((at) => page.at(at).$2)),
              child: Slide(
                position: _motion.drive(
                  _Progress((at) => Offset(page.at(at).$1, 0)),
                ),
                child: Focus(focusNode: page.focus, child: page.child),
              ),
            ),
          ),
      ],
    ),
  );
}

class _DrillPage {
  _DrillPage({required this.id, required this.depth, required this.child});

  final Object id;
  final int depth;
  Widget child;
  final focus = FocusNode(
    debugLabel: "DrillIn page",
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// How far aside it is, in widths of the page, and how much of it shows.
  (double, double) from = (0, 1);
  (double, double) to = (0, 1);

  static const _slide = Cubic(0.2, 0.9, 0.2, 1);

  /// What leaves is gone before what comes shows, so their texts never mix.
  static const _leave = Interval(0, _turns);
  static const _come = Interval(_turns, 0.7);
  static const _turns = 0.28;

  (double, double) at(double progress) => (
    lerpDouble(from.$1, to.$1, _slide.transform(progress))!,
    lerpDouble(
      from.$2,
      to.$2,
      (to.$2 == 0 ? _leave : _come).transform(progress),
    )!,
  );

  /// Turns to another place from wherever it is at [progress].
  void go(double progress, {required (double, double) to}) {
    from = at(progress);
    this.to = to;
  }
}

class _Progress<T> extends Animatable<T> {
  const _Progress(this.read);

  final T Function(double at) read;

  @override
  T transform(double t) => read(t);
}
