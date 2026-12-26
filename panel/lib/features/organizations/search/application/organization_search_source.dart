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
) =>
    ListedSearchSource(
          id: "organizations",
          title: "Organizations",
          items: organizations,
          resultOf: (organization) => SearchResult(
            id: organization.organizationId.toSurrealQl(),
            type: organizationSearchResultType,
            title: organization.name,
            payload: organization,
          ),
          actions: [
            SearchResult(
              id: createOrganizationSearchResultType.id,
              type: createOrganizationSearchResultType,
              title: createOrganizationSearchResultType.label,
              payload: {},
            ),
          ],
        )
        .ranked([SearchRankField(text: (result) => result.title, weight: 1)])
        .limited((_) => 10);
