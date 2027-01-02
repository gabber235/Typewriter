import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Nested workspace route for one organization.
///
/// The route parameter is resolved by [organizationIdProvider]. The page keeps
/// child navigation inside the organization scaffold while the application layer
/// verifies membership through the user's organization projection.
@RoutePage()
class OrganizationPage extends HookConsumerWidget {
  const OrganizationPage({
    @PathParam("organizationId") required this.organizationId,
    super.key,
  });

  final String organizationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return OrganizationScaffold(child: AutoRouter());
  }
}

/// Shared workspace shell for organization and realm child routes.
///
/// It owns navigation chrome and the suspension barrier around realm content. A
/// connection retry invalidates topology state, leaving resource repositories and
/// editor sessions owned by their respective application providers.
/// Transport and service recovery own automatic refreshes. Returning input
/// focus does not invalidate runtime readiness.
class OrganizationScaffold extends ConsumerWidget {
  const OrganizationScaffold({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organizationId = ref.watch(organizationIdProvider);
    final realmId = ref.watch(realmIdProvider);
    final interaction = ref.watch(realmInteractionProvider);
    final selectedRealm = ref.watch(selectedRealmProvider).value;
    final scope = ref.watch(selectedAuthoringScopeProvider);
    ref
      ..watch(realmTopologyRecoveryProvider)
      ..listen(founderNewsProvider, (_, news) => _tell(context, ref, news));

    void retryConnection() {
      if (organizationId == null) return;
      ref
          .read(organizationTopologyControllerProvider(organizationId).notifier)
          .refresh();
    }

    return FindFieldShortcut(
      enabled: !interaction.suspended,
      child: PlayerShortcuts(
        scope: scope,
        enabled: !interaction.suspended,
        child: RealmUndoShortcuts(
          scope: scope,
          enabled: !interaction.suspended,
          child: PlaceShortcuts(
            scope: scope,
            enabled: !interaction.suspended,
            child: RealmChangesShortcut(
              child: ColoredBox(
                color: context.colors.ground,
                child: AppBarPalette(
                  navigation: AppBarPlaces(
                    places: [
                      if (organizationId != null) const OrganizationSelector(),
                      if (organizationId != null && realmId != null)
                        const RealmSelector(),
                    ],
                  ),
                  leading: context.isMobile
                      ? SidebarMenuButton(
                          sidebar: OrganizationSidebarContent(
                            suspended: interaction.suspended,
                          ),
                        )
                      : null,
                  actions: [
                    if (scope != null && context.isMobile)
                      AppBarItem.fixed(
                        key: const ValueKey("history"),
                        child: RealmSuspensionInline(
                          suspended: interaction.suspended,
                          child: RealmHistoryButton(scope: scope),
                        ),
                      ),
                    // It cannot be pressed, so it goes before what can would leave
                    // the window, such as on a phone with large text.
                    AppBarItem.expandedOnly(
                      key: const ValueKey("mode"),
                      collapseOrder: 2,
                      child: const ModeDisplayWidget(),
                    ),
                    AppBarItem.adaptive(
                      key: const ValueKey("activity"),
                      collapseOrder: 1,
                      child: const WorkspaceActivityButton(),
                    ),
                  ],
                  child: Row(
                    children: [
                      if (!context.isMobile)
                        Sidebar(
                          child: OrganizationSidebarContent(
                            suspended: interaction.suspended,
                          ),
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: _PageSheet(
                                child: RealmSuspensionBarrier(
                                  interaction: interaction,
                                  realm: selectedRealm,
                                  onRetry: retryConnection,
                                  child: InspectorScaffold(
                                    margin: EdgeInsets.only(
                                      top: context.spacing.space2,
                                      right: context.spacing.space2,
                                      bottom: context.spacing.space2,
                                    ),
                                    showInspector:
                                        scope == null ||
                                        ref.watch(
                                          showsSideInspectorProvider(scope),
                                        ),
                                    // The nested router's route barriers block the
                                    // semantics of earlier painted siblings up to
                                    // the nearest boundary; without this one they
                                    // hide the app bar and sidebar from assistive
                                    // technology.
                                    child: Semantics(
                                      container: true,
                                      child: child,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const PaletteActionRow(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _tell(
  BuildContext context,
  WidgetRef ref,
  List<skir.Organization> founded,
) {
  for (final organization in founded) {
    Teller.of(context).done(
      "You are the founder of ${organization.name.formatted} now. Its "
      "settings are in the sidebar.",
    );
    ref.read(founderNewsProvider.notifier).told(organization);
  }
}

/// The page of the panel: the one sheet that lies on the ground, with the bar
/// and the sidebar around it. A phone has no room for ground around it.
class _PageSheet extends StatelessWidget {
  const _PageSheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phone = context.isMobile;
    final corner = Radius.circular(context.shapes.large);
    final corners = phone
        ? BorderRadius.vertical(top: corner)
        : BorderRadius.all(corner);
    final colors = context.colors;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: context.spacing.space1,
        end: phone ? 0 : context.spacing.space2,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: corners,
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(
                alpha: context.isDarkMode ? 0.3 : 0.06,
              ),
              blurRadius: 12,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: corners,
          child: Surface(
            color: colors.canvas,
            foreground: colors.contentPrimary,
            secondaryForeground: colors.contentSecondary,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Builds organization and realm navigation from the active route selections.
///
/// Pending request count is a derived projection used only for the sidebar badge;
/// link construction remains pure and keeps route identity explicit.
class OrganizationSidebarContent extends ConsumerWidget {
  const OrganizationSidebarContent({required this.suspended, super.key});

  final bool suspended;

  static List<Widget> organizationLinks(
    skir.RecordId organizationId,
    int pendingRequests, {
    required bool founder,
  }) {
    return [
      const SidebarHeader(text: "Organization"),
      SidebarLink(
        icon: Icones(MaterialSymbols.dns),
        text: "Services",
        route: OrganizationRoute(
          organizationId: organizationId.id,
          children: [ServicesRoute()],
        ),
      ),
      SidebarLink(
        icon: Icones(MaterialSymbols.groups_rounded),
        text: "People",
        trailing: pendingRequests > 0
            ? Semantics(
                label: "$pendingRequests want to join",
                excludeSemantics: true,
                child: Badge(label: Text("$pendingRequests")),
              )
            : null,
        route: OrganizationRoute(
          organizationId: organizationId.id,
          children: const [PeopleRoute()],
        ),
      ),
      if (founder)
        SidebarLink(
          icon: const Icon(Icons.tune_rounded),
          text: "Settings",
          route: OrganizationRoute(
            organizationId: organizationId.id,
            children: const [OrganizationSettingsRoute()],
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organizationId = ref.watch(organizationIdProvider);
    final scope = ref.watch(selectedAuthoringScopeProvider);
    final pendingRequests = ref.watch(joinRequestCountProvider);
    final links = organizationId == null
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: organizationLinks(
              organizationId,
              pendingRequests,
              founder: ref.watch(foundsOrganizationProvider) ?? false,
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: scope == null
              ? SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.all(2),
                  child: GlidingSelection(child: links),
                )
              : RealmSidebar(scope: scope, suspended: suspended, below: links),
        ),
        SizedBox(height: context.spacing.space2),
        if (scope != null) ...[
          RealmSuspensionInline(
            suspended: suspended,
            child: XRayCard(scope: scope),
          ),
          SizedBox(height: context.spacing.space2),
        ],
        const SidebarFooter(),
      ],
    );
  }
}
