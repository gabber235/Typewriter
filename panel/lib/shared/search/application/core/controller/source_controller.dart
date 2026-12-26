import "package:typewriter_panel/typewriter_panel.dart";

/// Owns raw query text and the parsed context sent to a [SearchSource].
///
/// Source selector definitions are merged with [baseSelectors] at construction.
/// A changed parsed context
/// triggers one source search, so callers should use [updateQuery] for user
/// input and [triggerQuery] only when the same context must be reissued.
/// A source that fails to start is disposed before the error is passed on.
class SourceController extends ChangeNotifier {
  SourceController({
    required this.source,
    required this.baseSelectors,
    String initialQuery = "",
  }) {
    try {
      _mergedSelectors = List.unmodifiable(
        baseSelectors.merge(source.selectors),
      );
      _lastRawQuery = initialQuery;
      _lastSearchedContext = _parseContext(initialQuery);

      _sourceSubscription = source.snapshots.listen(_onSourceSnapshot);
      source.initialize(_lastSearchedContext);
    } on Object {
      dispose();
      rethrow;
    }
  }

  final SearchSource source;
  final List<QuerySelectorDefinition> baseSelectors;

  SearchSourceSnapshot _snapshot = SearchSourceSnapshot.idle();
  SearchSourceSnapshot get snapshot => _snapshot;

  late final List<QuerySelectorDefinition> _mergedSelectors;
  List<QuerySelectorDefinition> get selectors => _mergedSelectors;

  late String _lastRawQuery;
  late SearchQueryContext _lastSearchedContext;
  String get query => _lastRawQuery;
  SearchQueryContext get queryContext => _lastSearchedContext;
  late SearchQueryReading _reading;

  List<QueryParseIssue> get validationIssues {
    final rejected = snapshot.selectorValidations
        .where((item) => item.status == SearchSelectorValidationStatus.rejected)
        .toList();
    if (rejected.isEmpty) return const [];

    return [
      for (final (:selector, :range) in _reading.selectors)
        if (selector.value case final value?)
          if (rejected.any(
            (item) =>
                item.selectorId == selector.selectorId &&
                (_isCaseSensitive(selector.selectorId)
                    ? item.value == value
                    : item.value.toLowerCase() == value.toLowerCase()),
          ))
            QueryParseIssue(
              code: QueryIssueCode.invalidSelectorValue,
              severity: QuerySeverity.error,
              message:
                  "Unknown value $value for selector ${selector.selectorId}",
              range: range,
            ),
    ];
  }

  bool _isCaseSensitive(String selectorId) => selectors
      .firstWhere((definition) => definition.id == selectorId)
      .caseSensitive;

  StreamSubscription<SearchSourceSnapshot>? _sourceSubscription;

  /// Parses [rawQuery], updates the authoritative query context, and searches
  /// when the parsed context differs from the previous search.
  void updateQuery(String rawQuery) {
    _lastRawQuery = rawQuery;
    final newContext = _parseContext(rawQuery);

    if (newContext == _lastSearchedContext) {
      return;
    }

    _lastSearchedContext = newContext;
    triggerQuery();
  }

  SearchQueryContext _parseContext(String rawQuery) {
    _reading = SearchQueryReading.parse(rawQuery, definitions: selectors);
    return _reading.context;
  }

  /// Reissues the last parsed context without reparsing the raw query.
  void triggerQuery() {
    source.search(_lastSearchedContext);
  }

  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  ) {
    final completer = source;
    if (completer is! SearchSelectorCompletionSource) {
      return Future.value(const SearchSelectorCompletionResult());
    }
    return (completer as SearchSelectorCompletionSource).completeSelector(
      request,
    );
  }

  /// Forwards the latest child snapshot to listeners as the source projection.
  void _onSourceSnapshot(SearchSourceSnapshot snapshot) {
    _snapshot = snapshot;
    notifyListeners();
  }

  /// Cancels subscriptions and transfers disposal to the owned source.
  @override
  void dispose() {
    super.dispose();

    _sourceSubscription?.cancel();
    source.dispose();
  }
}
