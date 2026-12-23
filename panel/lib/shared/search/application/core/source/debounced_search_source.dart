import "package:typewriter_panel/typewriter_panel.dart";

/// Delays search and preview requests until input has been quiet for [duration].
///
/// A new search retires the previous one at once, so nothing the child still
/// sends can pass for an answer to the query that waits.
///
/// A newer request supersedes a pending preview with an explicit error result.
/// Disposal cancels timers and completes any pending preview request.
final class DebouncedSearchSource extends DelegatingSearchSource {
  DebouncedSearchSource({required super.source, required this.duration});

  final Duration duration;

  Timer? _timer;

  Timer? _previewTimer;
  SearchPreviewRequest? _pendingPreviewRequest;
  Completer<SearchPreviewRequestResult>? _pendingPreviewCompleter;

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
  Future<SearchPreviewRequestResult> preview(SearchPreviewRequest request) {
    final pendingCompleter = _pendingPreviewCompleter;
    if (pendingCompleter != null && !pendingCompleter.isCompleted) {
      pendingCompleter.complete(
        const SearchPreviewRequestResult.error(
          message: "Preview request superseded by a newer request",
        ),
      );
    }

    _pendingPreviewRequest = request;
    _previewTimer?.cancel();

    final completer = Completer<SearchPreviewRequestResult>();
    _pendingPreviewCompleter = completer;

    _previewTimer = Timer(duration, () async {
      final pendingRequest = _pendingPreviewRequest;
      final activeCompleter = _pendingPreviewCompleter;
      _pendingPreviewRequest = null;
      _pendingPreviewCompleter = null;

      if (pendingRequest == null || activeCompleter == null) return;

      try {
        final result = await source.preview(pendingRequest);
        if (!activeCompleter.isCompleted) {
          activeCompleter.complete(result);
        }
      } catch (error, stackTrace) {
        if (!activeCompleter.isCompleted) {
          activeCompleter.completeError(error, stackTrace);
        }
      }
    });

    return completer.future;
  }

  @override
  void dispose() {
    if (disposed) return;
    _timer?.cancel();
    _timer = null;

    _previewTimer?.cancel();
    _previewTimer = null;
    _pendingPreviewRequest = null;
    final pendingCompleter = _pendingPreviewCompleter;
    _pendingPreviewCompleter = null;
    if (pendingCompleter != null && !pendingCompleter.isCompleted) {
      pendingCompleter.complete(
        const SearchPreviewRequestResult.error(
          message: "Preview request cancelled",
        ),
      );
    }

    super.dispose();
  }
}

/// Adds input debouncing to a source.
extension DebouncedSearchSourceX on SearchSource {
  SearchSource debounced(Duration duration) {
    return DebouncedSearchSource(source: this, duration: duration);
  }
}
