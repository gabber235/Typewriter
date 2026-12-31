import "package:typewriter_panel/typewriter_panel.dart";

/// Builds a child for the size of its place, like [LayoutBuilder], also inside
/// a widget that asks its children how large they would like to be.
///
/// The answer to that is the one of the child built last. Use it only for a
/// child that would like about the same size in every place.
class PlaceBuilder extends ConstrainedLayoutBuilder<BoxConstraints> {
  const PlaceBuilder({required super.builder, super.key});

  @override
  RenderAbstractLayoutBuilderMixin<BoxConstraints, RenderBox>
  createRenderObject(BuildContext context) => _RenderPlaceBuilder();
}

class _RenderPlaceBuilder extends RenderProxyBox
    with
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<BoxConstraints, RenderBox> {
  @override
  void performLayout() {
    runLayoutCallback();
    super.performLayout();
  }
}
