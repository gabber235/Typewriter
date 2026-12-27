import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Presents one moderation request and its transient interaction state.
///
/// The card owns expansion and per request role selection. List selection is
/// owned by [JoinRequestsList]. Approval and decline execute prepared repository
/// commands through shared local work. The countdown clears selection only;
/// the visibility projection separately filters expired rows using local time.
class JoinRequestCard extends HookConsumerWidget {
  const JoinRequestCard({
    required this.request,
    required this.isSelected,
    required this.onSelectionChanged,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.hasSelection,
    required this.onDeclineSelection,
    super.key,
  });

  final skir.OrganizationJoinRequest request;
  final bool isSelected;
  final ValueChanged<bool> onSelectionChanged;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final bool hasSelection;
  final VoidCallback onDeclineSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final rolesAsync = ref.watch(organizationRolesProvider);
    final selectedRoles = useState<List<skir.OrganizationRole>>([]);
    final isDesktop = context.isDesktop;

    final expansibleController = useExpansibleController();
    useListenable(expansibleController);
    final declining = useButtonController();

    final backgroundColor = isSelected
        ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
        : expansibleController.isExpanded
        ? theme.cardColor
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
            return _buildMainContent(
              context,
              ref,
              theme,
              isDesktop,
              expansibleController,
              declining,
            );
          },
          bodyBuilder: (context, animation) {
            return ElasticMessageTransition(
              animation: animation,
              child: JoinRequestApproval(
                request: request,
                selectedRoles: selectedRoles.value,
                rolesAsync: rolesAsync,
                onRolesChanged: (roles) => selectedRoles.value = roles,
                onConfirm: () {
                  onSelectionChanged(false);
                  return ref
                      .executeMembership(
                        ref.membershipCommands.approve([
                          request.requestId,
                        ], selectedRoles.value),
                        (response) => response.requireAccepted(),
                      )
                      .catchApiExceptionsAndDisplay(context);
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildMainContent(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    bool isDesktop,
    ExpansibleController expansibleController,
    ButtonController declining,
  ) {
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: ItemCommands.activate,
          label: "Select request",
          priority: 1,
          onInvoke: (_) => onSelectionChanged(!isSelected),
        ),
        ActionShortcut(
          command: ItemCommands.selectAll,
          label: "Select all requests",
          priority: 1,
          onInvoke: (_) => onSelectAll(),
        ),
        if (hasSelection)
          ActionShortcut(
            command: NavigationCommands.dismiss,
            label: "Clear selection",
            priority: 1,
            onInvoke: (_) => onClearSelection(),
          ),
        ActionShortcut(
          command: ItemCommands.delete,
          label: "Decline",
          priority: 1,
          onInvoke: (ref) => hasSelection && isSelected
              ? onDeclineSelection()
              : declining.press(),
        ),
        ActionShortcut(
          command: ItemCommands.mainAction,
          label: "Accept",
          priority: 1,
          onInvoke: (ref) {
            expansibleController.toggle();
          },
        ),
      ],
      child: InkWell(
        onTap: () => onSelectionChanged(!isSelected),
        borderRadius: context.shapes.mediumBorderRadius,
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space4),
          child: isDesktop
              ? _buildDesktopLayout(
                  context,
                  theme,
                  expansibleController,
                  _declineButton(context, ref, declining),
                )
              : JoinRequestResponsiveContent(
                  request: request,
                  isSelected: isSelected,
                  isExpanded: expansibleController.isExpanded,
                  onExpired: () {
                    onSelectionChanged(false);
                  },
                  decline: _declineButton(context, ref, declining),
                  onToggle: () => expansibleController.toggle(),
                ),
        ),
      ),
    );
  }

  Widget _declineButton(
    BuildContext context,
    WidgetRef ref,
    ButtonController declining,
  ) => Button(
    label: "Decline",
    color: context.colors.danger,
    hold: ButtonHold.heavy(
      "${request.userName ?? "This person"} has to ask again to join.",
    ),
    controller: declining,
    onPressed: () {
      onSelectionChanged(false);
      return ref.executeMembership(
        ref.membershipCommands.decline(request.requestId),
        (response) => response.requireAccepted(),
      );
    },
  );

  Widget _buildDesktopLayout(
    BuildContext context,
    ThemeData theme,
    ExpansibleController expansibleController,
    Widget decline,
  ) {
    return Row(
      children: [
        SelectableAvatar(
          avatarUrl:
              request.userAvatarUrl?.nullIfEmpty ??
              "$userIconUrl&seed=${request.userId}",
          isSelected: isSelected,
          radius: 24,
        ),
        SizedBox(width: context.spacing.space4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              if (request.userName != null)
                Text(
                  request.userName!,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (request.userEmail != null)
                HiddenText(
                  request.userEmail!,
                  what: "email address",
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
            ],
          ),
        ),
        CountdownBadge(
          start: request.requestedAt,
          end: request.expiresAt,
          onExpired: () {
            onSelectionChanged(false);
          },
        ),
        SizedBox(width: context.spacing.space4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            decline,
            SizedBox(width: context.spacing.space2),
            Button(
              label: expansibleController.isExpanded ? "Cancel" : "Accept",
              strength: ButtonStrength.solid,
              onPressed: () {
                expansibleController.toggle();
              },
            ),
          ],
        ),
      ],
    );
  }
}
