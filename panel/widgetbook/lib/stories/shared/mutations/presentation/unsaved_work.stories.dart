import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

final _driver = WorkDriverId(domain: "members", scope: "acme");

WorkEntryState _draft(
  String label, {
  bool saving = false,
  bool needsAttention = false,
  bool needsInput = false,
}) => WorkEntryState(
  id: WorkEntryId(driver: _driver, identity: label),
  label: label,
  phase: switch ((saving, needsAttention, needsInput)) {
    (true, _, _) => "Saving",
    (_, true, _) => "The server refused the change",
    (_, _, true) => "Choose a role first",
    _ => "Unsaved",
  },
  hasWork: true,
  canSave: !saving,
  canDiscard: !saving,
  canRetry: needsAttention,
  saving: saving,
  needsAttention: needsAttention,
  needsInput: needsInput,
  details: [
    if (needsAttention)
      const WorkFact(label: "Answer", value: "403: Only an owner can do this"),
  ],
);

LocalWorkSubmissionState _submission(
  String label,
  LocalWorkSubmissionPhase phase,
) => LocalWorkSubmissionState(id: label, label: label, phase: phase);

/// The work of a person outside a realm, by what is the matter with it.
final _work = <String, LocalWorkState>{
  "Everything saved": const LocalWorkState(),
  "Saving": LocalWorkState(
    submissions: [
      _submission(
        "Generate join code",
        const LocalWorkSubmissionPhase.active(),
      ),
    ],
  ),
  "Drafts left open": LocalWorkState(
    entries: {
      for (final entry in [_draft("Roles of Grace"), _draft("Service name")])
        entry.id: entry,
    },
  ),
  "Needs input": LocalWorkState(
    entries: {
      for (final entry in [_draft("Approve request", needsInput: true)])
        entry.id: entry,
    },
  ),
  "Refused": LocalWorkState(
    entries: {
      for (final entry in [_draft("Roles of Grace", needsAttention: true)])
        entry.id: entry,
    },
    submissions: [
      _submission(
        "Remove member Grace",
        const LocalWorkSubmissionPhase.settled(
          LocalWorkKnownOutcome.rejected("Grace owns this organization"),
          LocalWorkIntegration.applied(),
        ),
      ),
    ],
  ),
  "No answer": LocalWorkState(
    submissions: [
      _submission(
        "Generate join code",
        const LocalWorkSubmissionPhase.uncertain(
          "No answer in time",
          SubmissionReplay.identicalRequest,
        ),
      ),
    ],
  ),
};

/// Work outside a realm that is not saved, such as the roles of a member. The
/// bar shows it only while there is any: choose what is the matter and watch it
/// come and go.
@widgetbook.UseCase(
  name: "Unsaved work",
  type: UnsavedWorkButton,
  path: "Around every page/App bar",
)
Widget unsavedWorkUseCase(BuildContext context) {
  final shown = context.knobs.object.dropdown(
    label: "Work",
    options: _work.keys.toList(),
    initialOption: "Refused",
  );
  final details = context.knobs.boolean(label: "Details open");
  final open = context.knobs.startsOpen([
    Press.first<UnsavedWorkButton>(),
    if (details && shown == "Refused") Press.on("Details"),
  ]);
  return Story(
    // With everything saved there is no button to press.
    presses: switch (shown) {
      "Everything saved" || "Saving" => const [],
      _ => open,
    },
    [signedIn(ada, organization: acme)],
    at: PanelLocation.component(
      ProviderScope(
        key: ValueKey(shown),
        overrides: [
          localWorkProvider.overrideWithBuild((_, _) => _work[shown]!),
        ],
        child: const Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox(height: 40, child: UnsavedWorkButton()),
          ),
        ),
      ),
    ),
  );
}
