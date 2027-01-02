import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

@widgetbook.UseCase(
  name: "Moving entries to another page",
  type: ResourceDropTarget,
  path: "Library and pages/Page",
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

/// All that a drag can show, held still and side by side. The story above does
/// the same with a real drag.
@widgetbook.UseCase(
  name: "What a drag shows",
  type: DropChooser,
  path: "Library and pages/Page",
)
Widget dragStepsStory(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 980,
      groups: [
        // The highlight of the menu scrolls to itself, so it stands on top.
        StoryGroup("A place where several things can happen", [
          SizedBox(
            width: 260,
            child: MenuSurface(
              child: DropChooser(offers: _offers, onChoose: (_) {}),
            ),
          ),
        ]),
        StoryGroup(
          "On its way, over a place for it, and over one that is not",
          [for (final step in _Step.values) _Dragging(step)],
        ),
        const StoryGroup(
          "Several cards, one that was refused, and one that "
          "was saved",
          [
            LiftedCard(
              size: Size(120, 150),
              count: 3,
              child: ShapeShadow(child: Card(margin: EdgeInsets.zero)),
            ),
            _DraggedCard(failed: true),
            _DraggedCard(failed: false),
          ],
        ),
        const StoryGroup(
          "Point at the names: what is held goes beside one, or beside the "
          "whole list",
          [
            SizedBox(width: 400, height: 220, child: _Names(whole: false)),
            SizedBox(width: 400, height: 220, child: _Names(whole: true)),
          ],
        ),
      ],
    ),
  ),
);

enum _Step {
  onItsWay,
  mayLand,
  mayNotLand;

  ResourceDropHover get hover => switch (this) {
    onItsWay => ResourceDropHover.idle,
    mayLand => const ResourceDropHover(
      accepted: true,
      hint: "Move here",
      toldInHand: true,
    ),
    mayNotLand => const ResourceDropHover(rejected: true),
  };
}

/// Entries in the hand of a person, near the page they may go to.
class _Dragging extends StatelessWidget {
  const _Dragging(this.step);

  final _Step step;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 300,
    height: 170,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        ResourceDropHighlight(
          hover: step.hover,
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
          left: step == _Step.onItsWay ? 40 : 80,
          top: step == _Step.onItsWay ? 90 : 52,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              ResourceDragFeedback(
                label: "Welcome to the village",
                icon: skir.Icon.wrapIconify("mdi:message-text-outline"),
                accent: Colors.teal,
                count: 3,
              ),
              if (step == _Step.mayLand) const DropHintChip(hint: "Move here"),
            ],
          ),
        ),
      ],
    ),
  );
}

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
          inspector: skir.OperationInspector.hidden,
          shortcut: null,
        ),
      ),
      destination: compiledEntryDestinationId,
    ),
];

/// A card that still carries what its last move reported.
class _DraggedCard extends HookWidget {
  const _DraggedCard({required this.failed});

  final bool failed;

  @override
  Widget build(BuildContext context) {
    final operations = useMemoized(PortableOperationResults.new);
    useEffect(() {
      unawaited(
        operations.run(
          key: const PortableOperationKey.status(),
          operation: () => failed
              ? PortablePresentationWriteResult.rejected([
                  PortablePresentationDiagnostic(
                    code: "move_rejected",
                    message: "Village Market cannot move into a Scene",
                    severity: skir.DiagnosticSeverity.error,
                  ),
                ])
              : const PortablePresentationWriteResult.applied(),
        ),
      );
      return operations.dispose;
    }, [operations]);
    return PortableDiagnosticPreview(
      operations: operations,
      child: SizedBox(
        width: 280,
        child: PortablePresentationChrome(
          role: skir.PresentationRole.resourceSearchResult,
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space3),
              child: const Text("Village Market"),
            ),
          ),
        ),
      ),
    );
  }
}

/// Names that stay free to read below what is held over them.
class _Names extends HookWidget {
  const _Names({required this.whole});

  static const _anchor = Offset(30, 18);

  final bool whole;

  @override
  Widget build(BuildContext context) {
    final at = useValueNotifier<Offset?>(null);
    final names = SizedBox(
      width: 220,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final name in const [
            "The keeper's request",
            "The lamp goes out",
            "People of the harbour",
          ])
            ReadWhileHolding(
              says: "Move to $name",
              child: SizedBox(height: 40, child: Center(child: Text(name))),
            ),
        ],
      ),
    );
    return MouseRegion(
      onHover: (event) => at.value = event.position,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: whole ? ReadWhileHolding(whole: true, child: names) : names,
          ),
          ValueListenableBuilder(
            valueListenable: at,
            child: HeldAside(
              at: at,
              anchor: _anchor,
              child: const ResourceDragFeedback(label: "Welcome", count: 2),
            ),
            builder: (_, pointer, child) {
              final box = context.findRenderObject();
              final corner = switch (pointer) {
                final pointer? when box is RenderBox && box.hasSize =>
                  box.globalToLocal(pointer) - _anchor,
                _ => Offset.zero,
              };
              return Positioned(
                left: corner.dx,
                top: corner.dy,
                child: IgnorePointer(child: child),
              );
            },
          ),
        ],
      ),
    );
  }
}
