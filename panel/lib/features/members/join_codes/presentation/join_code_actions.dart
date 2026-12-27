import "package:typewriter_panel/typewriter_panel.dart";

/// Actions shown while one or more visible codes are selected.
/// Confirmation and submission remain in the route callback so this
/// control can stay independent of the live projection.
class BulkJoinCodeActions extends StatelessWidget {
  const BulkJoinCodeActions({
    required this.selectedCount,
    required this.onRevoke,
    required this.onClearSelection,
    super.key,
  });

  final int selectedCount;
  final Future<void> Function() onRevoke;
  final VoidCallback onClearSelection;

  @override
  Widget build(BuildContext context) {
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Revoke join codes",
          priority: 2,
          onInvoke: (_) => onRevoke(),
        ),
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Clear selection",
          priority: 2,
          onInvoke: (_) => onClearSelection(),
        ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          SelectedChip(
            selectedCount: selectedCount,
            onClearSelection: onClearSelection,
          ),
          Button(
            label: "Revoke All",
            icon: const Icon(Icons.link_off),
            color: context.colors.danger,
            onPressed: onRevoke,
          ),
        ],
      ),
    );
  }
}
