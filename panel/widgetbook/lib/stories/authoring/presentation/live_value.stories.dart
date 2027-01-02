import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The inspector of a message that shows how the player chosen at the left feels
/// right now, read from the running game. Its button follows that player, and
/// opens what they select there.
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
      RealmIsOpen(storyRealmScope),
      playersOnline(const ["Steve"]),
      selected([
        AuthoringResourceIdentifier.inScope(storyRealmScope, message.resource),
      ]),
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
        width: 960,
        height: 560,
        child: InspectorScaffold(
          child: Align(
            alignment: AlignmentDirectional.bottomStart,
            child: SizedBox(
              width: 320,
              child: XRayCard(scope: storyRealmScope),
            ),
          ),
        ),
      ),
    ),
  );
}

final _mood = testTypeId("Mood");
final _steve = skir.PrincipalId(kind: "minecraft", id: "steve");

skir.PresentationNode _titled(
  String title,
  String id,
  skir.PresentationElement element,
) =>
    (presentationNode(id, element).toMutable()
          ..header = skir.PresentationHeader(
            binding: null,
            title: skir.PresentationHeaderTitle.wrapText(textLiteral(title)),
            description: null,
            initiallyExpanded: null,
            items: const [],
            headerPadding: null,
            contentPadding: null,
          ))
        .toFrozen();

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
        _titled(
          "How the player feels",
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
        _titled(
          "Open what they select",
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
        spacing: 16,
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
