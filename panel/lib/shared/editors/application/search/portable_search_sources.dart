part of "portable_search_compiler.dart";

final class _PortableCustomSearchSource implements SearchSource {
  _PortableCustomSearchSource({
    required this.expression,
    required this.evaluation,
    required Iterable<skir.SearchSelectorDefinition> selectors,
  }) : selectorDefinitions = List.unmodifiable(selectors),
       selectors = List.unmodifiable(selectors.map(_querySelector));

  final skir.ExpressionNode expression;
  final _PortableSearchEvaluation evaluation;
  final List<skir.SearchSelectorDefinition> selectorDefinitions;
  @override
  final List<QuerySelectorDefinition> selectors;
  final StreamController<SearchSourceSnapshot> _snapshots =
      StreamController.broadcast(sync: true);

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  void initialize(SearchQueryContext context) => search(context);

  @override
  void search(SearchQueryContext context) {
    if (context.normalizedQuery.isEmpty) {
      _snapshots.add(SearchSourceSnapshot.ready(nodes: const []));
      return;
    }
    final evaluated = evaluation.evaluate(
      expression,
      query: context,
      selectors: selectorDefinitions,
    );
    if (evaluated is! PortableExpressionAvailable) {
      _snapshots.add(SearchSourceSnapshot.ready(nodes: const []));
      return;
    }
    _snapshots.add(
      SearchSourceSnapshot.ready(
        nodes: [
          SearchNode.result(
            result: SearchResult(
              id: "custom:${canonicalAuthoredValue(evaluated.value)}",
              type: portableSearchResultType,
              payload: PortableSearchPayload.custom(
                selectedValue: evaluated.value,
                providerPath: "custom",
                query: context,
              ),
              title: context.normalizedQuery,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Future<SearchPreviewRequestResult> preview(SearchPreviewRequest request) =>
      Future.value(
        const SearchPreviewRequestResult.error(
          message: "Custom values have no separate preview",
        ),
      );

  @override
  void dispose() => unawaited(_snapshots.close());
}

abstract base class _PortableLeafSearchSource implements SearchSource {
  _PortableLeafSearchSource({
    required this.evaluation,
    required this.providerPath,
    required Iterable<skir.SearchSelectorDefinition> selectorDefinitions,
  }) : selectorDefinitions = List.unmodifiable(selectorDefinitions),
       selectors = List.unmodifiable(selectorDefinitions.map(_querySelector));

  final _PortableSearchEvaluation evaluation;
  final String providerPath;
  final List<skir.SearchSelectorDefinition> selectorDefinitions;
  @override
  final List<QuerySelectorDefinition> selectors;
  final StreamController<SearchSourceSnapshot> _snapshots =
      StreamController.broadcast(sync: true);
  bool disposed = false;

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  void initialize(SearchQueryContext context) => search(context);

  @override
  Future<SearchPreviewRequestResult> preview(SearchPreviewRequest request) =>
      Future.value(
        const SearchPreviewRequestResult.error(
          message: "Portable search results have no separate preview",
        ),
      );

  void emit(SearchSourceSnapshot snapshot) {
    if (!disposed) _snapshots.add(snapshot);
  }

  /// The results of [values], each identified by what [key] reads from it. A
  /// value without a key is no result.
  List<SearchNode> mapValues(
    Iterable<skir.DataValue> values,
    skir.ExpressionNode key,
    skir.SearchResultMapping mapping,
    SearchQueryContext query, {
    _PortableSearchEvaluation? within,
  }) {
    final evaluation = within ?? this.evaluation;
    return [
      for (final value in values)
        if (evaluation.evaluate(
              key,
              query: query,
              selectors: selectorDefinitions,
              row: [(mapping.rowBinding, value)],
            )
            case PortableExpressionAvailable(value: final key))
          if (evaluation.mapResult(
                value,
                key,
                mapping,
                query,
                selectorDefinitions,
                providerPath,
              )
              case final result?)
            SearchNode.result(result: result),
    ];
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    unawaited(_snapshots.close());
  }
}

/// A leaf whose answer comes from outside the panel.
///
/// One request is current at a time. A new search, [cancel] and [dispose]
/// retire it at once, also before its first answer, and never wait for its
/// cleanup.
abstract base class _PortableRemoteSearchSource
    extends _PortableLeafSearchSource
    implements CancellableSearchSource {
  _PortableRemoteSearchSource({
    required super.evaluation,
    required super.providerPath,
    required super.selectorDefinitions,
  });

  _PortableSearchRequest? _current;

  /// Starts the outside work of [request], which stops once it retires.
  void start(_PortableSearchRequest request);

  @override
  void search(SearchQueryContext context) {
    if (disposed) return;
    cancel();
    final request = _current = _PortableSearchRequest(context);
    emit(SearchSourceSnapshot.loading());
    // A listener may have replaced or disposed this search already.
    if (!request.isRetired) start(request);
  }

  @override
  void cancel() {
    final request = _current;
    _current = null;
    request?.retire();
  }

  /// Shows [snapshot] as the last answer to [request], which then retires.
  void finish(_PortableSearchRequest request, SearchSourceSnapshot snapshot) {
    if (request.isRetired) return;
    cancel();
    emit(snapshot);
  }

  /// Ends [request] because its reader may no longer see what this provider
  /// gave, now or in an earlier search.
  void loseAccess(_PortableSearchRequest request, String message) => finish(
    request,
    _searchError(
      providerPath,
      message,
      lostAccess: _PortableAccessLoss(providerPath),
    ),
  );

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}

/// Covers every result the provider at [providerPath] ever gave.
final class _PortableAccessLoss implements SearchAccessLoss {
  const _PortableAccessLoss(this.providerPath);

  final String providerPath;

  @override
  bool covers(SearchResult result) => switch (result.payload) {
    PortableSearchPayload(:final providerPath) =>
      providerPath == this.providerPath,
    _ => false,
  };
}

/// One search sent outside the panel, until its reader no longer waits for it.
final class _PortableSearchRequest {
  _PortableSearchRequest(this.context);

  final SearchQueryContext context;

  // Synchronous, so the outside work stops before a replacement starts.
  final _retired = Completer<void>.sync();

  bool get isRetired => _retired.isCompleted;

  /// Completes when nothing this request still sends may be shown.
  Future<void> get retired => _retired.future;

  void retire() {
    if (!isRetired) _retired.complete();
  }
}

final class _PortableStaticSearchSource extends _PortableLeafSearchSource {
  _PortableStaticSearchSource({
    required this.provider,
    required super.evaluation,
    required super.providerPath,
  }) : super(selectorDefinitions: provider.selectors);

  final skir.StaticSearchProvider provider;

  @override
  void search(SearchQueryContext context) {
    final result = evaluation.evaluate(
      provider.values,
      query: context,
      selectors: selectorDefinitions,
    );
    if (result case PortableExpressionAvailable(:final value)) {
      final items = value.authoredItems;
      if (items != null) {
        emit(
          SearchSourceSnapshot.ready(
            nodes: mapValues(
              items.map((item) => item.value),
              provider.key,
              provider.result,
              context,
            ),
          ),
        );
        return;
      }
    }
    emit(_searchError(providerPath, "Static search values are unavailable"));
  }
}

final class _PortableUnavailableSearchSource implements SearchSource {
  _PortableUnavailableSearchSource({required this.message});

  final String message;
  final StreamController<SearchSourceSnapshot> _snapshots =
      StreamController.broadcast(sync: true);

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  List<QuerySelectorDefinition> get selectors => const [];

  @override
  void initialize(SearchQueryContext context) => search(context);

  @override
  void search(SearchQueryContext context) =>
      _snapshots.add(_searchError("unavailable", message));

  @override
  Future<SearchPreviewRequestResult> preview(SearchPreviewRequest request) =>
      Future.value(SearchPreviewRequestResult.error(message: message));

  @override
  void dispose() => unawaited(_snapshots.close());
}
