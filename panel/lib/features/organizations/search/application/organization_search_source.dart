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

/// Maintains a local search index of the supplied membership projection.
/// Loading retains available results with stale markers, while provider errors
/// remain visible beside those results. Navigation is returned by a command as a
/// host effect; this source performs no mutation.
final class OrganizationsSearchSource(
  final ValueListenable<AsyncValue<List<skir.Organization>>> organizations,
) implements SearchSource {
  final _snapshotsController = BehaviorSubject<SearchSourceSnapshot>.seeded(
    SearchSourceSnapshot.loading(),
  );

  late final _searchRefresher = SearchRefresher(
    [organizations],
    search,
    onChange: _updateIndex,
  );

  final _index = Searchlight.create(
    schema: Schema({"name": TypedField(.string)}),
  );

  Map<String, skir.Organization> get orgs {
    return {
      for (final org in organizations.value.value ?? <skir.Organization>[])
        org.organizationId.toSurrealQl(): org,
    };
  }

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshotsController.stream;

  @override
  List<QuerySelectorDefinition> get selectors => const [];

  @override
  void initialize(SearchQueryContext context) {
    _searchRefresher.initialize(context);
    _updateIndex();

    search(context);
  }

  void _updateIndex() {
    final organizations = orgs;
    final toRemove = _index.externalIdsMap.values.toSet().difference(
      organizations.keys.toSet(),
    );
    _index.removeMultiple(toRemove.toList());
    _index.upsertMultiple(
      organizations.entries
          .map((e) => {"id": e.key, "name": e.value.name})
          .toList(),
    );
  }

  @override
  void search(SearchQueryContext context) {
    _searchRefresher.search(context);

    final loading = this.organizations.value.isLoading;

    final organizations = orgs;

    SearchResult createSearchResult(SearchHit hit) {
      if (organizations[hit.id] case final org?) {
        return SearchResult(
          id: org.organizationId.toSurrealQl(),
          type: organizationSearchResultType,
          payload: org,
          title: org.name,
          isStale: loading,
        );
      }

      throw Exception("Unknown hit id: ${hit.id}");
    }

    final result = _index.search(term: context.normalizedQuery, limit: 10);
    final hits = result.hits
        .map(createSearchResult)
        .map((r) => SearchNode.result(result: r))
        .toList();

    final errors = [
      if (this.organizations.value case AsyncError(:final error))
        SearchErrorSummary(
          id: "organizations_search_error",
          message: error.toString(),
          severity: SearchErrorSeverity.error,
          sourceLabel: "Organizations",
        ),
    ];

    _snapshotsController.add(
      SearchSourceSnapshot(
        status: errors.isNotEmpty
            ? SearchSourceStatus.error
            : (loading ? SearchSourceStatus.loading : SearchSourceStatus.ready),
        nodes: hits,
        errorSummaries: errors,
      ),
    );
  }

  @override
  void dispose() {
    _searchRefresher.dispose();
    _index.dispose();
  }
}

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
