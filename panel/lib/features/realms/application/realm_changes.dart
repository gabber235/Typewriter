import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_changes.freezed.dart";
part "realm_changes.g.dart";

/// Resource findings share one projection; work retains its own lifecycle.
@freezed
sealed class RealmChangesIssue with _$RealmChangesIssue {
  const factory RealmChangesIssue.finding(ResourceIssue finding) =
      RealmChangesFinding;
  const factory RealmChangesIssue.work(WorkEntryState entry) =
      RealmChangesWorkIssue;
  const factory RealmChangesIssue.submission(
    LocalWorkSubmissionState submission,
  ) = RealmChangesSubmissionIssue;
  const RealmChangesIssue._();
  Object get identity => switch (this) {
    RealmChangesFinding(:final finding) => finding.identity,
    RealmChangesWorkIssue(:final entry) => ("work", entry.id),
    RealmChangesSubmissionIssue(:final submission) => (
      "submission",
      submission.id,
    ),
  };
  String get message => switch (this) {
    RealmChangesFinding(:final finding) => finding.diagnostic.toldAway,
    RealmChangesWorkIssue(:final entry) => entry.phase,
    RealmChangesSubmissionIssue(:final submission) =>
      submission.message ?? "Publication outcome is unknown",
  };
  skir.DiagnosticSeverity get severity => switch (this) {
    RealmChangesFinding(:final finding) => finding.diagnostic.severity,
    _ => skir.DiagnosticSeverity.error,
  };
  skir.ValueLocation? get primary => switch (this) {
    RealmChangesFinding(:final finding) => finding.primary,
    _ => null,
  };
  List<skir.ValueLocation> get related => switch (this) {
    RealmChangesFinding(:final finding) => finding.locations.skip(1).toList(),
    _ => [],
  };
  String get provenance => switch (this) {
    RealmChangesFinding(:final finding) => finding.provenance,
    RealmChangesWorkIssue() => "Local work. Does not block saved publication",
    RealmChangesSubmissionIssue() => "Request activity",
  };
}

@freezed
abstract class RealmChangesState with _$RealmChangesState {
  const factory RealmChangesState({
    required RealmPublicationView publication,
    @Default([]) List<RealmChangesIssue> issues,
    @Default([]) List<skir.PublicationChange> changes,
    @Default([]) List<skir.CompilationRoot> pendingRoots,
    @Default([]) List<WorkEntryState> localWork,
    @Default([]) List<LocalWorkSubmissionState> submissions,
  }) = _RealmChangesState;
}

/// What happened to a resource since the players last got it.
enum ReviewedKind {
  added,
  changed,
  removed,

  /// Changed too, but it cannot go out before something is fixed.
  waiting,

  /// It only has findings.
  same,
}

/// Everything a review says about one resource.
@freezed
abstract class ReviewedResource with _$ReviewedResource {
  const factory ReviewedResource({
    required skir.ResourceId id,
    @Default(ReviewedKind.same) ReviewedKind kind,

    /// How the players have it. Null for something they do not have yet.
    skir.PublishedRoot? published,
    @Default([]) List<RealmChangesFinding> findings,
  }) = _ReviewedResource;
}

extension ReviewedResources on RealmChangesState {
  /// What is reviewed by resource, so each shows once however much there is to
  /// say about it. Findings stand in the order of their severity.
  List<ReviewedResource> get resources {
    final found = <skir.ResourceId, ReviewedResource>{};
    void add(
      skir.ResourceId id, {
      ReviewedKind? kind,
      skir.PublishedRoot? published,
      RealmChangesFinding? finding,
    }) => found.update(
      id,
      (known) => known.copyWith(
        kind: kind ?? known.kind,
        published: published ?? known.published,
        findings: [...known.findings, ?finding],
      ),
      ifAbsent: () => ReviewedResource(
        id: id,
        kind: kind ?? ReviewedKind.same,
        published: published,
        findings: [?finding],
      ),
    );
    for (final issue in issues.whereType<RealmChangesFinding>()) {
      if (issue.primary case final at?) add(at.resource, finding: issue);
    }
    for (final change in changes) {
      switch (change) {
        case skir.PublicationChange_rootAddedWrapper(:final value):
          add(value.resource, kind: ReviewedKind.added);
        case skir.PublicationChange_rootUpdatedWrapper(:final value):
          add(
            value.root.resource,
            kind: ReviewedKind.changed,
            published: value,
          );
        case skir.PublicationChange_rootRemovedWrapper(:final value):
          add(
            value.root.resource,
            kind: ReviewedKind.removed,
            published: value,
          );
        default:
      }
    }
    for (final root in pendingRoots) {
      add(root.resource, kind: ReviewedKind.waiting);
    }
    return found.values.toList();
  }
}

