import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Binds row focus to the standard selection, copy, and revoke actions.
///
/// Delete delegates to the bulk action when this row is selected alongside an
/// existing selection. Otherwise it opens confirmation for this code only.
/// Selection and copy use table callbacks. Single code revocation submits its
/// own repository command through shared local work after confirmation.
class JoinCodeTableRowShortcuts extends ConsumerWidget {
  const JoinCodeTableRowShortcuts({
    required this.code,
    required this.onToggleSelection,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.onCopy,
    required this.isSelected,
    required this.hasSelection,
    required this.onRevokeSelection,
    required this.onFocusChange,
    required this.child,
    super.key,
  });

  final skir.JoinCode code;
  final VoidCallback onToggleSelection;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final VoidCallback onCopy;
  final bool isSelected;
  final bool hasSelection;
  final Future<void> Function() onRevokeSelection;
  final ValueChanged<bool> onFocusChange;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          onInvoke: (_) => hasSelection && isSelected
              ? onRevokeSelection()
              : _confirmRevokeCode(context, ref),
        ),
      ],
      child: Focus(onFocusChange: onFocusChange, child: child),
    );
  }

  Future<void> _confirmRevokeCode(BuildContext context, WidgetRef ref) async {
    await showConfirmationDialogue(
      context: context,
      title: "Revoke this join code?",
      content: "Are you sure you want to revoke this join code? It will no longer work for new members.",
      confirmText: "Revoke",
      confirmIcon: Fa6Solid.link_slash,
      onConfirm: () => ref.executeMembership(
        ref.membershipCommands.revoke(code.code),
        (response) => response.requireAccepted(),
      ),
    );
  }
}
