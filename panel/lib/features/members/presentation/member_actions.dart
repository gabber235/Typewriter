import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Actions for the current member selection.
///
/// Role changes capture the selected ids and role values before submission, so
/// later selection changes cannot alter an in flight mutation. Successful role
/// updates clear the applied selection. Uncertain delivery remains visible in
/// the shared submission activity and is not falsely presented as completed.
class BulkMemberActions extends HookConsumerWidget {
  const BulkMemberActions({
    required this.selectedCount,
    required this.selectedIds,
    required this.removing,
    required this.onRemove,
    required this.onUnselect,
    super.key,
  });

  final int selectedCount;
  final Set<skir.RecordId> selectedIds;

  /// Presses the button that removes them, for the rows they are in.
  final ButtonController removing;
  final Future<void> Function() onRemove;
  final ValueChanged<Set<skir.RecordId>> onUnselect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void onClearSelection() => onUnselect(selectedIds);
    final bulkRoles = useState<List<skir.OrganizationRole>>([]);
    final isApplying = useState(false);
    final applying = useButtonController();

    final roleDropdown = RoleMultiselectDropdown(
      selectedRoles: bulkRoles.value,
      onRolesChanged: (roles) => bulkRoles.value = roles,
      placeholder: "Assign roles",
    );

    Future<void> applyRoles() async {
      if (isApplying.value) return;
      isApplying.value = true;
      final roles = List<skir.OrganizationRole>.unmodifiable(bulkRoles.value);
      final ids = Set<skir.RecordId>.unmodifiable(selectedIds);
      try {
        await ref.executeMembership(
          ref.membershipCommands.updateRoles(ids, roles),
          (response) => response.requireAccepted(),
        );
        if (context.mounted) {
          if (listEquals(bulkRoles.value, roles)) bulkRoles.value = [];
          onUnselect(ids);
        }
      } on ApiException catch (error) {
        throw ToldFailure(error.message);
      } on SubmissionException {
        // The shared activity retains unresolved delivery.
      } finally {
        if (context.mounted) isApplying.value = false;
      }
    }

    return ManagedActionSet(
      shortcuts: [
        if (bulkRoles.value.isNotEmpty && !isApplying.value)
          ActionShortcut(
            command: ItemCommands.mainAction,
            label: "Apply roles",
            priority: 2,
            onInvoke: (_) => applying.press(),
          ),
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Remove members",
          priority: 2,
          onInvoke: (_) => removing.press(),
        ),
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Clear selection",
          priority: 2,
          onInvoke: (_) => onClearSelection(),
        ),
      ],
      child: Flex(
        direction: context.responsive(
          mobile: Axis.vertical,
          tablet: Axis.horizontal,
        ),
        spacing: context.spacing.space1,
        crossAxisAlignment: context.responsive(
          mobile: CrossAxisAlignment.start,
          tablet: CrossAxisAlignment.center,
        ),
        children: [
          SelectedChip(
            selectedCount: selectedCount,
            onClearSelection: onClearSelection,
          ),

          if (context.isMobile) roleDropdown else Flexible(child: roleDropdown),

          if (bulkRoles.value.isNotEmpty)
            Button(
              label: "Apply",
              icon: const Icon(Icons.check),
              strength: ButtonStrength.solid,
              controller: applying,
              onPressed: isApplying.value ? null : applyRoles,
            ),
          Button(
            label: "Remove",
            icon: const Icon(Icons.person_remove_outlined),
            color: context.colors.danger,
            hold: ButtonHold.heavy(
              selectedCount == 1
                  ? "They lose access straight away."
                  : "All $selectedCount of them lose access straight away.",
            ),
            controller: removing,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
