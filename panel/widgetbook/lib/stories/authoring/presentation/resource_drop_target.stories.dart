import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

@widgetbook.UseCase(
  name: "Moving entries to another page",
  type: ResourceDropTarget,
  path: "Library and pages/Dragging",
)
Widget resourceDropTargetStory(BuildContext context) {
  final nodes = context.knobs.object.segmented(
    label: "Nodes",
    options: const ["Wide", "Narrow"],
    initialOption: "Wide",
  );
  return Story([
    signedIn(ada, organization: acme),
    realmServing(
      compiledEntryGraphDocument(
        narrow: nodes == "Narrow",
        operations: entryOperations,
      ),
    ),
    operations(entryOperations),
    ...context.knobs.traits("Village evening", {
      "Accepts the entries": [
        dropsOnto([compiledEntryDestinationId]),
      ],
      "Accepts them slowly": [
        dropsOnto([
          compiledEntryDestinationId,
        ], delay: const Duration(milliseconds: 750)),
      ],
      "Refuses the entries": [dropsOnto(const [])],
    }),
    ...context.knobs.traits("Realm", {
      "Online": const [],
      "Offline": const [realmHostStopped],
    }),
  ], at: realmSurface(compiledEntryPageId));
}

/// The operations the entry Realm offers on its entries.
const entryOperations = [moveToEvening, RealmOperation.delete()];

/// The Move to operation of the story: it moves the dragged entries onto
/// the Village evening page.
const moveToEvening = RealmOperation(
  "MoveToOwner",
  label: "Move to",
  group: skir.OperationGroup.organize,
  inspector: RealmOperationInspector.hidden,
  effect: _moveToEvening,
);

void _moveToEvening(RealmOperationRun run) =>
    run.edit.moveTo(run.targets, compiledEntryDestinationId);

/// One drag from the start to the choice, held still at each step. The story
/// above does the same with a real drag.
@widgetbook.UseCase(
  name: "A drag step by step",
  type: DropChooser,
  path: "Library and pages/Dragging",
)
Widget dragStepsStory(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    Switched(
      states: const [
        "On its way",
        "May land here",
        "May not land here",
        "Asks what to do",
        "Several cards at once",
      ],
      builder: (context, step) => step == 4
          ? const LiftedCard(
              size: Size(175, 230),
              count: 3,
              child: ShapeShadow(child: Card(margin: EdgeInsets.zero)),
            )
          : SizedBox(
              width: 300,
              height: 240,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ResourceDropHighlight(
                    hover: switch (step) {
                      1 => const ResourceDropHover(
                        accepted: true,
                        hint: "Move here",
                        toldInHand: true,
                      ),
                      2 => const ResourceDropHover(rejected: true),
                      3 => const ResourceDropHover(
                        accepted: true,
                        hint: "3 options",
                        toldInHand: true,
                      ),
                      _ => ResourceDropHover.idle,
                    },
                    child: Padding(
                      padding: EdgeInsets.all(context.spacing.space4),
                      child: Row(
                        spacing: context.spacing.space2,
                        children: [
                          const Icon(Icons.article_outlined),
                          Expanded(
                            child: Text(
                              "Village evening",
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: switch (step) {
                      0 => 60,
                      3 => 20,
                      _ => 110,
                    },
                    width: step == 3 ? 260 : null,
                    top: switch (step) {
                      0 => 90,
                      3 => 44,
                      _ => 68,
                    },
                    child: step == 3
                        ? MenuSurface(
                            child: DropChooser(
                              offers: _offers,
                              onChoose: (_) {},
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              ResourceDragFeedback(
                                label: "Welcome to the village",
                                icon: skir.Icon.wrapIconify(
                                  "mdi:message-text-outline",
                                ),
                                accent: Colors.teal,
                                count: 3,
                              ),
                              if (step == 1)
                                const DropHintChip(hint: "Move here"),
                            ],
                          ),
                  ),
                ],
              ),
            ),
    ),
  ),
);

/// What three operations offer for the same place.
final _offers = [
  for (final (order, (name, label, icon)) in const [
    ("MoveToOwner", "Move to", "mdi:folder-move-outline"),
    ("LinkWith", "Link with", "mdi:link-variant"),
    ("LinkWithDuplicate", "Link with a copy", "mdi:link-variant-plus"),
  ].indexed)
    DropOffer.operation(
      operation: skir.ResourceOperationDefinition(
        id: skir.ResourceOperationId(
          artifact: "typewriter",
          sourcePart: "main",
          declaration: "com.typewritermc.operations.$name",
        ),
        targets: skir.OperationTargets(
          subject: skir.ResourceMatch.anyResource,
          cardinality: skir.OperationCardinality.selection,
        ),
        capability: skir.CapabilityId(value: "operations:$name"),
        drop: skir.OperationDrop(
          input: editorRootPath.field("destination"),
          hint: label,
        ),
        presentation: skir.OperationPresentation(
          label: label,
          description: "Apply to the dragged resources",
          icon: icon,
          group: skir.OperationGroup.organize,
          order: order,
          tone: skir.HeaderActionTone.neutral,
          confirmation: null,
          inspector: skir.OperationInspector.hidden,
          shortcut: null,
        ),
      ),
      destination: compiledEntryDestinationId,
    ),
];
