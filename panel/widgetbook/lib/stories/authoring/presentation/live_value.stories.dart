import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The mood of the chosen player, which the inspector of a message reads from
/// the running game. The button below follows that player, and opens what they
/// select there.
@widgetbook.UseCase(
  name: "Value from the game",
  type: EngineLiveViews,
  path: "Inspector/Layout and text",
)
Widget liveValueUseCase(BuildContext context) {
  final message = _message();
  return Story(
    [
      signedIn(ada, organization: acme),
      realmServing(message.draft.toDocument()),
      playersOnline(const ["Steve"]),
      ...context.knobs.traits("The game", {
        "Knows the value": [
          remembersPlayer("Steve"),
          liveValues(_mood, [
            {
              "player": _steve.toProtagonistValue(),
              "word": skir.DataValue.wrapStringValue("Cheerful"),
            },
          ]),
        ],
        "Has no value": [remembersPlayer("Steve"), liveValues(_mood, const [])],
        "Still answering": [remembersPlayer("Steve")],
        "Cannot be reached": [
          remembersPlayer("Steve"),
          liveValuesUnreadable(_mood, "The survival server is away"),
        ],
        "No player chosen": const [],
      }),
    ],
    at: PanelLocation.component(
      SizedBox(
        width: 420,
        child: RealmEditingScene(
          builder: (context, workspace, _) => Column(
            spacing: context.spacing.space4,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              XRayCard(scope: storyRealmScope),
              _LiveMessage(
                resource: message.resource,
                document: workspace.document,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The inspector of [resource], which reads the game of the story Realm for
/// the player chosen in it.
class _LiveMessage extends HookConsumerWidget {
  const _LiveMessage({required this.resource, required this.document});

  final skir.ResourceId resource;
  final AuthoringDocument document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ref.watch(chosenTargetProvider(storyRealmScope));
    final host = useMemoized(() {
      final selected = document.catalog.selectPresentation(
        document.resource(resource)!.configuration,
        skir.PresentationRole.inspector,
      ) as SelectedEditorPresentation;
      return AuthoredPresentationHost(
        resource: resource,
        source: document,
        material: selected.material,
        role: selected.resolvedRole,
        budget: skir.EvaluationBudget(maxSteps: 100, maxCollectionItems: 100),
        capabilities: PortablePresentationCapabilities(
          live: EngineLiveViews(storyRealmScope),
        ),
      );
    });
    useEffect(() => host.dispose, [host]);
    return PortablePresentationRenderer(
      host: host,
      hostContext: HostContext(
        targetProtagonist: target?.session.protagonist,
        targetName: target?.name,
      ),
    );
  }
}

final _mood = testTypeId("Mood");
final _steve = skir.PrincipalId(kind: "minecraft", id: "steve");

/// A message whose inspector shows the mood of the chosen player and leaves
/// what it shows meanwhile to the panel.
AuthoredDraft _message() {
  final player = skir.ExpressionBindingId(value: "context:host.target");
  final mood = skir.ExpressionBindingId(value: "live.mood");
  final picked = skir.ExpressionBindingId(value: "live.picked");
  final protagonist = skir.TypeTemplate.createNamed(
    definition: EnginePrincipalValue.protagonistType.definition,
    arguments: const [],
  );
  return AuthoredDraft.titled(
    title: "Welcome message",
    inspectorLayout: presentationColumn(
      "mood",
      [
        presentationText("mood.label", textLiteral("Mood of the player")),
        presentationNode(
          "mood.value",
          skir.PresentationElement.createLive(
            type: _mood,
            keys: [
              skir.LiveKeyExpression(
                name: "player",
                value: inputExpression(player),
              ),
            ],
            cardinality: skir.LiveCardinality.one,
            valueBinding: declareBinding(
              mood,
              skir.TypeTemplate.createNamed(
                definition: _mood,
                arguments: const [],
              ),
            ),
            present: presentationText(
              "mood.present",
              inputExpression(mood, field: "word"),
            ),
            absent: presentationText("mood.absent", textLiteral("No mood yet")),
            loading: null,
            reasonBinding: declareNamedBinding("live.reason", textTemplate),
            unavailable: null,
          ),
        ),
        presentationText("picks.label", textLiteral("Opens what they select")),
        presentationNode(
          "picks",
          skir.PresentationElement.createPicks(
            handlers: [
              skir.PickHandler(
                event: PlayerFollow.picked,
                eventBinding: declareBinding(
                  picked,
                  skir.TypeTemplate.createNamed(
                    definition: PlayerFollow.picked,
                    arguments: const [],
                  ),
                ),
                reaction: skir.PickReaction.createNavigate(
                  resource: inputExpression(picked, field: "resource"),
                  mode: skir.ResourceNavigationMode.open,
                ),
              ),
            ],
          ),
        ),
      ],
      layout: skir.AxisChildrenLayout(
        joined: false,
        clipOverflow: false,
        spacing: 4,
        mainAxisAlignment: skir.MainAxisAlignment.start,
        crossAxisAlignment: skir.CrossAxisAlignment.start,
      ),
    ),
    contextInputs: [
      skir.PresentationContextInput(
        binding: declareBinding(player, protagonist),
        source: skir.PresentationContextSource.wrapHost(
          skir.HostContextInput.targetProtagonist,
        ),
      ),
    ],
    types: [
      ...compiledSdkControlCatalog.types,
      declaredRecord(
        _mood,
        fields: {"player": protagonist, "word": skir.ScalarKind.text},
      ),
      declaredRecord(
        PlayerFollow.picked,
        fields: {"resource": skir.ScalarKind.text},
      ),
    ],
  );
}
