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

/// Lets a row come and go in a list that has its new shape at once, for results
/// that change with every letter.
///
/// A new row fades in where it belongs, the first ones after each other. The
/// rows around it glide there meanwhile, see [RowGlide].
class RowArrival extends StatelessWidget {
  const RowArrival({
    required this.animation,
    required this.child,
    this.order = 0,
    super.key,
  });

  /// How long a row takes to come, with the wait for the ones before it.
  static const duration = Duration(milliseconds: 380);

  final Animation<double> animation;

  /// How many rows come before this one.
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = min(order, AnimatedRows.mostArrivals) * 0.045;
    final look = animation.drive(
      CurveTween(curve: Interval(start, start + 0.45, curve: Curves.easeOut)),
    );
    return AnimatedBuilder(
      animation: look,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, context.spacing.space2 * (1 - look.value)),
        child: child,
      ),
      child: FadeTransition(opacity: look, child: child),
    );
  }
}

/// Fades a row out over what takes its place, without room of its own.
class RowDeparture extends StatelessWidget {
  const RowDeparture({required this.animation, required this.child, super.key});

  static const duration = Duration(milliseconds: 110);

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: ExcludeFocus(
        child: _Roomless(
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
    ),
  );
}

class _Roomless extends SingleChildRenderObjectWidget {
  const _Roomless({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRoomless();
}

class _RenderRoomless extends RenderProxyBox {
  /// A list does not paint a row without any height.
  static const _height = 0.01;

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(Size(child!.size.width, _height));
  }
}