bool realmOwnsWork(AuthoringScope scope, WorkDriverId driver) =>
    driver.scope == scope ||
    (driver.scope is EditorResourceKey &&
        (driver.scope as EditorResourceKey).scope == scope);

bool realmOwnsReservation(AuthoringScope scope, Object resource) =>
    switch (resource) {
      WorkDriverId() => realmOwnsWork(scope, resource),
      EditorResourceKey() => resource.scope == scope,
      (
        final skir.RecordId organization,
        final skir.RecordId realm,
        skir.ResourceId _,
      ) =>
        organization == scope.organizationId && realm == scope.realmId,
      _ => false,
    };

/// Projects saved issues from publication and local activity from its owners.
@riverpod
RealmChangesState realmChanges(Ref ref, AuthoringScope scope) {
  final publication =
      ref
          .watch(realmPublicationProvider(scope.organizationId, scope.realmId))
          .value ??
      const RealmPublicationView.checking();
  final projected = ref.watch(resourceIssuesProvider(scope));
  final work = ref.watch(localWorkProvider);
  final local = work.entries.values
      .where(
        (entry) =>
            entry.id.driver.domain != "publication" &&
            realmOwnsWork(scope, entry.id.driver),
      )
      .toList();
  final submissions = work.submissions
      .where(
        (submission) => submission.resources.any(
          (resource) => realmOwnsReservation(scope, resource),
        ),
      )
      .toList();
  final issues = <Object, RealmChangesIssue>{};
  void add(RealmChangesIssue issue) => issues[issue.identity] = issue;
  final semantic =
      projected.value?.findings ??
      publication.projectSavedIssues(null).toList();
  for (final finding in semantic) {
    add(RealmChangesIssue.finding(finding));
  }
  final review = publication.review;
  for (final entry in local.where(
    (entry) => entry.needsAttention || entry.needsInput,
  )) {
    add(RealmChangesIssue.work(entry));
  }
  for (final submission in work.submissionsNeedingCare.where(
    submissions.contains,
  )) {
    add(RealmChangesIssue.submission(submission));
  }
  final changes = switch (review) {
    skir.PublicationStatus_readyWrapper(:final value) => [
      value.changes.first,
      ...value.changes.additional,
    ],
    skir.PublicationStatus_blockedWrapper(:final value) =>
      value.confirmedChanges.toList(),
    skir.PublicationStatus_publishingWrapper(:final value) =>
      value.next.confirmedChanges.toList(),
    _ => const <skir.PublicationChange>[],
  };
  final pending = switch (review) {
    skir.PublicationStatus_blockedWrapper(:final value) =>
      value.pendingRoots.toList(),
    skir.PublicationStatus_publishingWrapper(:final value) =>
      value.next.pendingRoots.toList(),
    _ => const <skir.CompilationRoot>[],
  };
  final sorted = issues.values.toList()
    ..sort((a, b) => b.severity.kind.index.compareTo(a.severity.kind.index));
  return RealmChangesState(
    publication: publication,
    issues: sorted,
    changes: changes,
    pendingRoots: pending,
    localWork: local,
    submissions: submissions,
  );
}

/// Reveals the editor for the issue location.
@riverpod
Future<bool> openRealmChangesLocation(
  Ref ref,
  AuthoringScope scope,
  skir.ValueLocation location,
) async {
  // The inbox closes before navigation completes, so the operation owns its
  // lifetime until resource selection and the field reveal have been requested.
  final retention = ref.keepAlive();
  try {
    return await ref
        .read(realmSurfaceNavigationProvider)
        .reveal(scope, location);
  } finally {
    retention.close();
  }
}
