import "package:typewriter_panel/typewriter_panel.dart";

/// Supplies one graph projection owner and its physical viewport boundary.
class GraphDrag extends InheritedWidget {
  const GraphDrag({
    required this.controller,
    required this.containsGlobalPosition,
    required super.child,
    super.key,
  });

  final GraphInteractionController controller;
  final bool Function(Offset) containsGlobalPosition;

  @override
  bool updateShouldNotify(covariant GraphDrag oldWidget) =>
      controller != oldWidget.controller;

  static GraphDrag? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GraphDrag>();
}

/// Owns prepared envelopes for one mounted source, including outside a graph.
class GraphDragSource<T extends GraphDragData> {
  GraphDragSource(this._scope, this._rebuild);

  final GraphDrag? _scope;
  final VoidCallback _rebuild;
  bool _closed = false;
  GraphDragPayload<T>? _prepared;
  GraphDragPayload<T>? _active;
  Offset? _startPosition;

  GraphDragPayload<T> get payload => _active ?? _prepared!;

  /// Refreshes the next offer without changing an active avatar snapshot.
  void prepare(T value) {
    if (_closed || _active != null) return;
    final current = _prepared;
    if (current == null || !current.canHover || current.value != value) {
      current?.retire();
      _prepared = GraphDragPayload(value: value);
    }
  }

  /// Where the hand holds it, and how far from the corner of what shows there.
  /// [asItself] tells that this is the element, at the size it has on screen,
  /// and not something smaller that stands for it.
  Offset anchor(
    GraphDragPayload<T> offered,
    Draggable<Object> draggable,
    BuildContext context,
    Offset position, {
    bool asItself = true,
  }) {
    // Each callback captures offered, the same immutable Draggable.data.
    if (!_closed && identical(draggable.data, offered)) {
      _startPosition = position;
    }
    if (!asItself) return offered.anchor = beside;
    final box = context.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(position);
    offered.grip = Offset(
      box.size.width == 0 ? 0.5 : at.dx / box.size.width,
      box.size.height == 0 ? 0.5 : at.dy / box.size.height,
    );
    return offered.anchor = at * scaleOf(box);
  }

  /// What only stands for an element goes beside the pointer.
  static const beside = Offset(-14, -12);

  /// How large [box] is on screen, as on a canvas that is zoomed.
  static double scaleOf(RenderBox box) =>
      box.getTransformTo(null).getMaxScaleOnAxis();

  void begin(GraphDragPayload<T> offered, {required int finger}) {
    final position = _startPosition;
    if (_closed ||
        !identical(_prepared, offered) ||
        position == null ||
        !offered.start(finger: finger)) {
      return;
    }
    _active = offered;
    offered.pointer = position;
    final scope = _scope;
    if (scope != null &&
        !scope.controller.beginDrag(
          offered,
          position,
          inside: scope.containsGlobalPosition(position),
        )) {
      offered.retire();
      _active = null;
    }
  }

  /// Retires this avatar without clearing another source session.
  void end(GraphDragPayload<T> offered) {
    offered.retire();
    _scope?.controller.endDrag(offered);
    if (!identical(_active, offered)) return;
    _active = null;
    if (!_closed) _rebuild();
  }

  /// The source goes away. What a person drags from it stays in their hand.
  void close() {
    if (_closed) return;
    _closed = true;
    final active = _active;
    if (!identical(_prepared, active)) _prepared?.retire();
    // The graph projection cleanup runs safely after source element disposal.
    if (active != null) {
      scheduleMicrotask(() => _scope?.controller.endDrag(active));
    }
  }
}

GraphDragSource<T> useGraphDragSource<T extends GraphDragData>(
  BuildContext context,
  T value,
) {
  final revision = useState(0);
  final scope = GraphDrag.maybeOf(context);
  final source = useMemoized(
    () => GraphDragSource<T>(scope, () => revision.value++),
    [scope?.controller, value.graphId],
  )..prepare(value);
  useEffect(() => source.close, [source]);
  return source;
}
