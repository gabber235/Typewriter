import "package:typewriter_panel/typewriter_panel.dart";

/// A [Flex] that cuts off what has no room on the ground of a resource, where
/// another one reports a mistake. How large that ground is depends on the place
/// a person gave it, not on whoever wrote the layout.
class RoomFlex extends Flex {
  const RoomFlex({
    required super.direction,
    super.mainAxisSize,
    super.mainAxisAlignment,
    super.crossAxisAlignment,
    super.spacing,
    super.children,
    super.key,
  });

  @override
  RenderFlex createRenderObject(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ResourceRoom>() == null
      ? super.createRenderObject(context)
      : _RenderRoomFlex(
          direction: direction,
          mainAxisAlignment: mainAxisAlignment,
          mainAxisSize: mainAxisSize,
          crossAxisAlignment: crossAxisAlignment,
          textDirection: getEffectiveTextDirection(context),
          verticalDirection: verticalDirection,
          textBaseline: textBaseline,
          spacing: spacing,
        );
}

class _RenderRoomFlex extends RenderFlex {
  _RenderRoomFlex({
    required super.direction,
    required super.mainAxisAlignment,
    required super.mainAxisSize,
    required super.crossAxisAlignment,
    required super.textDirection,
    required super.verticalDirection,
    required super.textBaseline,
    required super.spacing,
  });

  final _cut = LayerHandle<ClipRectLayer>();

  bool get _fits {
    final box = (Offset.zero & size).inflate(precisionErrorTolerance);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final at = (child.parentData! as FlexParentData).offset & child.size;
      if (box.expandToInclude(at) != box) return false;
    }
    return true;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_fits) {
      _cut.layer = null;
      return defaultPaint(context, offset);
    }
    _cut.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      defaultPaint,
      oldLayer: _cut.layer,
    );
  }

  @override
  void dispose() {
    _cut.layer = null;
    super.dispose();
  }
}
