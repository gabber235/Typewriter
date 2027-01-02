import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// What the Realm answers to a type argument preview.
enum _PreviewOutcome { ready, rejected }

/// How far the person who changes the type argument got.
enum _Step {
  arguments("Before choosing"),
  choosing("Choosing a kind"),
  composing("The kind needs another kind"),
  review("Reviewing the change");

  const _Step(this.label);

  final String label;

  List<Press> get presses => switch (this) {
    arguments => const [],
    choosing => [Press.on("Choose")],
    composing => [
      Press.on("Choose"),
      Press.typing("Reward chain"),
      Press.on("Reward chain<not chosen>"),
    ],
    review => [Press.on("Empty Reward"), Press.on("See what changes")],
  };
}

/// Choosing what kind of value a variable holds, and the review of what that
/// changes elsewhere.
@widgetbook.UseCase(
  name: "Kind of value",
  type: AuthoredTypeArgumentEditor,
  path: "Inspector/Fields",
)
Widget authoredTypeArgumentEditorUseCase(BuildContext context) {
  final step = context.knobs.object.dropdown(
    label: "Step",
    options: _Step.values,
    initialOption: _Step.arguments,
    labelBuilder: (step) => step.label,
  );
  final chosen = context.knobs.boolean(
    label: "First argument chosen",
    initialValue: false,
  );
  return Story(
    const [],
    presses: step.presses,
    at: PanelLocation.component(
      _TypeArgumentEditor(
        twoArguments: context.knobs.boolean(
          label: "Second argument",
          initialValue: false,
        ),
        chosen: chosen || step == _Step.review,
        outcome: step == _Step.review
            ? context.knobs.object.dropdown(
                label: "Realm preview",
                options: _PreviewOutcome.values,
                initialOption: _PreviewOutcome.ready,
                labelBuilder: (outcome) => switch (outcome) {
                  _PreviewOutcome.ready => "Ready",
                  _PreviewOutcome.rejected => "Rejected",
                },
              )
            : _PreviewOutcome.ready,
        enabled: context.knobs.boolean(
          label: "Realm connected",
          initialValue: true,
        ),
        width: 480,
      ),
    ),
  );
}

skir.TypeDefinitionId _definition(String name) => skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(namespace: "typewriter", name: name),
  revision: 1,
);

final _variable = _definition("RewardVariable");
final _reward = _definition("Reward");
final _coins = _definition("CoinReward");
final _items = _definition("ItemReward");
final _experience = _definition("ExperienceReward");
final _chain = _definition("RewardChain");
final _resource = skir.ResourceId(value: "variable:quest_reward");

CheckedEditorCatalog _catalog({required bool twoArguments}) {
  skir.PublishedType published(
    skir.TypeDefinitionId id, {
    required String name,
    Map<String, List<Object>> parameters = const {},
    List<Object> parents = const [],
  }) => declaredRecord(
    id,
    parameters: parameters,
    parents: parents,
    display: typeDisplay(
      name,
      description: "$name for quest completion",
      icon: "mdi:gift",
      argb: 0xffffb300,
    ),
  );
  return testCheckedCatalog(
    generation: skir.CatalogGeneration(value: "catalog:rewards"),
    types: [
      published(
        _variable,
        name: "Reward variable",
        parameters: {
          for (final name in ["Reward", if (twoArguments) "Bonus"])
            name: [_reward],
        },
      ),
      published(_reward, name: "Reward"),
      for (final (id, name) in [
        (_coins, "Coins"),
        (_items, "Item bundle"),
        (_experience, "Experience"),
      ])
        published(id, name: name, parents: [_reward]),
      published(
        _chain,
        name: "Reward chain",
        parameters: {
          "Last reward": [_reward],
        },
        parents: [_reward],
      ),
    ],
  );
}

/// Composes Reward variable type arguments and reviews the Realm's repair
/// preview before staging it locally; the line below reports the outcome
/// the editor announces.
class _TypeArgumentEditor extends HookWidget {
  const _TypeArgumentEditor({
    this.twoArguments = false,
    this.chosen = false,
    this.outcome = _PreviewOutcome.ready,
    this.enabled = true,
    this.width = 480,
  });

  final bool twoArguments;
  final bool chosen;
  final _PreviewOutcome outcome;
  final bool enabled;
  final double width;

  @override
  Widget build(BuildContext context) {
    final catalog = useMemoized(() => _catalog(twoArguments: twoArguments), [
      twoArguments,
    ]);
    final selection = useMemoized(() {
      final pending = selectionOfDefinition(_variable);
      return chosen
          ? pending.withChosen(
              0,
              skir.TypeUse.wrapNamed(
                skir.NamedTypeUse(definition: _coins, arguments: const []),
              ),
            )
          : pending;
    }, [twoArguments, chosen]);
    final status = useState("Nothing changed");
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AuthoredTypeArgumentEditor(
            key: ValueKey((twoArguments, chosen)),
            selection: selection,
            catalog: catalog,
            enabled: enabled,
            disabledMessage: "Connect to the Realm to choose another kind",
            preview: (requested) async => switch (outcome) {
              _PreviewOutcome.ready =>
                skir.PreviewTypeArgumentChangeResponse.createReady(
                  resource: _resource,
                  next: requested,
                  edit: skir.PreparedEdit(
                    catalog: catalog.snapshot.generation,
                    expectations: const [],
                    intents: const [],
                  ),
                  linkRepairs: const [],
                  clearedLocations: [
                    skir.ValueLocation(
                      resource: _resource,
                      path: editorRootPath.field("amount"),
                    ),
                  ],
                ),
              _PreviewOutcome.rejected =>
                skir.PreviewTypeArgumentChangeResponse.wrapRejectedError([
                  skir.ValueProblem(
                    location: skir.ValueLocation(
                      resource: _resource,
                      path: editorRootPath.field("amount"),
                    ),
                    code: "reward_amount_in_use",
                  ),
                ]),
            },
            commit: (_) async => const EditStageResult.staged(EditGroupId(1)),
            onStatus: (message) => status.value = message,
          ),
          Text(status.value),
        ],
      ),
    );
  }
}
