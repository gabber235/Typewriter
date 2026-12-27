import "package:typewriter_panel/typewriter_panel.dart";

/// A card that points at the button it belongs to and says something about it.
class ButtonCard extends StatelessWidget {
  const ButtonCard({
    required this.layout,
    required this.arrival,
    required this.child,
    super.key,
  });

  /// Where the button is, as its [OverlayPortal] tells.
  final OverlayChildLayoutInfo layout;
  final Animation<double> arrival;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final button = MatrixUtils.transformRect(
      layout.childPaintTransform,
      Offset.zero & layout.childSize,
    );
    final above = button.top >= _roomAbove;
    return FadeTransition(
      opacity: arrival,
      child: ScaleTransition(
        alignment: Alignment(
          button.center.dx / layout.overlaySize.width * 2 - 1,
          button.center.dy / layout.overlaySize.height * 2 - 1,
        ),
        scale: Tween<double>(
          begin: 0.9,
          end: 1,
        ).animate(CurvedAnimation(parent: arrival, curve: Curves.easeOutBack)),
        child: Stack(
          children: [
            Positioned(
              left: button.center.dx - _arrow / 2,
              top: above
                  ? button.top - _gap - _arrow / 2 - 1
                  : button.bottom + _gap - _arrow / 2 + 1,
              child: Transform.rotate(
                angle: pi / 4,
                child: SizedBox.square(
                  dimension: _arrow,
                  child: ColoredBox(color: colors.surfaceEmphasized),
                ),
              ),
            ),
            CustomSingleChildLayout(
              delegate: _BesideButton(button, above: above),
              child: Material(
                type: MaterialType.transparency,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceEmphasized,
                    borderRadius: context.shapes.largeBorderRadius,
                    boxShadow: [
                      BoxShadow(
                        color: colors.shadow.withValues(alpha: 0.4),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How a [ButtonCard] comes and goes.
AnimationController useButtonCardArrival() => useAnimationController(
  duration: const Duration(milliseconds: 180),
  reverseDuration: const Duration(milliseconds: 90),
);

const _gap = 12.0;
const _arrow = 12.0;

/// With less room than this above the button, the card goes below it.
const _roomAbove = 120.0;
const _edge = 12.0;

/// Above the button, or below it without room there; always inside the window.
final class _BesideButton extends SingleChildLayoutDelegate {
  const _BesideButton(this.button, {required this.above});

  final Rect button;
  final bool above;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: min(340, constraints.maxWidth - _edge * 2));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    return Offset(
      clampDouble(
        button.center.dx - childSize.width / 2,
        _edge,
        max(_edge, size.width - childSize.width - _edge),
      ),
      above ? button.top - _gap - childSize.height : button.bottom + _gap,
    );
  }

  @override
  bool shouldRelayout(_BesideButton old) =>
      old.button != button || old.above != above;
}
