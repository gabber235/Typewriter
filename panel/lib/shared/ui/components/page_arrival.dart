import "package:typewriter_panel/typewriter_panel.dart";

/// Brings a page in with the same front of light that turns a [Shimmer] into
/// what loaded, and takes the one before it away. What [Rises] on the page
/// comes to rest a moment after the light has passed.
///
/// Going back looks the same as going on: the page that comes back arrives, and
/// the one on top of it leaves.
class PageArrival extends StatelessWidget {
  const PageArrival({
    required this.arriving,
    required this.leaving,
    required this.child,
    super.key,
  });

  /// Short, since a person goes between pages all day.
  static const takes = Duration(milliseconds: 400);

  /// When the front of light is on its way in that time. The rest is for the
  /// last things that rise.
  static const front = Interval(0, 0.7);

  /// How much of the page is there, and how much of the next one.
  final Animation<double> arriving;
  final Animation<double> leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) => _Passing(
    presence: ReverseAnimation(leaving),
    child: _Passing(presence: arriving, child: child),
  );
}

/// Lets a front of light bring [child] as its [presence] grows, and another one
/// take it as that shrinks. One that turns around on its way goes back.
class _Passing extends StatefulWidget {
  const _Passing({required this.presence, required this.child});

  final Animation<double> presence;
  final Widget child;

  @override
  State<_Passing> createState() => _PassingState();
}

class _PassingState extends State<_Passing> {
  /// What is still in time from 1 back to 0 as [PageArrival.front] is on the
  /// way up, so what leaves goes along with what comes.
  static const _leaves = Interval(0.3, 1);

  late LightSide _side = _sideOf(widget.presence.status) ?? LightSide.behind;

  /// Only something that is all there or not there at all can change its side
  /// without anyone seeing it.
  static LightSide? _sideOf(AnimationStatus status) => switch (status) {
    AnimationStatus.completed => LightSide.ahead,
    AnimationStatus.dismissed => LightSide.behind,
    AnimationStatus.forward || AnimationStatus.reverse => null,
  };

  @override
  void initState() {
    super.initState();
    widget.presence.addStatusListener(_turned);
  }

  @override
  void didUpdateWidget(_Passing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.presence == widget.presence) return;
    oldWidget.presence.removeStatusListener(_turned);
    widget.presence.addStatusListener(_turned);
    _side = _sideOf(widget.presence.status) ?? _side;
  }

  @override
  void dispose() {
    widget.presence.removeStatusListener(_turned);
    super.dispose();
  }

  void _turned(AnimationStatus status) {
    final side = _sideOf(status);
    if (side == null || side == _side) return;
    _side = side;
    // A navigator also tells this while it builds.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => LightSweep(
    presence: widget.presence.drive(
      CurveTween(
        curve: switch (_side) {
          LightSide.behind => PageArrival.front,
          LightSide.ahead => _leaves,
        },
      ),
    ),
    rising: widget.presence,
    side: _side,
    child: widget.child,
  );
}
