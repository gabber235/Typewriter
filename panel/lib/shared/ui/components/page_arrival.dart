import "package:typewriter_panel/typewriter_panel.dart";

/// Brings a page in with the same front of light that turns a [Shimmer] into
/// what loaded, and takes the one before it away.
class PageArrival extends StatelessWidget {
  const PageArrival({
    required this.arriving,
    required this.leaving,
    required this.child,
    super.key,
  });

  /// Short, since a person goes between pages all day.
  static const takes = Duration(milliseconds: 280);

  /// How much of the page is there, and how much of the next one.
  final Animation<double> arriving;
  final Animation<double> leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) => LightSweep(
    presence: ReverseAnimation(leaving),
    side: LightSide.ahead,
    child: LightSweep(presence: arriving, side: LightSide.behind, child: child),
  );
}
