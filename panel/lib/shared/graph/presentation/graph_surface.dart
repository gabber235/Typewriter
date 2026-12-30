import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

part "graph_surface.freezed.dart";
part "graph_ground_painting.dart";
part "graph_surface_painting.dart";

/// The colors and the type of what a graph draws itself.
@freezed
abstract class GraphSurfaceStyle with _$GraphSurfaceStyle {
  const factory GraphSurfaceStyle({
    required Color dot,

    /// What the graph stands on. Words on a line cover the line with it.
    required Color ground,

    /// What a person looks at: lit lines, the place of a drop, the selection.
    required Color light,
    required Color shadow,
    required TextStyle label,
  }) = _GraphSurfaceStyle;
}

/// What a person looks at or holds in a graph. Its lines are lit, and the
/// others step back.
@freezed
abstract class GraphLight with _$GraphLight {
  const factory GraphLight({
    /// The elements whose lines are lit.
    @Default(<GraphIdentifier>{}) Set<GraphIdentifier> elements,

    /// One line that is lit by itself.
    String? edge,
    @Default(<GraphIdentifier>{}) Set<GraphIdentifier> selected,

    /// The elements that take what a person holds, or null while all of them
    /// are as they are. The others step back.
    Set<GraphIdentifier>? open,

    /// The lines of a [GraphTrail], which are lit whatever a person looks at,
    /// each with how fresh it is.
    @Default(<String, double>{}) Map<String, double> trail,
  }) = _GraphLight;

  const GraphLight._();

  static const none = GraphLight();

  bool lights(GraphEdge line) => shareOf(line) > 0;

  /// How much light [line] has, from 0 to 1.
  double shareOf(GraphEdge line) =>
      (edge == null
          ? elements.contains(line.source) || elements.contains(line.target)
          : line.id == edge)
      ? 1
      : trail[line.id] ?? 0;

  bool lightsAny(Iterable<GraphPlacedEdge> lines) =>
      lines.any((placed) => lights(placed.edge));
}

/// The light of a graph on its way from [before] to [now].
@freezed
abstract class GraphLightTurn with _$GraphLightTurn {
  const factory GraphLightTurn({
    @Default(GraphLight.none) GraphLight now,
    @Default(GraphLight.none) GraphLight before,

    /// How far it went.
    @Default(1.0) double turned,
  }) = _GraphLightTurn;

  static const none = GraphLightTurn();
}

/// Where a hand is with the elements it holds. It changes with every move of a
/// pointer, so the surface hears it by itself and nothing is built for it.
@freezed
abstract class GraphHold with _$GraphHold {
  const factory GraphHold({
    /// How far they are from their place, in scene pixels.
    @Default(Offset.zero) Offset by,

    /// Where they would come to stand.
    @Default(<GraphIdentifier, Rect>{}) Map<GraphIdentifier, Rect> slots,

    /// Lines that tell which elements stand in line with that, from end to end.
    @Default(<(Offset, Offset)>[]) List<(Offset, Offset)> guides,

    /// The carriers they would lie on, and how much each shows it, up to 1.
    @Default(<GraphIdentifier, double>{}) Map<GraphIdentifier, double> grounds,
  }) = _GraphHold;

  static const none = GraphHold();
}

/// What a graph draws around its elements while a person works in it.
@freezed
abstract class GraphMarks with _$GraphMarks {
  const factory GraphMarks({
    /// What a box or the end of a line touches.
    @Default(<GraphIdentifier>{}) Set<GraphIdentifier> touched,

    /// Where the element is that a person resizes.
    Rect? resized,

    /// The corners of a line that a person draws.
    List<Offset>? draft,

    /// The element a person looks at, which has its whole name from afar.
    GraphIdentifier? pointed,
  }) = _GraphMarks;

  static const none = GraphMarks();
}

