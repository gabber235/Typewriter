part of "portable_search_compiler.dart";

/// Shows the rows of a published collection as results of [provider], each
/// identified by the key its collection declares.
final class _PortableProjectedSearchSource
    extends _PortableFoundSearchSource<skir.ResourceId, PortableProjectedRows> {
  _PortableProjectedSearchSource({
    required PortableProjectedRows rows,
    required this.provider,
    required super.evaluation,
    required super.providerPath,
  }) : super(found: rows, selectorDefinitions: provider.selectors);

  final skir.CollectionSearchProvider provider;

  @override
  void find(SearchQueryContext query) =>
      found.search(query.normalizedQuery, _bindingsFor(query));

  Map<skir.ExpressionBindingId, PortableExpressionBinding> _bindingsFor(
    SearchQueryContext query,
  ) => evaluation.environment.expressionBindings(
    query: query,
    queryBinding: evaluation.queryBinding,
    selectors: selectorDefinitions,
  );

  /// Why [choice], shown by this source or kept in its history, cannot be made
  /// now. Null when the Realm still offers its row and it writes the same.
  Future<String?> refusalOf(PortableMappedSearchPayload choice) async {
    final query = _query ?? SearchQueryContext.empty;
    final PortableCollectionRowProjection? row;
    try {
      row = await found.confirm(choice.key, _bindingsFor(query));
    } on Object catch (error) {
      return "This choice could not be confirmed: $error";
    }
    if (row == null) return "This can no longer be chosen here";
    return switch (_resultOf(row, query)?.payload) {
      PortableMappedSearchPayload(:final selectedValue)
          when selectedValue == choice.selectedValue =>
        null,
      _ => "This changed since it was found, search for it again",
    };
  }

  SearchResult? _resultOf(
    PortableCollectionRowProjection row,
    SearchQueryContext query,
  ) => evaluation.mapResult(
    row.row,
    row.key,
    provider.result,
    query,
    selectorDefinitions,
    providerPath,
  );

  @override
  ({Map<skir.ResourceId, SearchResultNode> results, String? problem}) resultsOf(
    List<skir.ResourceId> held,
    SearchQueryContext query,
  ) {
    final projection = found.project(held);
    return (
      results: {
        for (final row in projection.rows)
          // An edit can take a choice away before the Realm answers again.
          if (row.selectable)
            if (_resultOf(row, query) case final result?)
              row.resource: SearchResultNode(result: result),
      },
      problem: projection.problem,
    );
  }
}
