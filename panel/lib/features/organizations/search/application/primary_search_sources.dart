import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Composes the global search contribution from the route scope at opening.
///
/// Organization search is always available. Organization and realm route
/// parameters add realm discovery and authoring operations respectively.
/// Commands produce host effects so this application boundary owns navigation
/// and selection while search sources remain independent of the router.
///
/// With an [aim] the search opens on what can be created for it.
PaletteRequest<void> buildPrimarySearchRequest(Ref ref, {CreationAim? aim}) {
  final organizationId = ref.read(organizationIdProvider);
  final realmId = ref.read(realmIdProvider);
  final searchables = [
    if (realmId != null) "resources",
    if (organizationId != null) "realms",
    "organizations",
  ];

  return PaletteRequest(
    hint: "Search ${searchables.join(", ")}",
    rowRenderers: {
      organizationSearchResultType.rowRendererId: (context) =>
          OrganizationSearchResultItem.organization(
            organization: context.result.payload as skir.Organization,
            focused: context.focused,
            selected: context.selected,
            loading: context.loading,
            onTap: context.onTap,
            shortcutActivator: context.shortcutActivator,
          ),
      createOrganizationSearchResultType.rowRendererId: (context) =>
          CreateOrganizationSearchResultItem(
            focused: context.focused,
            selected: context.selected,
            loading: context.loading,
            onTap: context.onTap,
            shortcutActivator: context.shortcutActivator,
          ),
      realmSearchResultType.rowRendererId: (context) =>
          RealmSearchResultItem.realm(
            realm: context.result.payload as skir.RealmInstance,
            focused: context.focused,
            selected: context.selected,
            loading: context.loading,
            onTap: context.onTap,
            shortcutActivator: context.shortcutActivator,
          ),
      authoringResourceSearchResultType.rowRendererId:
          buildAuthoringResourceSearchResultItem,
      authoringCreationSearchResultType.rowRendererId:
          buildAuthoringCreationSearchResultItem,
      saveSearchResultType.rowRendererId: buildSaveSearchResultItem,
    },
    openableSections: true,
    contributionBuilder: (ref) => _contribution(ref, aim),
  );
}

SearchContribution<void> _contribution(Ref ref, CreationAim? aim) {
  final organizationId = ref.read(organizationIdProvider);
  final realmId = ref.read(realmIdProvider);
  final sources = <SearchSource>[];
  var initialQuery = "";
  final commands = <SearchCommand>[
    openOrganizationCommand(),
    createOrganizationCommand(),
  ];
  sources.add(
    [
      OrganizationsSearchSource(ref.valued(organizationsProvider))
          .offering(openAction),
      CreateOrganizationSearchSource().offering(createAction),
    ].merged().inSection(id: "organizations", title: (_) => "Organizations"),
  );

  if (organizationId != null) {
    final realms = ref.valued(realmsProvider);
    sources.add(RealmsSearchSource(realms).offering(openAction));
    commands.add(
      openRealmCommand(
        organizationId: organizationId,
        availability: ref.valued(realmsAvailabilityProvider),
      ),
    );

    if (realmId != null) {
      final scope = AuthoringScope(
        organizationId: organizationId,
        realmId: realmId,
      );
      final place = ref.read(routedResourceProvider(scope));
      final document = ref.read(selectedWorkingAuthoringDocumentProvider).value;
      if (document != null && aim != null) {
        initialQuery = "${aim.query(document)} ";
      } else if (place != null && document != null) {
        initialQuery = document.placeFilter(place)?.text ?? "";
      }
      sources.addAll([
        SaveSearchSource(ref).offering(saveAction),
        AuthoringCreationSearchSource(ref, aim: aim).offering(createAction),
        RealmAuthoringSearchSource(
              ref: ref,
              organizationId: organizationId,
              realmId: realmId,
              hostContext: HostContext(activeResource: place),
            )
            .debounced(100.ms)
            .inSection(id: "resources", title: (_) => "Resources")
            .offering(openAction),
      ]);
      commands.addAll([
        ...openAuthoringCommands(organizationId, realmId),
        createAuthoringResourceCommand(ref: ref, scope: scope, aim: aim),
        saveSearchCommand(ref: ref, scope: scope),
      ]);
    }
  }

  return SearchContribution(
    session: SearchSession(
      source: sources.reversed.merged(),
      scope: const AllSearchScope(),
      interaction: SearchInteraction(
        activation: SearchActivation.command(
          resolve: _primaryCommandId,
          dependencies: const [],
        ),
        selectionMode: SearchSelectionMode.single,
        commands: commands,
      ),
      initialQuery: initialQuery,
    ),
    hostEffectExecutors: _buildHostEffectExecutors(ref),
  );
}

SearchCommandId? _primaryCommandId(SearchResult result) =>
    switch (result.type) {
      organizationSearchResultType => openOrganizationCommandId,
      createOrganizationSearchResultType => createOrganizationCommandId,
      realmSearchResultType => openRealmCommandId,
      authoringResourceSearchResultType => openAuthoringResourceCommandId,
      authoringCreationSearchResultType => createAuthoringResourceCommandId,
      saveSearchResultType => saveSearchCommandId,
      _ => null,
    };

List<SearchHostEffectExecutor<SearchHostEffect>> _buildHostEffectExecutors(
  Ref ref,
) => [
  SearchHostEffectExecutor<OpenOrganizationEffect>((effect) async {
    await ref
        .read(navigationRouterProvider)
        .navigate(OrganizationRoute(organizationId: effect.organizationId.id));
  }),
  SearchHostEffectExecutor<CreateOrganizationEffect>((effect) async {
    await ref.read(navigationRouterProvider).navigate(IndexRoute());
  }),
  SearchHostEffectExecutor<OpenRealmEffect>((effect) async {
    await ref
        .read(navigationRouterProvider)
        .navigate(realmNavigationRoute(effect.organizationId, effect.realmId));
  }),
  SearchHostEffectExecutor<RevealCreatedAuthoringResourceEffect>(
    (effect) => effect.intent.reveal(effect.resource),
  ),
  SearchHostEffectExecutor<OpenAuthoringResourceEffect>((effect) async {
    final resource = effect.resource;
    await ref
        .read(realmSurfaceNavigationProvider)
        .open(resource.scope, resource.resourceId);
  }),
];
