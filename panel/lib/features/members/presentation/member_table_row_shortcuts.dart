import "package:typewriter_panel/typewriter_panel.dart";

/// Adds the member row's keyboard contract without changing its rendering.
///
/// Selection commands operate on the same transient set as pointer controls.
/// Delete removes the whole current selection when this row is selected;
/// otherwise it removes this member alone.
class MemberTableRowShortcuts extends StatelessWidget {
  const MemberTableRowShortcuts({
    required this.onToggleSelection,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.isSelected,
    required this.hasSelection,
    required this.onRemove,
    required this.onRemoveSelection,
    required this.onFocusChange,
    required this.child,
    super.key,
  });

  final VoidCallback onToggleSelection;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final bool isSelected;
  final bool hasSelection;
  final VoidCallback onRemove;
  final VoidCallback onRemoveSelection;
  final ValueChanged<bool> onFocusChange;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.activate,
          label: "Select member",
          priority: 1,
          onInvoke: (_) => onToggleSelection(),
        ),
        ActionShortcut(
          command: ItemCommands.selectAll,
          label: "Select all members",
          priority: 1,
          onInvoke: (_) => onSelectAll(),
        ),
        if (hasSelection)
          ActionShortcut(
            command: NavigationCommands.dismiss,
            label: "Clear selection",
            priority: 1,
            onInvoke: (_) {
              onClearSelection();
            },
          ),
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Remove member",
          priority: 1,
          onInvoke: (_) =>
              hasSelection && isSelected ? onRemoveSelection() : onRemove(),
        ),
      ],
      child: Focus(onFocusChange: onFocusChange, child: child),
    );
  }
}
