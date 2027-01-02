import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_issues.freezed.dart";
part "resource_issues.g.dart";

/// One semantic cause can explain both the working draft and a saved candidate.
@freezed
abstract class ResourceIssue with _$ResourceIssue {
  const factory ResourceIssue({
    required PortablePresentationDiagnostic diagnostic,
    @Default(false) bool current,
    @Default(false) bool saved,
    @Default(false) bool blocksPublication,
    @Default(false) bool outdated,
  }) = _ResourceIssue;
  const ResourceIssue._();

  Object get identity => diagnostic.id ?? diagnostic;

  /// This one, knowing what a creator calls the field it is about.
  ResourceIssue _namingFieldIn(AuthoringDocument document) {
    final at = primary;
    final record = at == null ? null : document.resource(at.resource);
    if (at == null || record == null) return this;
    final field = document.catalog.fieldInWords(record, at.path).nullIfEmpty;
    return copyWith(diagnostic: diagnostic.copyWith(field: field));
  }

  skir.ValueLocation? get primary => locations.firstOrNull;
  List<skir.ValueLocation> get locations => diagnostic.targets
      .whereType<PortableValueDiagnosticTarget>()
      .map((target) => target.location)
      .toList();
  String get provenance {
    if (!saved) return "Local draft. Does not block saved publication";
    final origin = blocksPublication
        ? "Saved content. Blocks publication"
        : "Saved content";
    if (current) return "$origin. Also present in current draft";
    return outdated
        ? "$origin. Previous state, checking again"
        : "$origin. Changed locally or awaiting evaluation";
  }
}

/// Combines local structural and portable rule feedback with saved publication
/// findings. Evidence determines whether a saved finding also applies to the
/// working draft; severity alone never makes a local issue block publication.
/// Reloading retains saved provenance without claiming it describes new edits.
@freezed
abstract class ResourceIssues with _$ResourceIssues {
  const factory ResourceIssues({
    @Default([]) List<ResourceIssue> findings,
    @Default(false) bool checking,
    @Default(false) bool unavailable,
  }) = _ResourceIssues;
  const ResourceIssues._();

  factory ResourceIssues.evaluate({
    required AuthoringDocument document,
    RealmPublicationView? publication,
    bool reloading = false,
  }) {
    final findings = <ResourceIssue>[];
    void add(ResourceIssue issue) {
      final index = findings.indexWhere(
        (existing) =>
            (issue.diagnostic.id != null &&
                existing.diagnostic.id == issue.diagnostic.id) ||
            ((existing.saved != issue.saved ||
                    (!existing.saved && !issue.saved)) &&
                existing.diagnostic.code == issue.diagnostic.code &&
                (existing.diagnostic.message == issue.diagnostic.message ||
                    (issue.current &&
                        !issue.saved &&
                        issue.diagnostic.origin ==
                            _publicationDiagnosticOrigin)) &&
                existing.diagnostic.severity == issue.diagnostic.severity &&
                const DeepCollectionEquality().equals(
                  existing.diagnostic.targets,
                  issue.diagnostic.targets,
                ) &&
                existing.diagnostic.origin == issue.diagnostic.origin),
      );
      if (index < 0) {
        findings.add(issue);
        return;
      }
      final previous = findings[index];
      findings[index] = previous.copyWith(
        diagnostic: issue.current
            ? issue.diagnostic.copyWith(
                id: previous.diagnostic.id ?? issue.diagnostic.id,
                origin: issue.diagnostic.origin ?? previous.diagnostic.origin,
              )
            : previous.diagnostic,
        current: previous.current || issue.current,
        saved: previous.saved || issue.saved,
        blocksPublication:
            previous.blocksPublication || issue.blocksPublication,
        outdated: previous.outdated || issue.outdated,
      );
    }

    if (publication != null) {
      for (final issue in publication.projectSavedIssues(document)) {
        add(issue);
      }
    }
    for (final entry in document.entries.values) {
      final id = entry.id;
      final record = entry.content;
      void local(String code, String message, skir.ValuePath path) => add(
        ResourceIssue(
          current: true,
          diagnostic: PortablePresentationDiagnostic(
            origin: _publicationDiagnosticOrigin,
            code: code,
            message: message,
            severity: skir.DiagnosticSeverity.error,
            targets: [
              PortableDiagnosticTarget.value(
                skir.ValueLocation(resource: id, path: path),
              ),
            ],
          ),
        ),
      );
      switch (document.catalog.completeUse(record.configuration)) {
        case final value?:
          if (!document.catalog.isReadyApplication(value)) {
            local(
              "unresolved_type",
              "The extension this came from is not installed, so it cannot be used.",
              skir.ValuePath(segments: const []),
            );
            break;
          }
          final inspected = document.catalog.inspectPortableValue(
            skir.TypeUse.wrapNamed(value),
            skir.DataValue.createNamed(
              actualType: value,
              payload: skir.DataValue.createRecord(fields: record.fields),
            ),
          );
          for (final path in inspected.unfinished) {
            local("unfinished_value", "Fill this in before you publish.", path);
          }
          for (final problem in inspected.structuralProblems) {
            local(
              problem.code,
              structuralProblemWords(problem.code),
              problem.path,
            );
          }
        case null when !document.catalog.isFullyChosen(record.configuration):
          local(
            "pending_type",
            "Choose what this works with before you publish.",
            skir.ValuePath(segments: const []),
          );
        case null:
        // Every chosen argument is there and the rest are derived: the type
        // is the resource's bound type, which this panel does not resolve, so
        // there is nothing it can inspect.
      }
      for (final check in AuthoredRuleProjection.evaluate(
        draft: document,
        catalog: document.catalog,
        resource: id,
        budget: skir.EvaluationBudget(
          maxSteps: 10000,
          maxCollectionItems: 10000,
        ),
      ).checks) {
        for (final diagnostic in checkIssues(check.outcome, check.findings)) {
          add(
            ResourceIssue(
              diagnostic: diagnostic.asPresentation(fallback: check.subject),
              current: true,
            ),
          );
        }
      }
    }
    for (final finding in document.initializationFindings) {
      if (!finding.evidence.appliesTo(document)) {
        continue;
      }
      add(
        ResourceIssue(
          current: true,
          diagnostic: PortablePresentationDiagnostic(
            code: finding.diagnostic.code,
            message: finding.diagnostic.message,
            severity: skir.DiagnosticSeverity.warning,
            targets: [PortableDiagnosticTarget.value(finding.location)],
          ),
        ),
      );
    }
    return ResourceIssues(
      findings: [for (final issue in findings) issue._namingFieldIn(document)],
      checking:
          reloading ||
          publication is CheckingRealmPublication ||
          publication is RequestActiveRealmPublication,
      unavailable:
          publication is UnansweredRealmPublication ||
          publication is UnavailableRealmPublication,
    );
  }

