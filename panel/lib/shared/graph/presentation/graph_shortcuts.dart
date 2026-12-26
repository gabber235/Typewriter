import "package:typewriter_panel/typewriter_panel.dart";

/// Builds graph specific mode, zoom, and reset shortcuts.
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
  required VoidCallback resetZoom,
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
      command: BoardCommands.zoomReset,
      priority: -2,
      onInvoke: (_) => resetZoom(),
    ),
  ];
}
