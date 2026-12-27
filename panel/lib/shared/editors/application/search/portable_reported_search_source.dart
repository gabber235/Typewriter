part of "portable_search_compiler.dart";

/// Shows the values the game servers report as results, each with what the
/// servers say about it.
final class _PortableReportedSearchSource
    extends _PortableFoundSearchSource<skir.DataValue, PortableReportedRows> {
  _PortableReportedSearchSource({
    required PortableReportedRows rows,
    required super.evaluation,
    required super.providerPath,
  }) : super(found: rows, selectorDefinitions: const []);

  @override
  void find(SearchQueryContext query) => found.search(query.normalizedQuery);

  @override
  List<SearchGuidance> get guidance => [
    if (found.guidance case final missing?)
      SearchGuidance(
        id: "$providerPath.reports",
        title: missing,
        visibility: SearchGuidanceVisibility.always,
      ),
  ];

  /// Why [value] cannot be chosen now, or null when the servers allow it.
  Future<String?> refusalOf(skir.DataValue value) async {
    try {
      final row = await found.confirm(value);
      return row == null ? "This can no longer be chosen here" : row.refusal;
    } on Object catch (error) {
      return "This choice could not be confirmed: $error";
    }
  }

  @override
  ({Map<skir.DataValue, SearchResultNode> results, String? problem}) resultsOf(
    List<skir.DataValue> held,
    SearchQueryContext query,
  ) => (
    results: {
      for (final value in held)
        if (found.rowOf(value) case final row?)
          value: SearchResultNode(
            result: SearchResult(
              id: "$providerPath:${canonicalAuthoredValue(value)}",
              type: portableSearchResultType,
              payload: PortableSearchPayload.reported(
                selectedValue: value,
                row: row,
                providerPath: providerPath,
                query: query,
              ),
              title: row.label.isEmpty ? "Unnamed" : row.label,
              subtitle: row.refusal,
            ),
          ),
    },
    problem: null,
  );
}
