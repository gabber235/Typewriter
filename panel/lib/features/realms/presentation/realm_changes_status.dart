import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_changes_status.freezed.dart";

/// What the changes of a realm ask of a person, the most pressing first.
@freezed
sealed class RealmChangesStatus with _$RealmChangesStatus {
  /// Everything is saved and published. There is nothing to say.
  const factory RealmChangesStatus.quiet() = QuietRealmChanges;

  /// Work that would be lost.
  const factory RealmChangesStatus.unsaved(int count) = UnsavedRealmChanges;

  /// Problems in saved content.
  const factory RealmChangesStatus.problems(int count) = ProblemRealmChanges;

  /// The realm does not answer, and is asked again until it does.
  const factory RealmChangesStatus.unanswered() = UnansweredRealmChanges;

  /// Publishing itself does not work.
  const factory RealmChangesStatus.stuck() = StuckRealmChanges;
  const factory RealmChangesStatus.publishing() = PublishingRealmChanges;

  /// Changes that can go to the players.
  const factory RealmChangesStatus.ready(int count) = ReadyRealmChanges;
}

extension RealmChangesStatusProjection on RealmChangesState {
  /// Null while the realm still checks, so what was shown before it stays.
  RealmChangesStatus? get status {
    final unsaved = issues.where((issue) => issue is! RealmChangesFinding);
    if (unsaved.isNotEmpty) return RealmChangesStatus.unsaved(unsaved.length);
    return switch (publication) {
      PublishingRealmPublication() || RequestActiveRealmPublication()
          when !_blocking =>
        const RealmChangesStatus.publishing(),
      ReadyRealmPublication() when !_blocking => RealmChangesStatus.ready(
        changes.length,
      ),
      _ when issues.isNotEmpty => RealmChangesStatus.problems(issues.length),
      UnansweredRealmPublication() => const RealmChangesStatus.unanswered(),
      BlockedRealmPublication() ||
      UnavailableRealmPublication() ||
      UncertainRealmPublication() => const RealmChangesStatus.stuck(),
      CheckingRealmPublication() => null,
      _ => const RealmChangesStatus.quiet(),
    };
  }

  bool get _blocking =>
      issues.any((issue) => issue.severity == skir.DiagnosticSeverity.error);
}

/// How a status looks, the same in the bar and in what opens below it.
extension RealmChangesStatusAppearance on RealmChangesStatus {
  String get label => switch (this) {
    QuietRealmChanges() => "Published",
    UnsavedRealmChanges(:final count) => "$count not saved",
    ProblemRealmChanges(:final count) =>
      "$count ${count == 1 ? "problem" : "problems"}",
    UnansweredRealmChanges() => "Checking again…",
    StuckRealmChanges() => "Cannot publish",
    PublishingRealmChanges() => "Publishing",
    ReadyRealmChanges(:final count) =>
      "$count ${count == 1 ? "change" : "changes"}",
  };

  IconData get icon => switch (this) {
    QuietRealmChanges() => Icons.check_rounded,
    UnsavedRealmChanges() => Icons.cloud_off_rounded,
    UnansweredRealmChanges() => Icons.sync_rounded,
    ProblemRealmChanges() || StuckRealmChanges() => Icons.warning_amber_rounded,
    PublishingRealmChanges() ||
    ReadyRealmChanges() => Icons.arrow_upward_rounded,
  };

  Color color(BuildContext context) => switch (this) {
    QuietRealmChanges() => context.colors.success,
    UnsavedRealmChanges() => context.colors.danger,
    UnansweredRealmChanges() => context.colors.contentSecondary,
    ProblemRealmChanges() || StuckRealmChanges() => context.colors.warning,
    PublishingRealmChanges() || ReadyRealmChanges() => context.colors.brand,
  };
}
