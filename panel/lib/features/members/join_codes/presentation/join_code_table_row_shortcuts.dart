import "package:typewriter_panel/typewriter_panel.dart";

/// Binds row focus to the standard selection, copy, and revoke actions.
///
/// Delete delegates to the bulk action when this row is selected alongside an
/// existing selection. Otherwise it revokes this code only.
class JoinCodeTableRowShortcuts extends StatelessWidget {
  const JoinCodeTableRowShortcuts({
    required this.onToggleSelection,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.onCopy,
    required this.isSelected,
    required this.hasSelection,
    required this.onRevoke,
    required this.onRevokeSelection,
    required this.onFocusChange,
    required this.child,
    super.key,
  });

  final VoidCallback onToggleSelection;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final VoidCallback onCopy;
  final bool isSelected;
  final bool hasSelection;
  final VoidCallback onRevoke;
  final VoidCallback onRevokeSelection;
  final ValueChanged<bool> onFocusChange;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.activate,
          label: "Select join code",
          priority: 1,
          onInvoke: (_) => onToggleSelection(),
        ),
        ActionShortcut(
          command: ItemCommands.selectAll,
          label: "Select all join codes",
          priority: 1,
          onInvoke: (_) => onSelectAll(),
        ),
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Clear selection",
          priority: 1,
          onInvoke: (_) => onClearSelection(),
        ),
        if (!hasSelection)
          ActionShortcut(
            command: ItemCommands.copy,
            label: "Copy join code",
            priority: 1,
            onInvoke: (_) => onCopy(),
          ),
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Revoke join code",
          priority: 1,
          onInvoke: (_) =>
              hasSelection && isSelected ? onRevokeSelection() : onRevoke(),
        ),
      ],
      child: Focus(onFocusChange: onFocusChange, child: child),
    );
  }
}
