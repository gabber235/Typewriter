import "package:typewriter_panel/typewriter_panel.dart";

/// Shows [builder] on a menu at the global [at], such as below a button or at
/// the pointer, and returns what it pops. It stays inside the screen, and a press
/// beside it returns null. [label] is what dismissing it does.
Future<T?> showMenuAt<T>(
  BuildContext context,
  Offset at, {
  required String label,
  required WidgetBuilder builder,
}) => PanelRoot.navigatorOf(context).push(
  GrowingRoute<T>(
    from: at & Size.zero,
    barrierLabel: label,
    builder: (context) => CustomSingleChildLayout(
      delegate: _MenuAtLayout(at),
      child: MenuSurface(child: Builder(builder: builder)),
    ),
  ),
);

class _MenuAtLayout extends SingleChildLayoutDelegate {
  const _MenuAtLayout(this.at);

  final Offset at;

  /// What stays free between the menu and the edge of the screen.
  static const _margin = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.deflate(const EdgeInsets.all(_margin)).loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    at.dx.clamp(_margin, max(_margin, size.width - childSize.width - _margin)),
    at.dy.clamp(
      _margin,
      max(_margin, size.height - childSize.height - _margin),
    ),
  );

  @override
  bool shouldRelayout(_MenuAtLayout old) => at != old.at;
}
