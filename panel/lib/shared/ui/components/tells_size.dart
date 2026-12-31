import "package:typewriter_panel/typewriter_panel.dart";

/// Tells how large its child is once that is laid out, and again each time it
/// changes, for what makes room for it elsewhere.
class TellsSize extends SingleChildRenderObjectWidget {
  const TellsSize({required this.onSize, required super.child, super.key});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTellsSize(onSize);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTellsSize).onSize = onSize;
}

class _RenderTellsSize extends RenderProxyBox {
  _RenderTellsSize(this.onSize);

  ValueChanged<Size> onSize;
  Size? _told;

  @override
  void performLayout() {
    super.performLayout();
    if (_told == size) return;
    final told = _told = Size.copy(size);
    // Nothing can be built again while this is laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached && _told == told) onSize(told);
    });
  }
}
