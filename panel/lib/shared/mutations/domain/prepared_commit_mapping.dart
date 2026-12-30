import "package:typewriter_panel/typewriter_panel.dart";

extension PreparedCommitMapping<T> on PreparedCommit<T> {
  /// Changes response meaning while preserving request identity and integration.
  PreparedCommit<R> mapResponse<R>(R Function(T) map) =>
      mapResult((result) => result.mapResponse(map));

  /// Changes what a result means, for a response that does not follow its own
  /// success or refusal, while preserving request identity and integration.
  PreparedCommit<R> mapResult<R>(
    SubmissionResult<R> Function(SubmissionResult<T>) map,
  ) {
    SubmissionResult<T>? received;
    return PreparedCommit<R>(
      id: id,
      label: label,
      check: check,
      resources: resources,
      replay: replay,
      dispose: dispose,
      send: () async {
        final result = await send();
        received = result;
        return map(result);
      },
      integrate: (_) async {
        if (received case final result?) await integrate?.call(result);
      },
    );
  }
}

extension SubmissionResponseMapping<T> on SubmissionResult<T> {
  SubmissionResult<R> mapResponse<R>(R Function(T) map) => switch (this) {
    SubmissionConfirmed(:final value) => SubmissionResult.confirmed(map(value)),
    SubmissionRejected(:final message, :final cause, :final response) =>
      SubmissionResult.rejected(
        message: message,
        cause: cause,
        response: response == null ? null : map(response),
      ),
    SubmissionNotSubmitted(:final message, :final cause) =>
      SubmissionResult.notSubmitted(message: message, cause: cause),
    SubmissionUndelivered(:final message, :final cause) =>
      SubmissionResult.undelivered(message: message, cause: cause),
    SubmissionUncertain(
      :final message,
      :final cause,
      :final stackTrace,
      :final unanswerable,
    ) =>
      SubmissionResult.uncertain(
        message: message,
        cause: cause,
        stackTrace: stackTrace,
        unanswerable: unanswerable,
      ),
  };
}
