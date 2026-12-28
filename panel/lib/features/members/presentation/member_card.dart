import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Responsive member row for touch layouts.
///
/// The collapsed header handles selection and keyboard actions. Expansion
/// reveals role editing and removal through the same repository commands as
/// the desktop table. Role choices use the observed catalog's assignable flag;
/// the server remains responsible for validating requested role changes.
class MemberTabletCard extends HookConsumerWidget {
  const MemberTabletCard({
    required this.member,
    required this.isSelected,
    required this.onSelectionChanged,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.hasSelection,
    required this.onRemoveSelection,
    super.key,
  });

  final skir.OrganizationMember member;
  final bool isSelected;
  final ValueChanged<bool> onSelectionChanged;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final bool hasSelection;
  final VoidCallback onRemoveSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    final expansibleController = useExpansibleController();
    final removing = useButtonController();

    final backgroundColor = isSelected
        ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
        : Surface.colorOf(context);

    return Material(
      color: backgroundColor,
      borderRadius: context.shapes.mediumBorderRadius,
      clipBehavior: Clip.antiAlias,
      child: Surface(
        color: backgroundColor,
        child: Expansible(
          controller: expansibleController,
          animationStyle: AnimationStyle(
            duration: 500.ms,
            curve: ElasticOutCurve(0.9),
            reverseDuration: 20.ms,
            reverseCurve: Curves.easeInCubic,
          ),
          headerBuilder: (context, animation) {
            return ManagedActionSet(
              shortcuts: [
                ActionShortcut(
                  command: ItemCommands.activate,
                  label: "Select member",
                  priority: 1,
                  onInvoke: (_) => onSelectionChanged(!isSelected),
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
                  command: ItemCommands.showDetails,
                  label: "Toggle details",
                  priority: 1,
                  onInvoke: (_) => expansibleController.toggle(),
                ),
                ActionShortcut(
                  command: ItemCommands.delete,
                  label: "Remove member",
                  priority: 1,
                  onInvoke: (_) => hasSelection && isSelected
                      ? onRemoveSelection()
                      : removing.pressIn(expansibleController),
                ),
              ],
              child: InkWell(
                onTap: expansibleController.toggle,
                borderRadius: BorderRadius.vertical(
                  top: context.shapes.mediumRadius,
                ),
                child: Padding(
                  padding: EdgeInsets.all(context.spacing.space3),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => onSelectionChanged(!isSelected),
                        child: SelectableAvatar(
                          avatarUrl:
                              member.avatarUrl?.nullIfEmpty ??
                              "$userIconUrl&seed=${member.userId}",
                          isSelected: isSelected,
                          radius: 20,
                        ),
                      ),
                      SizedBox(width: context.spacing.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            if (member.name != null)
                              Text(
                                member.name!,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            if (member.email != null)
                              HiddenText(
                                member.email!,
                                what: "email address",
                                style: Theme.of(context).textTheme.bodyMedium!
                                    .copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                              ),
                          ],
                        ),
                      ),
                      RotationTransition(
                        turns: Tween<double>(
                          begin: 0.0,
                          end: 0.5,
                        ).animate(animation),
                        child: Icon(
                          Icons.expand_less_rounded,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          bodyBuilder: (context, animation) {
            return ElasticMessageTransition(
              animation: animation,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(
                    height: 1,
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.3,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.all(context.spacing.space3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Roles",
                          style: Theme.of(context).textTheme.labelSmall!
                              .copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                        ),
                        SizedBox(height: context.spacing.space2),
                        ref.watch(organizationRolesProvider)(
                          name: "Roles",
                          shrink: true,
                          loading: Shimmer(
                            label: "roles",
                            child: RoleMultiselectChips(
                              availableRoles: member.roles.toList(),
                              selectedRoles: member.roles.toList(),
                              onRolesChanged: (_) {},
                            ),
                          ),
                          builder: (allRoles) => RoleMultiselectChips(
                            availableRoles: allRoles,
                            selectedRoles: member.roles.toList(),
                            onRolesChanged: (newRoles) {
                              ref
                                  .executeMembership(
                                    ref.membershipCommands.updateRoles([
                                      member.userId,
                                    ], newRoles),
                                    (response) => response.requireAccepted(),
                                  )
                                  .catchApiExceptionsAndDisplay(context);
                            },
                          ),
                        ),
                        SizedBox(height: context.spacing.space4),
                        SizedBox(
                          width: double.infinity,
                          child: Button(
                            label: "Remove Member",
                            icon: const Icon(Icons.person_remove_outlined),
                            color: context.colors.danger,
                            hold: member.removal,
                            controller: removing,
                            onPressed: () {
                              onSelectionChanged(false);
                              return ref.executeMembership(
                                ref.membershipCommands.remove(member.userId),
                                (response) => response.requireAccepted(),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
