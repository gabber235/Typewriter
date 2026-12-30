import "package:typewriter_panel/typewriter_panel.dart";

/// Timeline manipulation mode for moving cues.
///
/// Directional keyboard shortcuts update the active previews. Escape finishes
/// the session through the timeline's commit action.
class TimelineMoveMode extends InteractionMode
    with ModeDisplay, ModeShortcut, DirectionalInteractionMode {
  const TimelineMoveMode();

  @override
  CommandMode get commandMode => CommandMode.move;

  @override
  Widget buildDisplay(BuildContext context) {
    return ModeDisplayChip(
      label: "Move",
      color: context.colors.contentAccent,
      backgroundColor: context.colors.accentTint,
    );
  }

  @override
  List<ActionShortcut> getShortcuts() => [
    const ActionShortcut.direction(
      command: BoardCommands.moveItems,
      priority: 20,
      onDirection: invokeCurrentModeDirection,
    ),
    escapeToNormalAction(
      onInvoke: (_) => _invokeInTimeline(const TimelineCommitIntent()),
    ),
  ];

  @override
  Intent intentForDirection(TraversalDirection direction) =>
      TimelineMoveIntent(direction: direction);
}

/// Timeline manipulation mode for resizing segment boundaries.
///
/// Directional keyboard shortcuts update the selected edge previews. Escape
/// finishes the session through the timeline's commit action.
class TimelineResizeMode extends InteractionMode
    with
        ModeDisplay,
        ResizeModeDisplay,
        ModeShortcut,
        DirectionalInteractionMode {
  const TimelineResizeMode({required this.mode});
  final TimelineInteractionMode mode;

  @override
  CommandMode get commandMode => CommandMode.resize;

  @override
  List<ActionShortcut> getShortcuts() => [
    const ActionShortcut.direction(
      command: BoardCommands.resizeItems,
      priority: 20,
      onDirection: invokeCurrentModeDirection,
    ),
    ActionShortcut.direction(
      command: BoardCommands.resizeBoth,
      priority: 20,
      onDirection: (_, direction) => _invokeInTimeline(
        TimelineResizeIntent(direction: direction, both: true),
      ),
    ),
    escapeToNormalAction(
      onInvoke: (_) => _invokeInTimeline(const TimelineCommitIntent()),
    ),
  ];

  @override
  Intent intentForDirection(TraversalDirection direction) =>
      TimelineResizeIntent(direction: direction);
}

/// Dispatches [intent] from the currently focused Flutter context.
///
/// If focus has no context, the request is ignored because there is no actions
/// scope that can own the session. The focused timeline supplies the handler.
void _invokeInTimeline(Intent intent) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context != null) Actions.invoke(context, intent);
}
