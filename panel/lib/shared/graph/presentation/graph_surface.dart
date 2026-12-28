import "package:typewriter_panel/typewriter_panel.dart";

/// Widget bridge for the graph render object and its visible node children.
///
/// Children are culled before construction, but [layout] still contains every
/// placement so edges can resolve against the complete snapshot.
class GraphSurface extends MultiChildRenderObjectWidget {
  GraphSurface({
    required this.layout,
    required this.viewport,
    required this.dotColor,
    required List<GraphPlacedElement> visibleElements,
    required Widget Function(GraphPlacedElement placed) buildChild,
    super.key,
  }) : visibleIds = Set.unmodifiable(
         visibleElements.map((placed) => placed.id),
       ),
       super(
         children: [
           for (final placed in visibleElements)
             GraphSurfaceChild(
               key: ValueKey(placed.id),
               placed: placed,
               child: buildChild(placed),
             ),
         ],
       );

  final GraphLayoutResult layout;
  final Rect viewport;
  final Color dotColor;
  final Set<GraphIdentifier> visibleIds;

  @override
  RenderGraphSurface createRenderObject(BuildContext context) {
    return RenderGraphSurface(
      layout: layout,
      viewport: viewport,
      dotColor: dotColor,
      visibleIds: visibleIds,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGraphSurface renderObject,
  ) {
    renderObject
      ..graphLayout = layout
      ..viewport = viewport
      ..dotColor = dotColor
      ..visibleIds = visibleIds;
  }
}

/// Supplies a child's scene placement to [RenderGraphSurface].
class GraphSurfaceChild extends ParentDataWidget<GraphSurfaceParentData> {
  const GraphSurfaceChild({
    required this.placed,
    required super.child,
    super.key,
  });

  final GraphPlacedElement placed;

  @override
  void applyParentData(RenderObject renderObject) {
    final parentData = renderObject.parentData! as GraphSurfaceParentData;
    if (parentData.placed == placed) return;
    parentData.placed = placed;
    final parent = renderObject.parent;
    if (parent is RenderObject) parent.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => GraphSurface;
}

/// Parent data carrying scene placement from [GraphSurfaceChild] to the render object.
class GraphSurfaceParentData extends ContainerBoxParentData<RenderBox> {
  GraphPlacedElement? placed;
}

/// Lays out, paints, and hit tests visible graph nodes and connections.
///
/// Node widgets own their content. This render object owns scene coordinates,
/// grid dots, edge arrows, and visibility dependent edge painting.
class RenderGraphSurface extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, GraphSurfaceParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, GraphSurfaceParentData> {
  RenderGraphSurface({
    required this._layout,
    required this._viewport,
    required this._dotColor,
    required this._visibleIds,
  });

  GraphLayoutResult _layout;
  GraphLayoutResult get graphLayout => _layout;
  set graphLayout(GraphLayoutResult value) {
    if (identical(_layout, value)) return;
    _layout = value;
    markNeedsLayout();
  }

  Rect _viewport;
  Rect get viewport => _viewport;
  set viewport(Rect value) {
    if (_viewport == value) return;
    _viewport = value;
    markNeedsPaint();
  }

  Color _dotColor;
  Color get dotColor => _dotColor;
  set dotColor(Color value) {
    if (_dotColor == value) return;
    _dotColor = value;
    markNeedsPaint();
  }

  Set<GraphIdentifier> _visibleIds;
  Set<GraphIdentifier> get visibleIds => _visibleIds;
  set visibleIds(Set<GraphIdentifier> value) {
    if (setEquals(_visibleIds, value)) return;
    _visibleIds = value;
    markNeedsPaint();
  }

  /// Edges attached to currently mounted nodes, exposed for render tests.
  @visibleForTesting
  List<GraphPlacedEdge> get visibleEdges =>
      graphLayout.edgesFor(visibleIds, viewport: viewport);

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! GraphSurfaceParentData) {
      child.parentData = GraphSurfaceParentData();
    }
  }

