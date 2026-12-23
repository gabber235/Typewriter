import "package:typewriter_panel/typewriter_panel.dart";

/// Produces the result tree and query feedback consumed by a search session.
///
/// A source owns its external work and publishes immutable snapshots. The
/// caller initializes it once, may issue multiple searches, and must dispose it
/// to release subscriptions and other resources. [selectors] describes the
/// query syntax available to the source, while [preview] resolves detail for a
/// selected result without changing the result snapshot.
abstract interface class SearchSource {
  /// Emits source state changes, including loading, ready, idle, and error state.
  Stream<SearchSourceSnapshot> get snapshots;

  /// Static query syntax and selector ownership exposed by this source.
  List<QuerySelectorDefinition> get selectors;

  /// Starts source owned initialization.
  void initialize(SearchQueryContext context);

  /// Starts or replaces the search for [context].
  void search(SearchQueryContext context);

  /// Loads detail for [request].
  Future<SearchPreviewRequestResult> preview(SearchPreviewRequest request);

  /// Releases source resources and prevents further output.
  void dispose();
}

/// Optional capability for sources that can abandon a search nobody waits for.
abstract interface class CancellableSearchSource {
  /// Retires the current request, also when it has not answered yet.
  ///
  /// Its results, errors and completion are never emitted. The source stays
  /// usable, and the next search starts a new request.
  void cancel();
}

/// Cancels a search on any source.
extension SearchSourceCancellation on SearchSource {
  /// Retires the current request when this source supports it. The caller must
  /// still ignore output, since other sources keep running.
  void cancelSearch() {
    if (this case final CancellableSearchSource source) source.cancel();
  }
}

/// What a list shows of the results it got, and which it still refers to.
@immutable
final class SearchDemand {
  const SearchDemand({
    required this.visible,
    this.kept = const {},
    this.newOrder = false,
  });

  /// The IDs of the results and gaps on screen.
  final Set<String> visible;

  /// The IDs of the results that are selected or previewed, also off screen.
  final Set<String> kept;

  /// Whether the person asked for the order a source holds back, which it told
  /// with [SearchGuidance.offersNewOrder]. Set only for that one request.
  final bool newOrder;

  /// Whether the list shows or refers to the result [id].
  bool names(String id) => visible.contains(id) || kept.contains(id);
}

/// Optional capability for sources that hold only a part of a long result.
///
/// Such a source answers a search with its first rows and stands a
/// [SearchGapNode] for the rows it knows of but does not hold. A list tells it
/// what is on screen, and the source reads what is near and drops what is far.
/// [SearchRanges] decides both for a source that reads by position.
abstract interface class RangedSearchSource {
  /// Takes [demand] of a list over the latest snapshot.
  ///
  /// It can hold IDs of other sources, and is ignored when it shows nothing of
  /// this one or no search was answered yet. The same demand can come any number
  /// of times, also right after a failed read, so a source acts only when the
  /// ranges it needs changed. A failure is told in a snapshot, never thrown.
  void demand(SearchDemand demand);
}

/// Passes a demand to any source.
extension SearchSourceDemand on SearchSource {
  /// Tells this source what is on screen when it holds only a part.
  void demandRange(SearchDemand demand) {
    if (this case final RangedSearchSource source) source.demand(demand);
  }
}

/// Optional capability for sources whose selector values come from live data.
abstract interface class SearchSelectorCompletionSource {
  Future<SearchSelectorCompletionResult> completeSelector(
    SearchSelectorCompletionRequest request,
  );
}
