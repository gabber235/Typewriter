import "package:typewriter_panel/typewriter_panel.dart";

part "submission_result.freezed.dart";

/// Delivery certainty is independent of the feature's response type.
///
/// Uncertain means execution may have happened. It must never be translated
/// into a rejection merely because the client did not receive a response.
@freezed
sealed class SubmissionResult<T> with _$SubmissionResult<T> {
  const factory SubmissionResult.confirmed(T value) = SubmissionConfirmed<T>;
  const factory SubmissionResult.rejected({
    required String message,
    Object? cause,
    T? response,
  }) = SubmissionRejected<T>;
  const factory SubmissionResult.notSubmitted({
    required String message,
    Object? cause,
  }) = SubmissionNotSubmitted<T>;

  /// Nothing received the request, as when the broker finds no service
  /// listening while that service is away. Sending it again is safe, and the
  /// caller decides whether to retry or show it.
  const factory SubmissionResult.undelivered({
    required String message,
    Object? cause,
  }) = SubmissionUndelivered<T>;

  /// The attempt may have landed. With [unanswerable], the service itself
  /// replied that it no longer knows, so sending the same request again can
  /// never bring an answer and [SubmissionReplay] does not apply.
  const factory SubmissionResult.uncertain({
    required String message,
    required Object cause,
    required StackTrace stackTrace,
    @Default(false) bool unanswerable,
  }) = SubmissionUncertain<T>;
}

/// Declares whether an uncertain attempt may send the same captured request:
/// by the user's Retry, or on its own when the submission was given a
/// redelivery scheduler.
enum SubmissionReplay { unsupported, identicalRequest }
