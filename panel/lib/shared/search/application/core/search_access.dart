import "package:typewriter_panel/typewriter_panel.dart";

/// Names the results a source may no longer show.
///
/// A source reports it on the [SearchErrorSummary] that ends its search. Every
/// holder of earlier results drops the covered ones, wherever it sits in the
/// composition, and keeps those of other sources. An ordinary failure carries
/// none, so what was found before it stays.
abstract interface class SearchAccessLoss {
  /// Whether [result] came from the source that lost access, also when it was
  /// found or stored before.
  bool covers(SearchResult result);
}

/// Reads and applies the access losses of a snapshot.
extension SearchSnapshotAccess on SearchSourceSnapshot {
  /// The losses the current search reports.
  List<SearchAccessLoss> get accessLosses => [
    for (final error in errorSummaries) ?error.lostAccess,
  ];
}

/// Applies several losses at once.
extension SearchAccessLosses on Iterable<SearchAccessLoss> {
  bool cover(SearchResult result) => any((loss) => loss.covers(result));

  /// [nodes] without the covered results and without sections that end up
  /// empty. Only results known to be allowed stay.
  List<SearchNode> allowedIn(List<SearchNode> nodes) {
    final kept = <SearchNode>[];
    for (final node in nodes) {
      if (node case SearchResultNode(:final result)) {
        if (!cover(result)) kept.add(node);
      } else if (node case SearchSectionNode()) {
        final children = allowedIn(node.children);
        if (children.isNotEmpty) kept.add(node.copyWith(children: children));
      }
    }
    return kept;
  }
}
