import "package:typewriter_panel/typewriter_panel.dart";

/// Keyboard mode that emits one grid step of movement for the active nodes.
///
/// The graph handles [GraphMoveIntent] and sends the resulting absolute
/// positions to its move callback. This mode changes interaction interpretation,
/// not the graph snapshot or selection owner.
class GraphMoveMode extends InteractionMode
    with ModeDisplay, ModeShortcut, DirectionalInteractionMode {
  const GraphMoveMode();

  @override
  String get name => "Graph Move";

  @override
  CommandMode get commandMode => CommandMode.move;

  @override
  Widget buildDisplay(BuildContext context) {
    return const ModeDisplayChip(label: "Move", color: Colors.deepPurple);
  }

  @override
  List<ActionShortcut> getShortcuts() => [
    const ActionShortcut.direction(
      command: BoardCommands.moveItems,
      priority: 20,
      onDirection: invokeCurrentModeDirection,
    ),
    escapeToNormalAction(),
  ];

  @override
  Intent intentForDirection(TraversalDirection direction) =>
      GraphMoveIntent(direction: direction);
}

/// Keyboard mode that emits one grid step of resizing for the active nodes.
///
/// The graph handles [GraphResizeIntent] and clamps dimensions to one cell
/// before sending them to its resize callback. This mode changes interaction
/// interpretation, not the graph snapshot or selection owner.
class GraphResizeMode extends InteractionMode
    with ModeDisplay, ModeShortcut, DirectionalInteractionMode {
  @override
  String get name => "Graph Resize";

  @override
  CommandMode get commandMode => CommandMode.resize;

  @override
  Widget buildDisplay(BuildContext context) {
    return const ModeDisplayChip(
      label: "Resize",
      color: Colors.deepOrangeAccent,
    );
  }

  @override
  List<ActionShortcut> getShortcuts() => [
    const ActionShortcut.direction(
      command: BoardCommands.resizeItems,
      priority: 20,
      onDirection: invokeCurrentModeDirection,
    ),
    escapeToNormalAction(),
  ];

  @override
  Intent intentForDirection(TraversalDirection direction) =>
      GraphResizeIntent(direction: direction);
}
