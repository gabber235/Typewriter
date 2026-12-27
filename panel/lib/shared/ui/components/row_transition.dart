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

  /// How long a row takes to its new place. It is almost there after half of
  /// it, and settles in the rest.
  static const move = Duration(milliseconds: 760);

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
/// rows around it glide there meanwhile, see [RowGlide]. A row that [leaves]
/// fades out over what takes its place, without room of its own.
class RowFade extends StatelessWidget {
  const RowFade({
    required this.animation,
    required this.child,
    this.order = 0,
    this.leaves = false,
    super.key,
  });

  /// How long a row takes to come, with the wait for the ones before it.
  static const arrival = Duration(milliseconds: 380);

  /// How long a row takes to go.
  static const departure = Duration(milliseconds: 110);

  final Animation<double> animation;

  /// How many rows come before this one.
  final int order;
  final bool leaves;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = min(order, AnimatedRows.mostArrivals) * 0.045;
    final look = leaves
        ? animation
        : animation.drive(
            CurveTween(
              curve: Interval(start, start + 0.45, curve: Curves.easeOut),
            ),
          );
    return IgnorePointer(
      ignoring: leaves,
      child: ExcludeSemantics(
        excluding: leaves,
        child: ExcludeFocus(
          excluding: leaves,
          child: _RowRoom(
            none: leaves,
            child: AnimatedBuilder(
              animation: look,
              builder: (context, child) => Transform.translate(
                offset: Offset(
                  0,
                  leaves ? 0 : context.spacing.space2 * (1 - look.value),
                ),
                child: child,
              ),
              child: FadeTransition(opacity: look, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _RowRoom extends SingleChildRenderObjectWidget {
  const _RowRoom({required this.none, required super.child});

  final bool none;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRowRoom(none);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderRowRoom).none = none;
}

class _RenderRowRoom extends RenderProxyBox {
  _RenderRowRoom(this._none);

  bool _none;
  bool get none => _none;
  set none(bool value) {
    if (_none == value) return;
    _none = value;
    markNeedsLayout();
  }

  /// A list does not paint a row without any height.
  static const _least = 0.01;

  @override
  void performLayout() {
    super.performLayout();
    if (none) size = constraints.constrain(Size(size.width, _least));
  }
}