/// Widget bridge for the graph render object and its visible node children.
///
/// Children are culled before construction, but [layout] still contains every
/// placement so edges can resolve against the complete snapshot.
class GraphSurface extends MultiChildRenderObjectWidget {
  GraphSurface({
    required this.layout,
    required this.viewport,
    required this.style,
    required List<GraphPlacedElement> visibleElements,
    required Widget Function(GraphPlacedElement placed) buildChild,
    this.hold = const AlwaysStoppedAnimation(GraphHold.none),
    this.scale = 1,
    this.light = GraphLightTurn.none,
    this.detail = 1,
    this.marks = GraphMarks.none,
    this.trail,
    this.film = 0,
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

  /// Where the hand is with what [layout] says moves.
  final ValueListenable<GraphHold> hold;
  final Rect viewport;
  final GraphSurfaceStyle style;
  final Set<GraphIdentifier> visibleIds;

  /// How large the scene shows on screen.
  final double scale;
  final GraphLightTurn light;

  /// How much of an element with a sketch shows, from 0 for only its sketch to
  /// 1 for all of it.
  final double detail;
  final GraphMarks marks;

  /// What shows on the [GraphFilm], and how much of the film shows.
  final GraphTrail? trail;
  final double film;

  @override
  RenderGraphSurface createRenderObject(BuildContext context) {
    return RenderGraphSurface(
      layout: layout,
      hold: hold,
      viewport: viewport,
      style: style,
      visibleIds: visibleIds,
      scale: scale,
      lighting: light,
      detail: detail,
      marks: marks,
      trail: trail,
      film: film,
    )..pageLight = .of(context);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGraphSurface renderObject,
  ) {
    renderObject
      ..graphLayout = layout
      ..hold = hold
      ..viewport = viewport
      ..style = style
      ..visibleIds = visibleIds
      ..scale = scale
      ..lighting = light
      ..detail = detail
      ..marks = marks
      ..trail = trail
      ..film = film
      ..pageLight = .of(context);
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
    final before = parentData.placed;
    parentData.placed = placed;
    final parent = renderObject.parent;
    if (before == placed || parent is! RenderObject) return;
    if (before?.bounds.size != placed.bounds.size) {
      return parent.markNeedsLayout();
    }
    parent.markNeedsPaint();
    if (parent is RenderGraphSurface) parent.place(parentData);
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
/// grid dots, lines, what a person draws or holds, and the sketches that stand
/// for elements which are too small to read or not built yet.
class RenderGraphSurface extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, GraphSurfaceParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, GraphSurfaceParentData>,
        DrawsGround {
  RenderGraphSurface({
    required this._layout,
    required this._hold,
    required this._viewport,
    required this._style,
    required this._visibleIds,
    this._scale = 1,
    this._lighting = GraphLightTurn.none,
    this._detail = 1,
    this._marks = GraphMarks.none,
    this._trail,
    this._film = 0,
  });

  GraphLayoutResult _layout;

  /// Everything where it shows, also what a person holds.
  GraphLayoutResult get graphLayout => _shown ??= _hold.value.by == Offset.zero
      ? _layout
      : _layout.holding(_layout.movingIds, _hold.value.by);
  GraphLayoutResult? _shown;
  set graphLayout(GraphLayoutResult value) {
    if (identical(_layout, value)) return;
    // The size of an element comes with its own placement.
    if (_layout.data.cellSize != value.data.cellSize) markNeedsLayout();
    _layout = value;
    _shown = null;
    _placeAll();
    markNeedsPaint();
    if (value.moves) {
      _moved = true;
    } else if (_moved) {
      // A screen reader hears where things stand once they do.
      _moved = false;
      markNeedsSemanticsUpdate();
    }
  }

  bool _moved = false;

  ValueListenable<GraphHold> _hold;
  ValueListenable<GraphHold> get hold => _hold;
  set hold(ValueListenable<GraphHold> value) {
    if (_hold == value) return;
    if (attached) {
      _hold.removeListener(_follow);
      value.addListener(_follow);
    }
    _hold = value;
    _follow();
  }

  void _follow() {
    _shown = null;
    _placeAll();
    markNeedsPaint();
  }

  /// Puts a child where its element shows.
  void place(GraphSurfaceParentData child) {
    final placed = child.placed;
    if (placed == null) return;
    child.offset = _layout.movingIds.contains(placed.id)
        ? placed.position + _hold.value.by
        : placed.position;
  }

  void _placeAll() {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      place(child.parentData! as GraphSurfaceParentData);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _hold.addListener(_follow);
  }

  @override
  void detach() {
    _hold.removeListener(_follow);
    super.detach();
  }

  Rect _viewport;
  Rect get viewport => _viewport;
  set viewport(Rect value) {
    if (_viewport == value) return;
    _viewport = value;
    markNeedsPaint();
  }

  GraphSurfaceStyle _style;
  GraphSurfaceStyle get style => _style;
  set style(GraphSurfaceStyle value) {
    if (_style == value) return;
    _style = value;
    _dropWords();
    markNeedsPaint();
  }

  Set<GraphIdentifier> _visibleIds;
  Set<GraphIdentifier> get visibleIds => _visibleIds;
  set visibleIds(Set<GraphIdentifier> value) {
    if (setEquals(_visibleIds, value)) return;
    _visibleIds = value;
    markNeedsPaint();
  }

  double _scale;
  double get scale => _scale;
  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    markNeedsPaint();
  }

  GraphLightTurn _lighting;
  GraphLightTurn get lighting => _lighting;
  set lighting(GraphLightTurn value) {
    if (_lighting == value) return;
    _lighting = value;
    markNeedsPaint();
  }

  GraphLight get light => _lighting.now;
  GraphLight get lightBefore => _lighting.before;
  double get turned => _lighting.turned;

  double _detail;
  double get detail => _detail;
  set detail(double value) {
    if (_detail == value) return;
    _detail = value;
    markNeedsPaint();
  }

  GraphMarks _marks;
  GraphMarks get marks => _marks;
  set marks(GraphMarks value) {
    if (_marks == value) return;
    _marks = value;
    markNeedsPaint();
  }

  GraphTrail? _trail;
  GraphTrail? get trail => _trail;
  set trail(GraphTrail? value) {
    if (_trail == value) return;
    _trail = value;
    markNeedsPaint();
  }

  double _film;
  double get film => _film;
  set film(double value) {
    if (_film == value) return;
    _film = value;
    markNeedsPaint();
  }

  final _words = <Object, TextPainter>{};
  final _labels = GraphLabels();
  final _children = LayerHandle<OpacityLayer>();
  final _groundLayer = LayerHandle<OpacityLayer>();

  /// Edges attached to currently mounted nodes, exposed for render tests.
  @visibleForTesting
  List<GraphPlacedEdge> get visibleEdges =>
      graphLayout.edgesFor(visibleIds, viewport: viewport);

  /// Below this size only the sketch of an element shows, if it has one.
  static const readable = 0.43;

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
          minWidth: min(graphLayout.data.cellSize, placed!.bounds.width),
          minHeight: min(graphLayout.data.cellSize, placed.bounds.height),
          maxWidth: placed.bounds.width,
          maxHeight: placed.bounds.height,
        ),
      );

      place(parentData);
      child = parentData.nextSibling;
    }
    size = const Size(1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      _paintScene(context, offset);

  void _dropWords() {
    for (final painter in _words.values) {
      painter.dispose();
    }
    _words.clear();
  }

  @override
  void dispose() {
    _dropWords();
    _children.layer = null;
    _groundLayer.layer = null;
    super.dispose();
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

/// The line along [corners] up to the arrowhead at its end, and that head, or
/// null when there is no room to point anywhere. [pixel] is one on screen, in
/// the scene.
({List<Offset> way, Path? head}) arrowedLine(
  List<Offset> corners, {
  required double pixel,
}) {
  if (corners.length < 2) return (way: corners, head: null);
  final end = corners.last;
  final last = end - corners[corners.length - 2];
  if (last.distance == 0) return (way: corners, head: null);
  final along = last / last.distance;
  final aside = Offset(-along.dy, along.dx);
  final length = min(max(9.0, 4.5 * pixel), last.distance * 0.7);
  final tip = end - along * min(3, last.distance * 0.1);
  final base = tip - along * length;
  return (
    way: [...corners.take(corners.length - 1), base],
    head: Path()
      ..addPolygon([
        tip,
        base + aside * length * 0.52,
        base - aside * length * 0.52,
      ], true),
  );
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