  @override
  void performLayout() {
    var child = firstChild;
    while (child != null) {
      final parentData = child.parentData! as GraphSurfaceParentData;
      final placed = parentData.placed;
      assert(placed != null, "Graph placement must be provided");
      child.layout(
        BoxConstraints(
          minWidth: graphLayout.data.cellSize,
          minHeight: graphLayout.data.cellSize,
          maxWidth: placed!.bounds.width,
          maxHeight: placed.bounds.height,
        ),
      );

      parentData.offset = placed.position;
      child = parentData.nextSibling;
    }
    size = const Size(1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _paintDots(context, offset);
    _paintEdges(context, offset);
    defaultPaint(context, offset);
  }

  void _paintDots(PaintingContext context, Offset offset) {
    final cellSize = graphLayout.data.cellSize;
    final pattern = _dotPattern;
    final spacing = cellSize * pattern.stride;
    final nextStride = pattern.stride * 2;

    final startX = (viewport.left / spacing).ceil() * spacing;

    final startY = (viewport.top / spacing).ceil() * spacing;

    final opaquePaint = Paint()..color = dotColor;
    final fadingPaint = Paint()
      ..color = dotColor.withValues(alpha: dotColor.a * pattern.fadingOpacity);
    for (var x = startX; x <= viewport.right; x += spacing) {
      final column = (x / cellSize).round();
      for (var y = startY; y <= viewport.bottom; y += spacing) {
        final row = (y / cellSize).round();
        final isRetained = column % nextStride == 0 && row % nextStride == 0;
        if (!isRetained && pattern.fadingOpacity <= 0) continue;
        context.canvas.drawCircle(
          offset + Offset(x, y),
          pattern.radius,
          isRetained ? opaquePaint : fadingPaint,
        );
      }
    }
  }

  _DotPattern get _dotPattern {
    const maximumDotsAcross = 32;
    final visibleGridIntervals =
        max(viewport.width, viewport.height) / graphLayout.data.cellSize;
    final level = max(0.0, log(visibleGridIntervals / maximumDotsAcross) / ln2);
    final completedLevels = level.floor();
    return _DotPattern(
      stride: 1 << completedLevels,
      fadingOpacity: 1 - (level - completedLevels),
      radius: (2 * pow(2, level)).toDouble(),
    );
  }

  void _paintEdges(PaintingContext context, Offset offset) {
    final paint = Paint()
      ..strokeWidth = min(graphLayout.data.cellSize / 10, 3)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final placed in visibleEdges) {
      if (placed.path case final corners?) {
        _paintLed(
          context.canvas,
          offset,
          corners,
          paint..color = placed.edge.color.withValues(alpha: placed.presence),
        );
        continue;
      }
      final source = offset + placed.sourcePoint;
      final target = offset + placed.targetPoint;
      _paintArrow(
        context.canvas,
        source,
        target,
        paint..color = placed.edge.color.withValues(alpha: placed.presence),
      );
    }
  }

  void _paintLed(
    Canvas canvas,
    Offset offset,
    List<Offset> corners,
    Paint paint,
  ) {
    canvas
      ..save()
      ..translate(offset.dx, offset.dy)
      ..drawPath(roundedPath(corners, radius: 12), paint)
      ..restore();
  }

  void _paintArrow(Canvas canvas, Offset source, Offset target, Paint paint) {
    final edgeVector = target - source;
    final edgeLength = edgeVector.distance;
    if (edgeLength == 0) {
      canvas.drawLine(source, target, paint);
      return;
    }

    final direction = edgeVector / edgeLength;
    final targetClearance = min(8.0, edgeLength / 4);
    final arrowTip = target - direction * targetClearance;
    final availableLength = edgeLength - targetClearance;
    final arrowLength = min(
      min(graphLayout.data.cellSize / 4, 12.0),
      availableLength / 2,
    );

    final arrowWidth = arrowLength * 0.75;

    final arrowBase = arrowTip - direction * arrowLength;
    final perpendicular = Offset(-direction.dy, direction.dx) * arrowWidth;

    canvas
      ..drawLine(source, arrowTip, paint)
      ..drawLine(arrowTip, arrowBase + perpendicular, paint)
      ..drawLine(arrowTip, arrowBase - perpendicular, paint);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!hitTestChildren(result, position: position)) return false;
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}

class _DotPattern {
  const _DotPattern({
    required this.stride,
    required this.fadingOpacity,
    required this.radius,
  });

  final int stride;
  final double fadingOpacity;
  final double radius;
}

/// A line along [corners] that turns with [radius], or tighter where the way
/// between two corners is short.
Path roundedPath(List<Offset> corners, {required double radius}) {
  final turns = [
    for (final (index, corner) in corners.indexed)
      if (index == 0 || (corner - corners[index - 1]).distance > 0.01) corner,
  ];
  final path = Path();
  if (turns.length < 2) return path;
  path.moveTo(turns.first.dx, turns.first.dy);
  for (var i = 1; i < turns.length - 1; i++) {
    final corner = turns[i];
    final before = turns[i - 1] - corner;
    final after = turns[i + 1] - corner;
    final room = min(radius, min(before.distance, after.distance) / 2);
    final enter = corner + before / before.distance * room;
    final leave = corner + after / after.distance * room;
    path
      ..lineTo(enter.dx, enter.dy)
      ..quadraticBezierTo(corner.dx, corner.dy, leave.dx, leave.dy);
  }
  return path..lineTo(turns.last.dx, turns.last.dy);
}
