import "package:typewriter_panel/typewriter_panel.dart";

/// Builds graph specific mode, and zoom shortcuts.
///
/// Move and resize activation shortcuts are omitted when their callbacks are
/// unavailable or that mode is already active. Zoom shortcuts remain available
/// independently of edit permissions.
List<ActionShortcut> buildGraphShortcuts({
  required bool canMove,
  required bool canResize,
  required Object currentMode,
  required VoidCallback activateMoveMode,
  required VoidCallback activateResizeMode,
  required VoidCallback zoomIn,
  required VoidCallback zoomOut,
  required VoidCallback showAll,
  required VoidCallback showSelection,
  required VoidCallback? tidyUp,
  required VoidCallback? followLine,
  required VoidCallback? followLineBack,
}) {
  return [
    if (canMove && currentMode is! GraphMoveMode)
      ActionShortcut(
        command: BoardCommands.move,
        icon: const Icones(Ion.md_move),
        onInvoke: (_) => activateMoveMode(),
        priority: 10,
      ),
    if (canResize && currentMode is! GraphResizeMode)
      ActionShortcut(
        command: BoardCommands.resize,
        icon: const Icones(Lucide.move_diagonal_2),
        onInvoke: (_) => activateResizeMode(),
        priority: 10,
      ),
    ActionShortcut(
      command: BoardCommands.zoomIn,
      priority: -2,
      onInvoke: (_) => zoomIn(),
    ),
    ActionShortcut(
      command: BoardCommands.zoomOut,
      priority: -2,
      onInvoke: (_) => zoomOut(),
    ),
    ActionShortcut(
      command: BoardCommands.showAll,
      priority: -2,
      onInvoke: (_) => showAll(),
    ),
    ActionShortcut(
      command: BoardCommands.showSelection,
      priority: -2,
      show: false,
      onInvoke: (_) => showSelection(),
    ),
    if (followLine != null)
      ActionShortcut(
        command: BoardCommands.followLine,
        priority: -1,
        onInvoke: (_) => followLine(),
      ),
    if (followLineBack != null)
      ActionShortcut(
        command: BoardCommands.followLineBack,
        priority: -1,
        show: false,
        onInvoke: (_) => followLineBack(),
      ),
    if (tidyUp != null)
      ActionShortcut(
        command: BoardCommands.tidyUp,
        priority: -2,
        show: false,
        onInvoke: (_) => tidyUp(),
      ),
  ];
}
