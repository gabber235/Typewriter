import "package:typewriter_panel/typewriter_panel.dart";

/// Presents a watched list, and [actions] after it, as one section of results.
///
/// It lists everything and leaves filtering to a decorator, such as
/// [RankedSearchSourceX.ranked]. While the list reloads, its earlier results
/// stay as stale ones. A failure is shown beside them.
final class ListedSearchSource<T> implements SearchSource {
  ListedSearchSource({
    required this.id,
    required this.title,
    required this.items,
    required this.resultOf,
    this.actions = const [],
  });

  final String id;
  final String title;
  final ValueListenable<AsyncValue<List<T>>> items;
  final SearchResult Function(T item) resultOf;
  final List<SearchResult> actions;

  final _snapshots = BehaviorSubject<SearchSourceSnapshot>.seeded(
    SearchSourceSnapshot.loading(),
  );

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  List<QuerySelectorDefinition> get selectors => const [];

  @override
  void initialize(SearchQueryContext context) {
    items.addListener(_emit);
    _emit();
  }

  @override
  void search(SearchQueryContext context) => _emit();

  void _emit() {
    final current = items.value;
    final results = [
      for (final item in current.value ?? <T>[])
        resultOf(item).copyWith(isStale: current.isLoading),
      ...actions,
    ];
    _snapshots.add(
      SearchSourceSnapshot(
        status: switch (current) {
          AsyncError() => SearchSourceStatus.error,
          _ when current.isLoading => SearchSourceStatus.loading,
          _ => SearchSourceStatus.ready,
        },
        nodes: [
          if (results.isNotEmpty)
            SearchNode.section(
              id: id,
              title: title,
              children: [
                for (final result in results) SearchNode.result(result: result),
              ],
            ),
        ],
        errorSummaries: [
          if (current case AsyncError(:final error))
            SearchErrorSummary(
              id: "${id}_search_error",
              message: error.toString(),
              severity: SearchErrorSeverity.error,
              sourceLabel: title,
            ),
        ],
      ),
    );
  }

  @override
  Future<SearchPreviewRequestResult> preview(
    SearchPreviewRequest request,
  ) async => SearchPreviewRequestResult.error(
    message: "$title have no separate preview",
  );

  @override
  void dispose() {
    items.removeListener(_emit);
    _snapshots.close();
  }
}
