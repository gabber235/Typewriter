import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/features/organization.dart";
import "package:widgetbook_workspace/data/features/topology.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/stories/authoring/search/presentation/compiled_search_fixture.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// What can be wrong with a resource that search finds.
enum _ResultState { removed, missingTag, ambiguous, unavailable }

/// Everything that search finds, as its row tells what it is. A Realm also
/// says how it is doing, and a resource what it belongs to, unless a person
/// already looks at that.
@widgetbook.UseCase(
  name: "Every kind of result",
  type: AuthoredResourceSearchResult,
  path: "Search/Search window",
)
Widget searchResultsUseCase(BuildContext context) {
  final fixture = CompiledSearchFixture();
  final organizations = storyOrganizations(Generator(context.knobs.seed()), 3);
  return Story(
    [signedIn(ada, organization: acme), realmServing(fixture.document)],
    at: PanelLocation.component(
      RealmEditingScene(
        builder: (context, workspace, _) => StoryGroups(
          groups: [
            StoryGroup("What a Realm holds", [
              for (final kind in const ["book", "tag", "page", "element"])
                _Result(
                  document: fixture.document,
                  resource: fixture.ids[kind]!,
                ),
            ], stacked: true),
            StoryGroup("An element found from its book, and from its page", [
              for (final origin in const ["book", "page"])
                _Result(
                  document: fixture.document,
                  resource: fixture.ids["element"]!,
                  origin: fixture.ids[origin],
                ),
            ], stacked: true),
            StoryGroup(
              "Removed meanwhile, with a tag that is gone, and with two looks "
              "or none",
              [
                for (final state in _ResultState.values)
                  _broken(fixture, state),
              ],
              stacked: true,
            ),
            StoryGroup("What can be made, and what cannot now", [
              for (final reason in const [null, "The Realm is read only"])
                _Creation(document: fixture.document, disabledReason: reason),
            ], stacked: true),
            StoryGroup("The Realms of an organization", [
              for (final realm in completeTopologyScenario().topology.realms)
                RealmSearchResultItem.realm(
                  realm: realm,
                  focused: false,
                  selected: false,
                  loading: false,
                  onTap: () {},
                ),
            ], stacked: true),
            StoryGroup("Organizations, and making one", [
              for (final organization in organizations)
                OrganizationSearchResultItem.organization(
                  organization: organization,
                  focused: false,
                  selected: false,
                  loading: false,
                  onTap: () {},
                ),
              CreateOrganizationSearchResultItem(
                focused: false,
                selected: false,
                loading: false,
                onTap: () {},
              ),
            ], stacked: true),
          ],
        ),
      ),
    ),
  );
}

Widget _broken(CompiledSearchFixture fixture, _ResultState state) {
  final resource = state == _ResultState.removed
      ? skir.ResourceId(value: "rich:removed")
      : fixture.ids["page"]!;
  return _Result(
    document: _resultDocument(fixture, resource, state),
    resource: resource,
  );
}

class _Creation extends StatelessWidget {
  const _Creation({required this.document, required this.disabledReason});

  final AuthoringDocument document;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final page = document.entry(skir.ResourceId(value: "rich:page"))!;
    final configuration = page.content.configuration;
    return buildAuthoringCreationSearchResultItem(
      _row(
        SearchResult(
          id: "create",
          type: authoringCreationSearchResultType,
          payload: AuthoringCreationOption(
            type: configuration.definition,
            configuration: configuration,
            label: document.catalog.typeSelectionName(configuration),
            display: document.catalog.selectionDisplay(configuration),
            disabledReason: disabledReason,
          ),
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.document, required this.resource, this.origin});

  final AuthoringDocument document;
  final skir.ResourceId resource;

  /// What the person who searches looks at.
  final skir.ResourceId? origin;

  @override
  Widget build(BuildContext context) => AuthoredResourceSearchResult(
    document: document,
    issues: ResourceIssues.evaluate(document: document),
    hostContext: HostContext(activeResource: origin),
    resource: resource,
    row: _row(
      SearchResult(
        id: resource.value,
        type: authoringResourceSearchResultType,
        payload: resource,
      ),
    ),
    role: skir.PresentationRole.resourceSearchResult,
    density: SearchResultDensity.row,
    fallbackLabel: "Removed resource",
  );
}

SearchResultRowContext _row(SearchResult result) => SearchResultRowContext(
  result: result,
  selected: false,
  focused: false,
  loading: false,
  onTap: () {},
  shortcutActivator: null,
);

/// The fixture's linked resources, changed so [resource] stands in [state].
AuthoringDocument _resultDocument(
  CompiledSearchFixture fixture,
  skir.ResourceId resource,
  _ResultState state,
) {
  final document = fixture.document;
  return switch (state) {
    _ResultState.removed => document,
    _ResultState.missingTag => document.copyWith(
      entries: {...document.entries}..remove(fixture.ids["tag"]),
    ),
    _ResultState.ambiguous || _ResultState.unavailable => document.copyWith(
      catalog: CheckedEditorCatalog(
        _withSearchPresentation(document, resource, state),
      ),
    ),
  };
}

/// The catalog with the search result presentation of [resource] doubled by
/// a second, equally specific provider, or without its material.
skir.EditorCatalog _withSearchPresentation(
  AuthoringDocument document,
  skir.ResourceId resource,
  _ResultState state,
) {
  final selected = document.catalog.selectPresentation(
    document.resource(resource)!.configuration,
    skir.PresentationRole.resourceSearchResult,
  ) as SelectedEditorPresentation;
  final snapshot = document.catalog.snapshot.toMutable();
  if (state == _ResultState.unavailable) {
    snapshot.presentationMaterials = [
      for (final material in snapshot.presentationMaterials)
        if (material != selected.material) material,
    ];
  } else {
    snapshot.presentations = [
      ...snapshot.presentations,
      (selected.descriptor.toMutable()
            ..id = skir.PresentationId(
              namespace: "widgetbook",
              name: "rival_result",
            ))
          .toFrozen(),
    ];
  }
  return snapshot.toFrozen();
}
