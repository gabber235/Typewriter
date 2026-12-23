import "package:typewriter_panel/typewriter_panel.dart";

/// Replays ready snapshots by query context while the child searches again.
///
/// Until a search finds something, the last ready result tree can be retained
/// and is marked stale. The first batch replaces it, and stays when the search
/// then fails. Guidance and errors always describe the current search.
///
/// Successful previews are cached by result ID for this source
/// lifetime without freshness checks; use stable IDs whose preview can safely
/// be reused across query contexts.
///
/// When a search reports a [SearchAccessLoss], every result and preview it
/// covers is forgotten at once, and previews on their way are refused.
final class CachedSearchSource extends DelegatingSearchSource {
  CachedSearchSource({
    required super.source,
    this.capacity = 100,
    this.retainStaleResults = true,
  }) : assert(capacity > 0);

  final int capacity;
  final bool retainStaleResults;

  SearchSourceSnapshot? _cachedReadySnapshot;

  /// What the current search found before it finished.
  List<SearchNode> _partialNodes = const [];
  SearchQueryContext? _activeContext;
  final Map<SearchQueryContext, SearchSourceSnapshot> _queryCache = {};
  final Map<String, SearchPreviewRequestResultData> _previewCache = {};
  final Set<_PendingPreview> _pendingPreviews = {};

  @override
  void initialize(SearchQueryContext context) {
    _activeContext = context;
    super.initialize(context);
  }

  @override
  void search(SearchQueryContext context) {
    _activeContext = context;
    _partialNodes = const [];
    final cached = _queryCache.remove(context);
    if (cached != null) {
      _queryCache[context] = cached;
      _cachedReadySnapshot = cached;
      emit(cached);
    } else if (retainStaleResults && _cachedReadySnapshot != null) {
      emit(
        SearchSourceSnapshot.loading(
          nodes: _markNodesStale(_cachedReadySnapshot!.nodes),
        ),
      );
    }
    super.search(context);
  }

  @override
  Future<SearchPreviewRequestResult> preview(
    SearchPreviewRequest request,
  ) async {
    final cachedResult = _previewCache[request.resultId];
    if (cachedResult != null) return cachedResult;

    final pending = _PendingPreview(request.resultId);
    _pendingPreviews.add(pending);
    try {
      final result = await Future.any([
        source.preview(request),
        pending.refused,
      ]);
      // The answer may have arrived just before access was lost.
      if (pending.isRefused) return await pending.refused;
      if (result case SearchPreviewRequestResultData()) {
        _previewCache[request.resultId] = result;
      }
      return result;
    } finally {
      _pendingPreviews.remove(pending);
    }
  }

  @override
  void onSnapshot(SearchSourceSnapshot snapshot) {
    final losses = snapshot.accessLosses;
    if (losses.isNotEmpty) _forget(losses, shown: snapshot.nodes);
    switch (snapshot.status) {
      case SearchSourceStatus.ready:
        _cachedReadySnapshot = snapshot;
        _partialNodes = const [];
        _rememberActiveQuery(snapshot);
        emit(snapshot);
      case SearchSourceStatus.idle:
        _partialNodes = const [];
        emit(snapshot);
      case SearchSourceStatus.loading || SearchSourceStatus.error:
        if (snapshot.nodes.isNotEmpty) _partialNodes = snapshot.nodes;
        emit(snapshot.copyWith(nodes: _nodesInProgress));
    }
  }

  void _forget(
    List<SearchAccessLoss> losses, {
    required List<SearchNode> shown,
  }) {
    final known = [
      shown,
      _partialNodes,
      ?_cachedReadySnapshot?.nodes,
      ..._queryCache.values.map((snapshot) => snapshot.nodes),
    ];
    final allowed = <String>{};
    final covered = <String>{};
    for (final node
        in known
            .expand((nodes) => nodes.walk())
            .whereType<SearchResultNode>()) {
      (losses.cover(node.result) ? covered : allowed).add(node.result.id);
    }
    // A preview only knows an ID. One whose result is no longer held may
    // belong to anyone, so it goes too.
    bool mayPreview(String id) => allowed.contains(id) && !covered.contains(id);

    _partialNodes = losses.allowedIn(_partialNodes);
    _cachedReadySnapshot = _cachedReadySnapshot?.without(losses);
    final kept = {
      for (final MapEntry(:key, :value) in _queryCache.entries)
        key: ?value.without(losses),
    };
    _queryCache
      ..clear()
      ..addAll(kept);
    _previewCache.removeWhere((id, _) => !mayPreview(id));
    for (final pending in _pendingPreviews) {
      if (!mayPreview(pending.resultId)) pending.refuse();
    }
  }

  List<SearchNode> get _nodesInProgress {
    if (_partialNodes.isNotEmpty) return _partialNodes;
    final cached = _cachedReadySnapshot;
    if (cached == null || !retainStaleResults) return const [];
    return _markNodesStale(cached.nodes);
  }

  void _rememberActiveQuery(SearchSourceSnapshot snapshot) {
    final context = _activeContext;
    if (context == null) return;
    _queryCache.remove(context);
    // A replay must not report a loss again after access returned.
    _queryCache[context] = snapshot.copyWith(
      errorSummaries: [
        for (final error in snapshot.errorSummaries)
          if (error.lostAccess == null) error,
      ],
    );
    if (_queryCache.length <= capacity) return;
    _queryCache.remove(_queryCache.keys.first);
  }

  List<SearchNode> _markNodesStale(List<SearchNode> nodes) {
    return nodes.map(_markNodeStale).toList();
  }

  SearchNode _markNodeStale(SearchNode node) {
    return switch (node) {
      SearchResultNode(:final result) => SearchNode.result(
        result: result.copyWith(isStale: true),
      ),
      SearchSectionNode(
        :final id,
        :final title,
        :final subtitle,
        :final children,
      ) =>
        SearchNode.section(
          id: id,
          title: title,
          subtitle: subtitle,
          children: _markNodesStale(children),
        ),
      SearchGapNode() => node,
    };
  }
}

/// A preview the child has not answered yet.
final class _PendingPreview {
  _PendingPreview(this.resultId);

  final String resultId;
  final _refused = Completer<SearchPreviewRequestResult>();

  bool get isRefused => _refused.isCompleted;

  /// The answer once access to the result is lost.
  Future<SearchPreviewRequestResult> get refused => _refused.future;

  void refuse() {
    if (isRefused) return;
    _refused.complete(
      const SearchPreviewRequestResult.error(
        message: "Preview is no longer accessible",
      ),
    );
  }
}

extension on SearchSourceSnapshot {
  /// What of this answer may still be shown, or null when nothing is left. Its
  /// guidance may describe removed results, so the next answer brings it back.
  SearchSourceSnapshot? without(List<SearchAccessLoss> losses) {
    final allowed = losses.allowedIn(nodes);
    if (allowed.isEmpty) return null;
    return copyWith(
      nodes: allowed,
      guidance: const [],
      selectorValidations: const [],
    );
  }
}

/// Adds query and preview caching to a source.
extension CachedSearchSourceX on SearchSource {
  SearchSource cached({int capacity = 100, bool retainStaleResults = true}) {
    return CachedSearchSource(
      source: this,
      capacity: capacity,
      retainStaleResults: retainStaleResults,
    );
  }
}
