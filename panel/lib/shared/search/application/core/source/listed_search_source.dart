import "package:typewriter_panel/typewriter_panel.dart";

/// Presents a watched list as results.
///
/// It lists everything and leaves filtering to a decorator, such as
/// [RankedSearchSourceX.ranked]. While the list reloads, its earlier results
/// stay as stale ones. A failure is shown beside them.
final class ListedSearchSource<T> implements SearchSource {
  ListedSearchSource({
    required this.title,
    required this.items,
    required this.resultOf,
  });

  /// What the list is called where it could not be read.
  final String title;
  final ValueListenable<AsyncValue<List<T>>> items;
  final SearchResult Function(T item) resultOf;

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
    _snapshots.add(
      SearchSourceSnapshot(
        status: switch (current) {
          AsyncError() => SearchSourceStatus.error,
          _ when current.isLoading => SearchSourceStatus.loading,
          _ => SearchSourceStatus.ready,
        },
        nodes: [
          for (final item in current.value ?? <T>[])
            SearchNode.result(
              result: resultOf(item).copyWith(isStale: current.isLoading),
            ),
        ],
        errorSummaries: [
          if (current case AsyncError(:final error))
            SearchErrorSummary(
              id: "${title.toLowerCase()}_search_error",
              message: error.toString(),
              severity: SearchErrorSeverity.error,
              sourceLabel: title,
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    items.removeListener(_emit);
    _snapshots.close();
  }
}
