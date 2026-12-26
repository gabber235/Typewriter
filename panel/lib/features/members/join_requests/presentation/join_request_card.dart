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
  final Future<void> Function() onDeclineSelection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final rolesAsync = ref.watch(organizationRolesProvider);
    final selectedRoles = useState<List<skir.OrganizationRole>>([]);
    final isDesktop = context.isDesktop;

    final expansibleController = useExpansibleController();
    useListenable(expansibleController);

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
              : _confirmDeclineRequest(context, ref),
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
              ? _buildDesktopLayout(context, ref, theme, expansibleController)
              : JoinRequestResponsiveContent(
                  request: request,
                  isSelected: isSelected,
                  isExpanded: expansibleController.isExpanded,
                  onExpired: () {
                    onSelectionChanged(false);
                  },
                  onDecline: () => _confirmDeclineRequest(context, ref),
                  onToggle: () => expansibleController.toggle(),
                ),
        ),
      ),
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context,
    WidgetRef ref,
    ThemeData theme,
    ExpansibleController expansibleController,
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
                  style: Theme.of(context).textTheme.bodyMedium!
                      .copyWith(fontVariations: [.weight(600)], fontSize: 16),
                ),
              if (request.userEmail != null)
                Text(
                  request.userEmail!,
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
            ],
          ),
        ),
        CountdownBadge(
          endDate: request.expiresAt,
          onExpired: () {
            onSelectionChanged(false);
          },
        ),
        SizedBox(width: context.spacing.space4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LoadingButton.outlined(
              onPressed: () => _confirmDeclineRequest(context, ref),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(
                  color: theme.colorScheme.error.withValues(alpha: 0.5),
                ),
              ),
              child: Text("Decline"),
            ),
            SizedBox(width: context.spacing.space2),
            LoadingButton.filled(
              onPressed: () {
                expansibleController.toggle();
              },
              child: Text(
                expansibleController.isExpanded ? "Cancel" : "Accept",
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Clears local selection on confirmation before submitting the decline.
  Future<void> _confirmDeclineRequest(
    BuildContext context,
    WidgetRef ref,
  ) async {
    await showConfirmationDialogue(
      context: context,
      title: "Decline ${request.userName}'s request?",
      content: "Are you sure you want to decline this join request?",
      confirmText: "Decline",
      confirmIcon: Fa6Solid.xmark,
      onConfirm: () async {
        onSelectionChanged(false);
        await ref.executeMembership(
          ref.membershipCommands.decline(request.requestId),
          (response) => response.requireAccepted(),
        );
      },
    );
  }
}