  /// The findings located on [resource], in the draft or saved.
  List<ResourceIssue> about(skir.ResourceId resource) => findings
      .where(
        (finding) => finding.locations.any((at) => at.resource == resource),
      )
      .toList();

  /// Only what is about [resources], for who shows nothing else.
  ResourceIssues within(Iterable<skir.ResourceId> resources) => copyWith(
    findings: findings
        .where(
          (finding) =>
              finding.locations.any((at) => resources.contains(at.resource)),
        )
        .toList(),
  );

  List<ResourceIssue> currentFor(skir.ResourceId resource) => findings
      .where(
        (finding) =>
            finding.current &&
            finding.locations.any((at) => at.resource == resource),
      )
      .toList();
}

/// Diagnostics one check shows: its findings plus a failed outcome's
/// diagnostics. Saved and local checks both pass through here, so equal
/// findings merge. A check that needs input or is incomplete shows nothing.
Iterable<skir.Diagnostic> checkIssues(
  skir.CheckOutcome outcome,
  Iterable<skir.Diagnostic> findings,
) => [
  ...findings,
  if (outcome case skir.CheckOutcome_failedWrapper(:final value)) ...value,
];

extension DiagnosticEvidenceApplicability on skir.DiagnosticEvidence {
  bool appliesTo(AuthoringDocument working) =>
      catalog == working.generation && working.facts.holds(evidence);
}

extension PublicationIssueProjection on RealmPublicationView {
  Iterable<ResourceIssue> projectSavedIssues(
    AuthoringDocument? document,
  ) sync* {
    final status = review;
    final retained =
        this is CheckingRealmPublication ||
        this is UnansweredRealmPublication ||
        this is UnavailableRealmPublication ||
        this is RequestActiveRealmPublication ||
        this is UncertainRealmPublication;
    final reviewedDocument = retained ? null : document;
    final findings = switch (status) {
      skir.PublicationStatus_checkingWrapper(:final value) => value.findings,
      skir.PublicationStatus_unavailableWrapper(:final value) => value.findings,
      _ => const <skir.FindingSet>[],
    };
    for (final set in findings) {
      for (final diagnostic in checkIssues(set.outcome, set.findings)) {
        yield ResourceIssue(
          diagnostic: diagnostic.asPresentation(
            fallback: set.ticket.instance.location,
          ),
          saved: true,
          outdated: set.status == skir.FindingStatus.outdated,
          current:
              document != null &&
              set.status == skir.FindingStatus.current &&
              set.ticket.catalog == document.generation &&
              document.facts.holds(set.evidence),
        );
      }
    }
    final notices = switch (status) {
      skir.PublicationStatus_emptyWrapper(:final value) => value.notices,
      skir.PublicationStatus_currentWrapper(:final value) => value.notices,
      skir.PublicationStatus_readyWrapper(:final value) => value.notices,
      skir.PublicationStatus_blockedWrapper(:final value) => value.notices,
      skir.PublicationStatus_publishingWrapper(:final value) =>
        value.next.notices,
      _ => const <skir.PublicationNotice>[],
    };
    for (final notice in notices) {
      switch (notice) {
        case skir.PublicationNotice_informationWrapper(:final value):
          yield value.asResourceIssue(
            skir.DiagnosticSeverity.information,
            reviewedDocument,
            outdated: retained,
          );
        case skir.PublicationNotice_warningWrapper(:final value):
          yield value.asResourceIssue(
            skir.DiagnosticSeverity.warning,
            reviewedDocument,
            outdated: retained,
          );
        default:
          break;
      }
    }
    final blockers = switch (status) {
      skir.PublicationStatus_blockedWrapper(:final value) => [
        value.blockers.first,
        ...value.blockers.additional,
      ],
      skir.PublicationStatus_publishingWrapper(:final value) =>
        value.next.blockers,
      _ => const <skir.PublicationBlocker>[],
    };
    for (final blocker in blockers) {
      yield blocker.details.asResourceIssue(
        skir.DiagnosticSeverity.error,
        reviewedDocument,
        outdated: retained,
        blocksPublication: true,
      );
    }
  }
}

