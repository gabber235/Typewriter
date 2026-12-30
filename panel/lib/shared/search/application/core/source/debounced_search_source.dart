import "package:typewriter_panel/typewriter_panel.dart";

/// Delays searches until input has been quiet for [duration].
///
/// A new search retires the previous one at once, so nothing the child still
/// sends can pass for an answer to the query that waits.
final class DebouncedSearchSource extends DelegatingSearchSource {
  DebouncedSearchSource({required super.source, required this.duration});

  final Duration duration;

  Timer? _timer;

  @override
  void search(SearchQueryContext context) {
    cancel();
    _timer = Timer(duration, () => super.search(context));
  }

  @override
  void cancel() {
    _timer?.cancel();
    _timer = null;
    super.cancel();
  }

  @override
  void onSnapshot(SearchSourceSnapshot snapshot) => emit(snapshot);

  @override
  void dispose() {
    if (disposed) return;
    _timer?.cancel();
    _timer = null;

    super.dispose();
  }
}

/// Adds input debouncing to a source.
extension DebouncedSearchSourceX on SearchSource {
  SearchSource debounced(Duration duration) {
    return DebouncedSearchSource(source: this, duration: duration);
  }
}
