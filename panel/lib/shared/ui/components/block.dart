import "package:typewriter_panel/typewriter_panel.dart";

/// A card for things that belong together, which stands out from what it lies on
/// by its color alone. One inside another has the color of what lies below both,
/// and a smaller corner.
///
/// While its child takes no room, neither does the block.
class Block extends StatelessWidget {
  const Block({
    required this.child,
    this.room = const EdgeInsets.all(14),
    super.key,
  });

  final Widget child;

  /// What stays free around the child.
  final EdgeInsets room;

  static const _radii = [12.0, 10.0, 8.0];

  /// How many blocks lie around [context].
  static int depthOf(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<BlockDepth>()?.depth ?? -1) +
      1;

  /// What a block that lies on [context] is colored with.
  static Color fillOf(BuildContext context) {
    final colors = context.colors;
    return Surface.colorOf(context) == colors.surface
        ? colors.panel
        : colors.surface;
  }

  @override
  Widget build(BuildContext context) {
    final depth = depthOf(context);
    final fill = fillOf(context);
    return Semantics(
      container: true,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(
          _radii[min(depth, _radii.length - 1)],
        ),
        child: Surface(
          color: fill,
          child: BlockDepth(
            depth: depth,
            child: RoomAround(room: room, child: child),
          ),
        ),
      ),
    );
  }
}

/// How deep the blocks around [child] lie in each other.
class BlockDepth extends InheritedWidget {
  const BlockDepth({required this.depth, required super.child, super.key});

  final int depth;

  @override
  bool updateShouldNotify(BlockDepth old) => depth != old.depth;
}

/// Keeps [room] around its child, and takes none itself while that shows
/// nothing.
class RoomAround extends SingleChildRenderObjectWidget {
  const RoomAround({required this.room, required super.child, super.key});

  final EdgeInsets room;

  @override
  RenderRoomAround createRenderObject(BuildContext context) =>
      RenderRoomAround(room);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRoomAround renderObject,
  ) => renderObject.room = room;
}

class RenderRoomAround extends RenderShiftedBox {
  RenderRoomAround(this._room) : super(null);

  EdgeInsets get room => _room;
  EdgeInsets _room;
  set room(EdgeInsets room) {
    if (room == _room) return;
    _room = room;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      (child?.getMinIntrinsicWidth(height) ?? 0) + _room.horizontal;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(height) ?? 0) + _room.horizontal;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _around(child?.getMinIntrinsicHeight(_inside(width)) ?? 0);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _around(child?.getMaxIntrinsicHeight(_inside(width)) ?? 0);

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeAround(child!.getDryLayout(constraints.deflate(_room)), constraints);

  double _inside(double width) => max(0, width - _room.horizontal);

  double _around(double height) => height > 0 ? height + _room.vertical : 0;

  Size _sizeAround(Size child, BoxConstraints constraints) => constraints
      .constrain(child.height > 0 ? _room.inflateSize(child) : child);

  @override
  void performLayout() {
    final child = this.child!
      ..layout(constraints.deflate(_room), parentUsesSize: true);
    (child.parentData! as BoxParentData).offset = child.size.height > 0
        ? _room.topLeft
        : Offset.zero;
    size = _sizeAround(child.size, constraints);
  }
}