extension PublicationDiagnosticProjection on skir.PublicationDiagnosticDetails {
  ResourceIssue asResourceIssue(
    skir.DiagnosticSeverity severity,
    AuthoringDocument? document, {
    bool blocksPublication = false,
    bool outdated = false,
  }) => ResourceIssue(
    diagnostic: PortablePresentationDiagnostic(
      id: id,
      origin: origin,
      code: code,
      message: message,
      severity: severity,
      targets: [
        if (primary != null) PortableDiagnosticTarget.value(primary!),
        ...related.map(PortableDiagnosticTarget.value),
      ],
    ),
    saved: true,
    current: document != null && evidence?.appliesTo(document) == true,
    blocksPublication: blocksPublication,
    outdated: outdated,
  );
}

extension CheckedDiagnosticProjection on skir.Diagnostic {
  PortablePresentationDiagnostic asPresentation({
    skir.ValueLocation? fallback,
  }) => PortablePresentationDiagnostic(
    id: id,
    origin: origin,
    code: code,
    message: message,
    severity: severity,
    targets: [
      if (primary ?? fallback case final at?)
        PortableDiagnosticTarget.value(at),
      ...related.map(PortableDiagnosticTarget.value),
    ],
  );
}

@riverpod
AsyncValue<ResourceIssues> resourceIssues(Ref ref, AuthoringScope scope) {
  final source = ref.watch(workingAuthoringDocumentProvider(scope));
  if (source.mapUnready<ResourceIssues>() case final pending?) return pending;
  final publication = ref.watch(
    realmPublicationProvider(scope.organizationId, scope.realmId),
  );
  return AsyncData(
    ResourceIssues.evaluate(
      document: source.requireValue,
      publication:
          publication.value ??
          (publication.hasError
              ? const RealmPublicationView.unavailable()
              : const RealmPublicationView.checking()),
      reloading: source.isLoading || publication.isLoading,
    ),
  );
}

/// What is wrong in a realm by the resource that it is about. Stays equal while
/// nothing about that changes, so an edit leaves alone what shows it.
@freezed
abstract class RealmProblems with _$RealmProblems {
  const factory RealmProblems([
    @Default(<skir.ResourceId, List<PortablePresentationDiagnostic>>{})
    Map<skir.ResourceId, List<PortablePresentationDiagnostic>> of,
  ]) = _RealmProblems;
}

@riverpod
RealmProblems realmProblems(Ref ref, AuthoringScope scope) {
  final issues = ref.watch(resourceIssuesProvider(scope)).value;
  final found = <skir.ResourceId, List<PortablePresentationDiagnostic>>{};
  for (final issue in issues?.findings ?? const <ResourceIssue>[]) {
    if (issue.primary case final at?) {
      (found[at.resource] ??= []).add(issue.diagnostic);
    }
  }
  return RealmProblems(found);
}

// Matches the server's intrinsic publication findings, separate from configured rules.
final _publicationDiagnosticOrigin = skir.RuleOrigin(
  owner: skir.TypeDefinitionId(
    typeId: skir.TypeId.createQualified(
      namespace: "typewriter",
      name: "publication",
    ),
    revision: 1,
  ),
  ordinal: 0,
);

/// What a value that does not fit its field means for a person, and what to do.
String structuralProblemWords(String code) => switch (code) {
  "duplicate_item_id" =>
    "Two rows here became the same one. Remove one of them.",
  "unavailable_type" ||
  "unknown_type" ||
  "unreadable_actual_type" ||
  "unknown_representation" =>
    "This comes from an extension that is not installed. Install it again, or "
        "choose something else.",
  "unknown_field" =>
    "This was here for another version of the extension and is not used now.",
  "value_depth_limit" => "This is nested too deep. Take a layer out.",
  _ => "What is filled in here does not fit this field. Fill it in again.",
};
