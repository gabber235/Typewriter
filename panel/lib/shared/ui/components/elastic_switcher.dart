import "package:typewriter_panel/typewriter_panel.dart";

/// Switches keyed content with the panel's standard elastic size and scale
/// transition.
///
/// The child identity controls when a transition starts. Timing is intentionally
/// fixed so loading and status changes share one motion treatment. The widget
/// owns no application state.
class ElasticSwitcher extends StatelessWidget {
  const ElasticSwitcher({required this.child, super.key});

  /// The widget to display. Change its runtime type or key to start a transition.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final disableAnimation = MediaQuery.disableAnimationsOf(context);
    if (disableAnimation) return child ?? const SizedBox.shrink();
    final sizeDuraiton = 1000.ms;
    final scaleDuration = 800.ms;

    return _SwitchingSize(
      duration: sizeDuraiton,
      curve: const ElasticOutCurve(0.9),
      child: AnimatedSwitcher(
        duration: scaleDuration,
        transitionBuilder: (child, animation) {
          return ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: const Interval(0.2, 1.0, curve: ElasticOutCurve(0.7)),
              reverseCurve: const Interval(
                0.8,
                1.0,
                curve: Curves.fastLinearToSlowEaseIn,
              ),
            ),
            child: child,
          );
        },
        child: child,
      ),
    );
  }
}

/// From a parent that lays its child out several times in one frame, such as an
/// app bar, which measures an item before it gives it room.
abstract class RepeatedConstraints extends BoxConstraints {
  const RepeatedConstraints({super.minWidth, super.maxWidth, super.maxHeight});
}

/// An [AnimatedSize] that also comes to rest under [RepeatedConstraints].
class _SwitchingSize extends StatefulWidget {
  const _SwitchingSize({
    required this.duration,
    required this.curve,
    required this.child,
  });

  final Duration duration;
  final Curve curve;
  final Widget child;

  @override
  State<_SwitchingSize> createState() => _SwitchingSizeState();
}

class _SwitchingSizeState extends State<_SwitchingSize>
    with SingleTickerProviderStateMixin {
  @override
  Widget build(BuildContext context) => _SwitchingSizeLayout(
    vsync: this,
    duration: widget.duration,
    curve: widget.curve,
    child: widget.child,
  );
}

class _SwitchingSizeLayout extends SingleChildRenderObjectWidget {
  const _SwitchingSizeLayout({
    required this.vsync,
    required this.duration,
    required this.curve,
    required super.child,
  });

  final TickerProvider vsync;
  final Duration duration;
  final Curve curve;

  @override
  _RenderSwitchingSize createRenderObject(BuildContext context) =>
      _RenderSwitchingSize(
        vsync: vsync,
        duration: duration,
        curve: curve,
        alignment: Alignment.center,
        clipBehavior: Clip.none,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSwitchingSize renderObject,
  ) {
    renderObject
      ..vsync = vsync
      ..duration = duration
      ..curve = curve;
  }
}

class _RenderSwitchingSize extends RenderAnimatedSize {
  _RenderSwitchingSize({
    required super.vsync,
    required super.duration,
    required super.curve,
    required super.alignment,
    required super.clipBehavior,
  });

  @override
  void performLayout() {
    final child = this.child;
    if (child == null || constraints is! RepeatedConstraints) {
      return super.performLayout();
    }
    // Those are several sizes in every frame, and following them all would
    // start the animation over in each of them.
    child.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(child.size);
    alignChild();
  }

  // The inherited one asks whether to clip, which only its own layout knows.
  // Nothing is ever clipped here.
  @override
  void paint(PaintingContext context, Offset offset) {
    if (child case final child?) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }
}
