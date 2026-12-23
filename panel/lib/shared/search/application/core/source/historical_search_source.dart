import "package:typewriter_panel/typewriter_panel.dart";

/// Persistence boundary for the most recently committed search results.
abstract interface class SearchHistoryStorage {
  Future<List<SearchResult>> loadValidResults({
    required String key,
    required int capacity,
  });

  Future<void> replaceResults({
    required String key,
    required List<SearchResult> results,
  });
}

/// Shows committed results for an empty query and persists their recency.
///
/// History is loaded asynchronously. Selections received before loading are
/// held and applied afterward. Nonempty queries pass through unchanged, while
/// empty queries receive a history section before the child tree. While the
/// child has not answered the current query, history shows as loading.
///
/// When the child reports a [SearchAccessLoss], the results it covers leave
/// the history and its storage, also when they load later.
final class HistoricalSearchSource extends DelegatingSearchSource {
  HistoricalSearchSource({
    required super.source,
    required this.key,
    required this.label,
    required this.capacity,
    required this.storage,
    required this.committedSelections,
  }) : assert(key.isNotEmpty),
       assert(label.isNotEmpty),
       assert(capacity > 0) {
    _selectionSubscription = committedSelections.listen(_onSelection);
  }

  final String key;
  final String label;
  final int capacity;
  final SearchHistoryStorage storage;
  final Stream<SearchResult> committedSelections;

  StreamSubscription<SearchResult>? _selectionSubscription;
  final Map<String, SearchResult> _knownResults = {};
  final List<SearchResult> _pendingSelections = [];
  List<SearchResult> _recent = const [];

  /// Losses reported before the stored history arrived.
  final List<SearchAccessLoss> _lossesBeforeLoad = [];
  SearchQueryContext _activeContext = SearchQueryContext.empty;

  /// The child's latest answer to the current query.
  SearchSourceSnapshot? _childSnapshot;
  Future<void> _writeChain = Future.value();
  bool _initialized = false;
  bool _loaded = false;

  @override
  void initialize(SearchQueryContext context) {
    if (_initialized) return;
    _initialized = true;
    _activeContext = context;
    unawaited(_load());
    super.initialize(context);
  }

  @override
  void search(SearchQueryContext context) {
    _activeContext = context;
    _childSnapshot = null;
    if (_isEmptyQuery && _loaded) _emitHistory();
    super.search(context);
  }

  @override
  void dispose() {
    unawaited(_selectionSubscription?.cancel());
    _selectionSubscription = null;
    super.dispose();
  }

  Future<void> _load() async {
    List<SearchResult> loaded;
    try {
      loaded = await storage.loadValidResults(key: key, capacity: capacity);
    } on Object {
      loaded = const [];
    }
    if (disposed) return;

    _recent = _deduplicate(loaded);
    _loaded = true;
    _forget(_lossesBeforeLoad);
    for (final result in _pendingSelections) {
      _remember(result);
    }
    _pendingSelections.clear();
    if (_isEmptyQuery) _emitHistory();
  }

  @override
  void onSnapshot(SearchSourceSnapshot snapshot) {
    _childSnapshot = snapshot;
    final losses = snapshot.accessLosses;
    if (_loaded) {
      _forget(losses);
    } else {
      _lossesBeforeLoad.addAll(losses);
      _pendingSelections.removeWhere(losses.cover);
    }
    _knownResults
      ..clear()
      ..addEntries(
        snapshot.nodes.walk().whereType<SearchResultNode>().map(
          (node) => MapEntry(node.result.id, node.result),
        ),
      );

    if (!_isEmptyQuery || !_loaded) {
      emit(snapshot);
      return;
    }
    _emitHistory();
  }

  void _onSelection(SearchResult selection) {
    final result = _knownResults[selection.id] ?? _findRecent(selection.id);
    if (result == null) return;
    if (!_loaded) {
      _pendingSelections.add(result);
      return;
    }

    _remember(result);
    if (_isEmptyQuery) _emitHistory();
  }

  void _remember(SearchResult result) {
    _recent = [
      result,
      ..._recent.where((item) => item.id != result.id),
    ].take(capacity).toList(growable: false);
    _store();
  }

  void _forget(List<SearchAccessLoss> losses) {
    final allowed = _recent.whereNot(losses.cover).toList(growable: false);
    if (allowed.length == _recent.length) return;
    _recent = allowed;
    _store();
  }

  void _store() {
    final stored = _recent;
    _writeChain = _writeChain
        .then((_) => storage.replaceResults(key: key, results: stored))
        .onError((_, _) {});
  }

  List<SearchResult> _deduplicate(List<SearchResult> results) {
    final seen = <String>{};
    return results
        .where((result) => seen.add(result.id))
        .take(capacity)
        .toList(growable: false);
  }

  SearchResult? _findRecent(String id) {
    for (final result in _recent) {
      if (result.id == id) return result;
    }
    return null;
  }

  void _emitHistory() {
    final snapshot = _childSnapshot ?? SearchSourceSnapshot.loading();
    if (_recent.isEmpty) {
      emit(snapshot);
      return;
    }

    final nodes = [
      SearchNode.section(
        id: "history:$key",
        title: label,
        children: _recent
            .map((result) => SearchNode.result(result: result))
            .toList(growable: false),
      ),
      ...snapshot.nodes,
    ];
    final status = snapshot.status == SearchSourceStatus.idle
        ? SearchSourceStatus.ready
        : snapshot.status;
    emit(snapshot.copyWith(status: status, nodes: nodes));
  }

  bool get _isEmptyQuery => _activeContext.normalizedQuery.isEmpty;
}

/// Adds persisted recent results to a source's empty query.
extension HistoricalSearchSourceX on SearchSource {
  SearchSource withHistory({
    required String key,
    required String label,
    required int capacity,
    required SearchHistoryStorage storage,
    required Stream<SearchResult> committedSelections,
  }) {
    return HistoricalSearchSource(
      source: this,
      key: key,
      label: label,
      capacity: capacity,
      storage: storage,
      committedSelections: committedSelections,
    );
  }
}
