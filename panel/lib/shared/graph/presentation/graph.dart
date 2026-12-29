import "package:typewriter_panel/typewriter_panel.dart";

part "graph_view.dart";

/// Receives an element identifier and its preview dimensions during resizing.
typedef GraphResizeCallback = void Function(GraphIdentifier, int, int);

/// Wraps the graph viewport, for example in a drop target that lets something
/// come to stand on its [ground].
typedef GraphCanvasBuilder = Widget Function(
  BuildContext context,
  GraphGround ground,
  Widget canvas,
);

/// The ground of a graph, for what brings something new to it.
class GraphGround {
  const GraphGround({required this.landingAt, required this.takes});

  /// Where the middle of what a person carries comes to stand when they let it
  /// go at a global position, in grid units. Null while the graph is not laid
  /// out.
  final Offset? Function(Offset globalPosition) landingAt;

  /// Whether it can land where the pointer is now. The graph shows the place
  /// while it can.
  final ValueNotifier<bool> takes;
}

/// How a graph uses its place.
enum GraphFraming {
  /// Where the first elements stand together, large enough to work with, for a
  /// canvas somebody works on. The element with the keyboard comes to the
  /// middle.
  centered,

  /// As much as can still be read, for a picture that lays itself out. It moves
  /// only as far as the element with the keyboard needs, and stays where it is
  /// when the place gets smaller.
  overview,
}

/// Brings a [Graph] to one of its elements from outside, also to one that is
/// too far away to be built.
class GraphGuide extends ChangeNotifier {
  late GraphIdentifier _goal;

  void goTo(GraphIdentifier element) {
    _goal = element;
    notifyListeners();
  }
}

/// Interactive graph surface backed by an immutable [GraphData] snapshot.
///
/// Selection is read from the shared selection provider. A focused item outside
/// that selection becomes the sole keyboard target; focus inside the selection
/// preserves the selected batch. Pointer and
/// keyboard edits are previews until the corresponding callback receives
/// absolute grid values. Callers own persistence and rebuild the graph with the
/// resulting snapshot.
///
/// A click on the empty ground puts away the selection, and without one it
/// shows all of the graph, as [BoardCommands.showAll] does. Dragging it with the
/// mouse selects what the box touches, and a finger moves the view, as
/// [MovesByHand] does with the other buttons. Where nothing can be selected
/// every drag moves it. While something lies outside, a [GraphMinimap] tells
/// where.
///
/// An element follows the hand that drags it, and the place it goes to is
/// marked on the grid. It never lands on another one when there is a free place
/// near.
class Graph extends StatelessWidget {
  const Graph({
    required this.data,
    this.onViewportCenterChanged,
    this.onElementsMoved,
    this.onElementsResized,
    this.canvasBuilder,
    this.arrivals,
    this.framing = GraphFraming.centered,
    this.guide,
    this.selectableFor,
    this.linking,
    this.trail,
    this.noteOf,
    super.key,
  });

  /// Current canonical graph snapshot. Replacing it reconciles layout state.
  final GraphData data;

  /// Receives the visible scene center in grid coordinates after each change.
  ///
  /// Delivery occurs after the current frame and duplicate centers are
  /// suppressed. Disposal reports null. Callers may use this as an optional
  /// placement hint, but remain responsible for persistence and fallback.
  final ValueChanged<Offset?>? onViewportCenterChanged;

  /// Receives completed move changes. Null disables moving.
  final GraphMoveCommit? onElementsMoved;

  /// Receives completed resize changes. Null disables resizing.
  final GraphResizeCommit? onElementsResized;

  /// Wraps the viewport. Drags the graph does not own fall through its own
  /// move target to drop targets installed here.
  final GraphCanvasBuilder? canvasBuilder;

  /// Tells what a person carries that is not of this graph. It lands as the
  /// elements of the graph do.
  final GraphArrivals? Function()? arrivals;

  final GraphFraming framing;
  final GraphGuide? guide;

  /// What selecting an element selects. Without it, elements cannot be selected
  /// with a box.
  final SelectableIdentifier Function(GraphIdentifier element)? selectableFor;

  /// Lets a person draw, lead and cut lines. Null where they only show.
  final GraphLinking? linking;

  /// The way something took through it, such as a player.
  final GraphTrail? trail;

  /// What stands under an element while the [trail] shows.
  final Widget? Function(BuildContext context, GraphIdentifier id)? noteOf;

  static const double kGraphMinScale = 0.05;
  static const double kGraphMaxScale = 2.5;
  static const double kGraphViewportOverscan = 200;

  /// The smallest scale an overview opens with. Names can still be read.
  static const double kGraphReadableScale = 0.6;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // What moves on it leaves the page around it as it is.
    builder: (context, constraints) => RepaintBoundary(
      child: _GraphView(graph: this, size: constraints.biggest),
    ),
  );
}
