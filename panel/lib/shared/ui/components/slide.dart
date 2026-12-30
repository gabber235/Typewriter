import "package:typewriter_panel/typewriter_panel.dart";

/// Paints [child] moved by [position], in shares of its own size, without
/// moving anything around it.
///
/// Use it instead of Flutter's SlideTransition and FractionalTranslation. In a
/// debug build those fail when a mouse is over them while a list inside
/// scrolls by itself, and from then on the panel hears no mouse at all.
class Slide extends AnimatedWidget {
  const Slide({
    required Animation<Offset> position,
    required this.child,
    super.key,
  }) : super(listenable: position);

  final Widget child;

  @override
  Widget build(BuildContext context) => _Moved(
    translation: (listenable as Animation<Offset>).value,
    child: child,
  );
}

class _Moved extends FractionalTranslation {
  const _Moved({required super.translation, super.child});

  @override
  RenderFractionalTranslation createRenderObject(BuildContext context) =>
      _RenderMoved(translation: translation);
}

class _RenderMoved extends RenderFractionalTranslation {
  _RenderMoved({required super.translation});

  /// Finds the child where it was last painted, also when it waits for its
  /// next layout.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: translation.scale(size.width, size.height),
        position: position,
        hitTest: (result, position) =>
            child?.hitTest(result, position: position) ?? false,
      );
}
