import "package:typewriter_panel/typewriter_panel.dart";

part "prepared_commit.freezed.dart";

/// One real persistence boundary, prepared before the shared owner sends it.
///
/// Capture request data and destination immutably. All attempts reuse that
/// input. [resources] defines the reservation boundary. [integrate] updates
/// local owners after a known delivery result and must never resend the
/// mutation. Known results include local failure before submission; uncertain
/// results are withheld from integration by [MutationSubmission]. [dispose] releases
/// dependencies retained for deferred work.
@freezed
abstract class PreparedCommit<T> with _$PreparedCommit<T> {
  const factory PreparedCommit({
    required Object id,
    required String label,
    required Future<SubmissionResult<T>> Function() send,

    /// How a person finds out whether it landed, for when no answer comes.
    String? check,
    Future<void> Function(SubmissionResult<T>)? integrate,
    void Function()? dispose,
    @Default({}) Set<Object> resources,
    @Default(SubmissionReplay.unsupported) SubmissionReplay replay,
  }) = _PreparedCommit<T>;
}
