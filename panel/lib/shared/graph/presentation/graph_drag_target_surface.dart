import "package:typewriter_panel/typewriter_panel.dart";

/// Render slots for the graph and its scene positioned drop target.
enum GraphDragTargetSlot { graph, dragTarget }

/// Paints the graph and overlays a drop target across the visible scene.
///
/// The overlay is enabled only when moving is supported. Hit testing first
/// inspects graph metadata, allowing the source region to accept its own drag
/// while other marked regions block the overlay.
class GraphDragTargetSurface
    extends
        SlottedMultiChildRenderObjectWidget<GraphDragTargetSlot, RenderBox> {
  const GraphDragTargetSurface({
    required this.viewport,
    required this.enabled,
    required this.dragState,
    required this.graph,
    required this.dragTarget,
    this.onSignal,
    super.key,
  });

  final Rect viewport;
  final bool enabled;
  final ValueListenable<GraphDragSession?> dragState;
  final Widget graph;
  final Widget dragTarget;

  /// Hears a wheel over the graph before the viewer around it does.
  final PointerSignalEventListener? onSignal;

  @override
  Iterable<GraphDragTargetSlot> get slots => GraphDragTargetSlot.values;

  @override
  Widget? childForSlot(GraphDragTargetSlot slot) {
    return switch (slot) {
      GraphDragTargetSlot.graph => graph,
      GraphDragTargetSlot.dragTarget => enabled ? dragTarget : null,
    };
  }

  @override
  RenderGraphDragTargetSurface createRenderObject(BuildContext context) {
    return RenderGraphDragTargetSurface(
      viewport: viewport,
      enabled: enabled,
      dragState: dragState,
    )..onSignal = onSignal;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGraphDragTargetSurface renderObject,
  ) {
    renderObject
      ..viewport = viewport
      ..enabled = enabled
      ..dragState = dragState
      ..onSignal = onSignal;
  }
}

/// Marks a node region so the graph drop overlay can avoid intercepting it.
class GraphDragTargetRegion extends StatelessWidget {
  const GraphDragTargetRegion({
    required this.targetId,
    required this.child,
    super.key,
  });

  final GraphIdentifier targetId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MetaData(
      metaData: _GraphDragTargetRegionMarker(targetId),
      child: child,
    );
  }
}

class _GraphDragTargetRegionMarker {
  const _GraphDragTargetRegionMarker(this.targetId);

  final GraphIdentifier targetId;
}

/// Render object that positions the graph and scene sized drop overlay.
class RenderGraphDragTargetSurface extends RenderBox
    with SlottedContainerRenderObjectMixin<GraphDragTargetSlot, RenderBox> {
  RenderGraphDragTargetSurface({
    required this._viewport,
    required this._enabled,
    required this._dragState,
  });

  Rect _viewport;
  Rect get viewport => _viewport;
  set viewport(Rect value) {
    if (_viewport == value) return;
    _viewport = value;
    markNeedsLayout();
  }

  bool _enabled;
  bool get enabled => _enabled;
  set enabled(bool value) {
    if (_enabled == value) return;
    _enabled = value;
    markNeedsLayout();
  }

  ValueListenable<GraphDragSession?> _dragState;
  ValueListenable<GraphDragSession?> get dragState => _dragState;
  set dragState(ValueListenable<GraphDragSession?> value) {
    if (_dragState == value) return;
    _dragState = value;
  }

  PointerSignalEventListener? onSignal;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerSignalEvent) onSignal?.call(event);
  }

  @override
  void performLayout() {
    final graph = childForSlot(GraphDragTargetSlot.graph);
    final dragTarget = childForSlot(GraphDragTargetSlot.dragTarget);
    if (graph != null) {
      graph.layout(const BoxConstraints());
      (graph.parentData! as BoxParentData).offset = Offset.zero;
    }
    if (enabled && dragTarget != null) {
      dragTarget.layout(BoxConstraints.tight(viewport.size));
      (dragTarget.parentData! as BoxParentData).offset = viewport.topLeft;
    }
    size = const Size(1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final graph = childForSlot(GraphDragTargetSlot.graph);
    final dragTarget = childForSlot(GraphDragTargetSlot.dragTarget);
    if (enabled && dragTarget != null) {
      final parentData = dragTarget.parentData! as BoxParentData;
      context.paintChild(dragTarget, parentData.offset + offset);
    }
    if (graph != null) {
      final parentData = graph.parentData! as BoxParentData;
      context.paintChild(graph, parentData.offset + offset);
    }
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!hitTestChildren(result, position: position) &&
        !hitTestSelf(position)) {
      return false;
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final graph = childForSlot(GraphDragTargetSlot.graph);
    final dragTarget = childForSlot(GraphDragTargetSlot.dragTarget);
    var anyHit = false;
    final initialPathLength = result.path.length;
    if (graph != null) {
      anyHit = _hitChild(result, position, graph);
    }
    final blocksGraphDrag = result.path
        .skip(initialPathLength)
        .map((entry) => entry.target)
        .whereType<RenderMetaData>()
        .map((target) => target.metaData)
        .whereType<_GraphDragTargetRegionMarker>()
        .any((marker) => marker.targetId != dragState.value?.source);

    if (enabled && dragTarget != null && !blocksGraphDrag) {
      anyHit = _hitChild(result, position, dragTarget) || anyHit;
    }

    return anyHit;
  }

  bool _hitChild(BoxHitTestResult result, Offset position, RenderBox child) {
    final parentData = child.parentData! as BoxParentData;
    return result.addWithPaintOffset(
      offset: parentData.offset,
      position: position,
      hitTest: (result, transformed) {
        return child.hitTest(result, position: transformed);
      },
    );
  }

  @override
  bool hitTestSelf(Offset position) => true;
}
