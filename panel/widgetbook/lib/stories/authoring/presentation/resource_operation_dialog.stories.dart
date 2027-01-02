import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// The dialogs an action on a resource opens before it runs, here Copy to in the
/// inspector of the selected entry. The Realm asks what it still needs to
/// know, or says why it cannot do it. An action can also ask to be read first.
/// Deleting tells what goes along, where a long list ends with how many more
/// there are.
@widgetbook.UseCase(
  name: "What an action asks first",
  type: ResourceOperationSurface,
  path: "Inspector/Actions",
)
Widget resourceOperationDialogUseCase(BuildContext context) {
  final answer = context.knobs.object.dropdown(
    label: "The action",
    options: const [
      "Asks a question",
      "Has to be read",
      "Is refused",
      "Deletes more along",
    ],
    initialOption: "Asks a question",
  );
  if (answer == "Deletes more along") return _deleting;
  final copyTo = RealmOperation(
    "CopyTo",
    label: "Copy to",
    group: skir.OperationGroup.organize,
    consequence: answer == "Has to be read"
        ? const RealmConsequence.forGood(
            outcome: "Village evening gets a second gatekeeper.",
            readFirst:
                "Players who already spoke to the first one meet the copy as "
                "somebody new. Their answers stay with the first one.",
          )
        : null,
    effect: (_) {},
  );
  return Story(
    [
      signedIn(ada, organization: acme),
      realmServing(compiledEntryGraphDocument(operations: [copyTo])),
      operations([copyTo]),
      selected([
        AuthoringResourceIdentifier.inScope(
          storyRealmScope,
          compiledEntryFirstId,
        ),
      ]),
      if (answer != "Has to be read")
        _AnswersActions(refuses: answer == "Is refused"),
    ],
    // A narrow window keeps the inspector in a sheet that a person pulls up.
    presses: [
      if (StoryWindow.of(context) == StoryWindow.desktop) ...[
        Press.on(InspectorOperations.moreLabel),
        Press.on("Copy to"),
      ],
    ],
    at: realmSurface(compiledEntryPageId),
  );
}

/// Asks before an entry goes that others need, a little and a lot.
final _deleting = Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 1000,
      groups: [
        StoryGroup("Little goes along, and a lot", [
          for (final (links, formulas, uses) in const [(3, 1, 0), (14, 0, 2)])
            SizedBox(
              width: 440,
              child: ConsequenceDialog(
                label: "Delete",
                about: const ["Smith"],
                destructive: true,
                consequence: const ActionConsequence(skir.Recovery.undo),
                details: DeletionLossesList(
                  losses: DeletionLosses(
                    links: [
                      for (var index = 1; index <= links; index++)
                        "Link from Guard $index to Smith",
                    ],
                    formulas: [
                      for (var index = 1; index <= formulas; index++)
                        "Link from Pay $index to Thanks, with a condition",
                    ],
                    uses: [
                      for (var index = 1; index <= uses; index++)
                        "Gate $index has to fill in Width",
                    ],
                  ),
                ),
              ),
            ),
        ]),
      ],
    ),
  ),
);

/// The Realm asks which page a prepared action is about, or refuses it.
final class _AnswersActions extends Trait {
  const _AnswersActions({required this.refuses});

  final bool refuses;

  @override
  Slot get slot => const Slot("prepared actions");

  @override
  String get description => "answersActions(refuses: $refuses)";

  @override
  void applyTo(WorldBuilder world) => world.onStart(
    (started) =>
        started.requireRealm.answerPrepareAction = (request) async => refuses
        ? skir.AuthoringActionResult.createPermissionDeniedError(
            diagnostics: const [],
          )
        : skir.AuthoringActionResult.createNeedsInput(
            invocationId: request.invocation.invocationId,
            inputRevision: request.inputRevision,
            normalizedInput: null,
            problems: const [],
            choices: [
              skir.PreparationChoice.createSource(
                choiceId: skir.PreparationChoiceId(value: "page"),
                label: "Page to copy the entry to",
                candidates: [
                  for (final (name, page) in [
                    ("Arrival", compiledEntryPageId),
                    ("Village evening", compiledEntryDestinationId),
                  ])
                    skir.PreparationSourceOption(
                      label: name,
                      occurrence: _membership(started, page),
                    ),
                ],
              ),
            ],
          ),
  );

  static skir.LinkOccurrence _membership(World world, skir.ResourceId page) {
    final document = world.requireRealm.document;
    final path = editorRootPath.field("page");
    return skir.LinkOccurrence(
      id: skir.LinkOccurrenceId(
        endpoint: document.catalog
            .endpointBindingsAt(
              document.resource(compiledEntryFirstId)!.configuration,
              path,
            )
            .single
            .template
            .endpoint,
        location: skir.ValueLocation(
          resource: compiledEntryFirstId,
          path: path,
        ),
      ),
      source: compiledEntryFirstId,
      target: skir.LinkTarget(resource: page, opposite: null, inlet: null),
    );
  }
}
