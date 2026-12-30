import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

const organizationSearchResultType = SearchResultType(
  id: "organization",
  rowRendererId: "organization",
  label: "Organization",
);

const createOrganizationSearchResultType = SearchResultType(
  id: "create_organization",
  rowRendererId: "create_organization",
  label: "Create Organization",
);

/// Finds the person's organizations by name, and the action to create one.
SearchSource organizationsSearchSource(
  ValueListenable<AsyncValue<List<skir.Organization>>> organizations,
) => [
  ListedSearchSource(
        title: "Organizations",
        items: organizations,
        resultOf: (organization) => SearchResult(
          id: organization.organizationId.toSurrealQl(),
          type: organizationSearchResultType,
          title: organization.name,
          payload: organization,
        ),
      )
      .ranked([SearchRankField(text: (result) => result.title, weight: 1)])
      .limited((_) => 10)
      .offering(openAction),
  CreateOrganizationSearchSource().offering(createAction),
].merged().inSection(id: "organizations", title: (_) => "Organizations");

/// Offers a new organization to whoever types something like it.
final class CreateOrganizationSearchSource implements SearchSource {
  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  List<QuerySelectorDefinition> get selectors => const [];

  @override
  void initialize(SearchQueryContext context) => search(context);

  @override
  void search(SearchQueryContext context) {
    const type = createOrganizationSearchResultType;
    final words = context.normalizedQuery.toLowerCase().split(" ");
    _snapshots.add(
      SearchSourceSnapshot.ready(
        nodes: [
          if (words.every(type.label!.toLowerCase().contains))
            SearchNode.result(
              result: SearchResult(
                id: type.id,
                type: type,
                title: type.label,
                payload: const Object(),
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() => unawaited(_snapshots.close());
}
