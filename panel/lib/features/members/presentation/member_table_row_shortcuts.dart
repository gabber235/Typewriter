import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Adds the member row's keyboard contract without changing its rendering.
///
/// Selection commands operate on the same transient set as pointer controls.
/// Delete removes the whole current selection when this row is selected;
/// otherwise it confirms removal for this member alone.
class MemberTableRowShortcuts extends ConsumerWidget {
  const MemberTableRowShortcuts({
    required this.member,
    required this.onToggleSelection,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.isSelected,
    required this.hasSelection,
    required this.onRemoveSelection,
    required this.onRemoveFromSelection,
    required this.onFocusChange,
    required this.child,
    super.key,
  });

  final skir.OrganizationMember member;
  final VoidCallback onToggleSelection;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final bool isSelected;
  final bool hasSelection;
  final Future<void> Function() onRemoveSelection;
  final VoidCallback onRemoveFromSelection;
  final ValueChanged<bool> onFocusChange;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          onInvoke: (_) => hasSelection && isSelected
              ? onRemoveSelection()
              : _confirmRemoveMember(context, ref),
        ),
      ],
      child: Focus(onFocusChange: onFocusChange, child: child),
    );
  }

  Future<void> _confirmRemoveMember(BuildContext context, WidgetRef ref) async {
    await showConfirmationDialogue(
      context: context,
      title: "Remove ${member.name}?",
      content:
          "Are you sure you want to remove this member from the organization?",
      confirmText: "Remove",
      confirmIcon: Fa6Solid.user_minus,
      onConfirm: () {
        onRemoveFromSelection();
        return ref.executeMembership(
          ref.membershipCommands.remove(member.userId),
          (response) => response.requireAccepted(),
        );
      },
    );
  }
}
