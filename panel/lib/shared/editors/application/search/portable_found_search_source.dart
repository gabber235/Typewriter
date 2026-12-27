part of "portable_search_compiler.dart";

/// Shows rows the Realm finds as results.
///
/// The Realm decides which rows belong and their order. Rows found before
/// an ordinary failure stay. Losing access ends the search and takes back every
/// row it ever gave.
abstract base class _PortableFoundSearchSource<
  R,
  F extends PortableFoundRows<R>
>
    extends _PortableLeafSearchSource
    implements CancellableSearchSource, RangedSearchSource {
  _PortableFoundSearchSource({
    required this.found,
    required super.evaluation,
    required super.providerPath,
    required super.selectorDefinitions,
  });

  final F found;

  /// The query to answer; null when nobody waits for one.
  SearchQueryContext? _query;

  /// The row ID in [found] by the ID of each shown result.
  Map<String, String> _foundRows = const {};

  /// Starts finding what matches [query].
  void find(SearchQueryContext query);

  /// The result each of [held] shows as the working document has it now, or
  /// why none can be shown.
  ({Map<R, SearchResultNode> results, String? problem}) resultsOf(
    List<R> held,
    SearchQueryContext query,
  );

  /// What this source tells about its results, beside their order.
  List<SearchGuidance> get guidance => const [];

  @override
  void initialize(SearchQueryContext context) {
    found.addListener(_publish);
    super.initialize(context);
  }

  @override
  void search(SearchQueryContext context) {
    if (disposed) return;
    _query = context;
    find(context);
  }

  @override
  void cancel() {
    _query = null;
    _foundRows = const {};
    found.cancel();
  }

  @override
  void demand(SearchDemand demand) {
    if (disposed || _query == null) return;
    found.demand(
      SearchDemand(
        visible: _foundRowsOf(demand.visible),
        kept: _foundRowsOf(demand.kept),
        newOrder: demand.newOrder,
      ),
    );
  }

  /// A gap shows no row and keeps its ID.
  Set<String> _foundRowsOf(Set<String> shown) => {
    for (final id in shown) _foundRows[id] ?? id,
  };

  void _publish() {
    final query = _query;
    if (disposed || query == null) return;
    final failure = found.failure;
    if (failure != null && found.lostAccess) {
      cancel();
      return emit(
        _searchError(
          providerPath,
          failure,
          lostAccess: _PortableAccessLoss(providerPath),
        ),
      );
    }
    final held = <R>[];
    found.ranges.nodes((row) {
      held.add(row);
      return null;
    });
    final (:results, :problem) = resultsOf(held, query);
    _foundRows = {
      for (final MapEntry(key: row, value: node) in results.entries)
        node.result.id: found.ranges.idOf(row),
    };
    if (problem != null) return emit(_searchError(providerPath, problem));
    final nodes = found.ranges.nodes((row) => results[row]);
    final guidance = [
      ...this.guidance,
      if (found.orderWaits)
        SearchGuidance(
          id: "$providerPath.order",
          title: "The order of the results changed",
          visibility: SearchGuidanceVisibility.always,
          offersNewOrder: true,
        ),
    ];
    emit(
      failure != null
          ? _searchError(
              providerPath,
              failure,
              nodes: nodes,
            ).copyWith(guidance: guidance)
          : found.reading
          ? SearchSourceSnapshot.loading(nodes: nodes, guidance: guidance)
          : SearchSourceSnapshot.ready(nodes: nodes, guidance: guidance),
    );
  }

  @override
  void dispose() {
    if (disposed) return;
    cancel();
    found
      ..removeListener(_publish)
      ..dispose();
    super.dispose();
  }
}
