part of "portable_search_compiler.dart";

/// Shows the candidates of an operation input field as rows of [provider].
final class _PortableCandidateSearchSource
    extends _PortableFoundSearchSource<skir.ResourceId, PortableCandidates> {
  _PortableCandidateSearchSource({
    required PortableCandidates candidates,
    required this.provider,
    required super.evaluation,
    required super.providerPath,
  }) : super(found: candidates, selectorDefinitions: provider.selectors);

  final skir.RealmCallbackSearchProvider provider;

  @override
  void find(SearchQueryContext query) => found.search(query.normalizedQuery);

  @override
  ({Map<skir.ResourceId, SearchResultNode> results, String? problem}) resultsOf(
    List<skir.ResourceId> held,
    SearchQueryContext query,
  ) => (
    results: {
      for (final candidate in held)
        if (found.rowOf(candidate) case final row?)
          candidate:
              ?(mapValues(
                    [row],
                    provider.key,
                    provider.result,
                    query,
                  ).firstOrNull
                  as SearchResultNode?),
    },
    problem: null,
  );
}
