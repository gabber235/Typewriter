import "package:typewriter_panel/typewriter_panel.dart";

/// Lets a row come and go. It makes room first and then shows itself, and
/// leaves the other way around, so it never stands on top of another row.
///
/// Nothing overshoots. Everything below it moves along, and a whole list that
/// bounces is hard to follow. Reordered rows glide by themselves, see
/// [AnimatedRows].
class RowTransition extends StatelessWidget {
  const RowTransition({
    required this.child,
    required this.animation,
    super.key,
  });

  /// How long a row takes to come.
  static const arrival = Duration(milliseconds: 340);

  /// How long a row takes to go.
  static const departure = Duration(milliseconds: 260);

  final Widget child;
  final Animation<double> animation;

  static const _room = Interval(0, 0.72, curve: Curves.easeInOutCubic);
  static const _look = Interval(0.42, 1, curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final along = clampDouble(animation.value, 0, 1);
      final look = _look.transform(along);
      return Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: _room.transform(along),
        child: Opacity(
          opacity: look,
          child: Transform.scale(scale: 0.96 + 0.04 * look, child: child),
        ),
      );
    },
  );
}
