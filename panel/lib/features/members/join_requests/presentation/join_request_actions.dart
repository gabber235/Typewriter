import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Renders actions for the currently selected moderation rows.
///
/// Selection belongs to [JoinRequestsList]. This widget owns only the role
/// choices and in flight approval state, then executes one prepared repository
/// command for the captured ids and roles. Uncertain submission stays in the
/// shared mutation activity instead of being presented as a local rejection.
class BulkJoinRequestActions extends HookConsumerWidget {
  const BulkJoinRequestActions({
    required this.selectedCount,
    required this.selectedIds,
    required this.onClearSelection,
    required this.declining,
    required this.onDecline,
    super.key,
  });

  final int selectedCount;
  final Set<skir.RecordId> selectedIds;
  final VoidCallback onClearSelection;

  /// Presses the button that declines them, for the cards they are in.
  final ButtonController declining;
  final Future<void> Function() onDecline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bulkRoles = useState<List<skir.OrganizationRole>>([]);
    final isAccepting = useState(false);
    final accepting = useButtonController();

    final roleDropdown = RoleMultiselectDropdown(
      selectedRoles: bulkRoles.value,
      onRolesChanged: (roles) => bulkRoles.value = roles,
      placeholder: "Select roles",
    );

    Future<void> acceptSelected() async {
      if (isAccepting.value) return;
      isAccepting.value = true;
      final ids = Set<skir.RecordId>.unmodifiable(selectedIds);
      final roles = List<skir.OrganizationRole>.unmodifiable(bulkRoles.value);
      try {
        await ref.executeMembership(
          ref.membershipCommands.approve(ids, roles),
          (response) => response.requireAccepted(),
        );
        if (context.mounted) {
          if (listEquals(bulkRoles.value, roles)) bulkRoles.value = [];
          if (setEquals(selectedIds, ids)) onClearSelection();
        }
      } on ApiException catch (error) {
        throw ToldFailure(error.message);
      } on SubmissionException {
        // The shared activity retains unresolved delivery.
      } finally {
        if (context.mounted) isAccepting.value = false;
      }
    }

    return ManagedActionSet(
      shortcuts: [
        if (bulkRoles.value.isNotEmpty && !isAccepting.value)
          ActionShortcut(
            command: ItemCommands.mainAction,
            label: "Accept requests",
            priority: 2,
            onInvoke: (_) => accepting.press(),
          ),
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Decline requests",
          priority: 2,
          onInvoke: (_) => declining.press(),
        ),
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Clear selection",
          priority: 2,
          onInvoke: (_) => onClearSelection(),
        ),
      ],
      child: AnimatedSize(
        duration: 500.ms,
        alignment: .topLeft,
        curve: context.responsive(
          mobile: ElasticOutCurve(0.9),
          tablet: Curves.easeOutCubic,
        ),
        child: AnimatedSwitcher(
          duration: 100.ms,
          child: selectedIds.isEmpty
              ? null
              : Flex(
                  direction: context.responsive(
                    mobile: Axis.vertical,
                    tablet: Axis.horizontal,
                  ),
                  spacing: context.responsive(mobile: 8.0, tablet: 4.0),
                  crossAxisAlignment: context.responsive(
                    mobile: CrossAxisAlignment.end,
                    tablet: CrossAxisAlignment.center,
                  ),
                  children: [
                    if (context.isMobile)
                      roleDropdown
                    else
                      Flexible(child: roleDropdown),
                    Button(
                      label: "Accept All",
                      icon: const Icon(Icons.check),
                      strength: ButtonStrength.solid,
                      busyLabel: "Accepting",
                      controller: accepting,
                      onPressed: bulkRoles.value.isEmpty || isAccepting.value
                          ? null
                          : acceptSelected,
                    ),
                    Button(
                      label: "Decline All",
                      icon: const Icon(Icons.close),
                      color: context.colors.danger,
                      hold: const ButtonHold.heavy(
                        "They have to ask again to join.",
                      ),
                      controller: declining,
                      onPressed: onDecline,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
