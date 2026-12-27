import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Workspace switcher backed by the user's organization projection.
///
/// Selecting an item changes the route. It does not mutate membership or keep a
/// separate selected organization value; the route parameter remains the source
/// of truth for [organizationProvider].
class OrganizationSelector extends HookConsumerWidget {
  const OrganizationSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final organizationsAsync = ref.watch(organizationsProvider);
    final selectedOrgAsync = ref.watch(organizationProvider);

    return SelectorPopup<skir.Organization>(
      choices: organizationsAsync,
      selected: selectedOrgAsync,
      name: "organizations",
      face: (selected) => SelectorFace(
        label: selected?.name.formatted ?? "Select Organization",
        empty: selected == null,
        icon: selected == null
            ? const Icon(Icons.business_rounded)
            : OrganizationLogo(logoUrl: selected.logoUrl, size: 20),
      ),
      contentBuilder: (organizations, selected, onDismiss) =>
          _OrganizationMenuContent(
            organizations: organizations,
            selectedOrganization: selected,
            onDismiss: onDismiss,
          ),
    );
  }
}

/// Searchable menu content for organization navigation and member actions.
class _OrganizationMenuContent extends ConsumerWidget {
  const _OrganizationMenuContent({
    required this.organizations,
    required this.selectedOrganization,
    required this.onDismiss,
  });

  final List<skir.Organization> organizations;
  final skir.Organization? selectedOrganization;
  final void Function(skir.Organization) onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(skir.Organization organization, {List<PageRouteInfo>? children}) {
      ref
          .read(navigationRouterProvider)
          .navigate(
            OrganizationRoute(
              organizationId: organization.organizationId.id,
              children: children,
            ),
          );
      onDismiss(organization);
    }

    return ChoiceMenu(
      searchHint: "Search organizations",
      emptyMessage: "There are no organizations yet",
      sections: [
        ChoiceMenuSection(
          entries: [
            for (final organization in organizations)
              ChoiceMenuEntry(
                label: organization.name.formatted,
                icon: OrganizationLogo(logoUrl: organization.logoUrl, size: 18),
                checked:
                    organization.organizationId ==
                    selectedOrganization?.organizationId,
                onSelected: () => open(organization),
              ),
          ],
        ),
        if (selectedOrganization case final organization?)
          ChoiceMenuSection(
            entries: [
              ChoiceMenuEntry(
                label: "Manage members",
                icon: const Icon(Icons.group),
                onSelected: () =>
                    open(organization, children: [MembersRoute()]),
              ),
            ],
          ),
      ],
    );
  }
}
