import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// Links into an entry that asks for an `amount` and may get a `note`: the links
/// themselves, and the entry with every link that comes in. Some do not say how
/// much yet.
@widgetbook.UseCase(
  name: "What links fill in",
  type: IncomingLinksTable,
  path: "Inspector/Links and uses",
)
Widget incomingLinksTableStory(BuildContext context) {
  final open = context.knobs.int.slider(
    label: "More links that are still open",
    initialValue: 2,
    max: 30,
  );
  final chain = ChainFixture(
    {
      "Guard": const [
        ChainLink("Pay", values: {"amount": "start.bounty"}),
      ],
      "Smith": const [
        ChainLink("Pay", values: {"amount": "100"}),
        ChainLink("Pay", condition: "late", values: {"amount": "50"}),
      ],
      "Thief": const [ChainLink("Pay")],
      for (var index = 1; index <= open; index++)
        "Witch $index": const [ChainLink("Pay")],
      "Pay": const [],
    },
    inputs: {
      "Pay": {
        "amount": rewardAmountType,
        "note": skir.TypeUse.createNullable(value: rewardAmountType),
      },
    },
  );
  return Story(
    adaServing(chain.document),
    at: PanelLocation.component(
      RealmEditingScene(
        builder: (context, workspace, commands) => StoryGroups(
          width: 420,
          groups: [
            for (final (told, from) in const [
              ("A link that says how much", "Smith"),
              ("A link that does not yet", "Thief"),
            ])
              StoryGroup(told, [
                AuthoredResourceInspection(
                  resource: chain.entry(from),
                  part: ResourcePart(chain.recordOf(from, 0).path),
                  workspace: workspace,
                  commands: commands,
                ),
              ], stacked: true),
            StoryGroup("The entry they lead to", [
              _Table(chain.entry("Pay"), workspace, commands),
            ], stacked: true),
          ],
        ),
      ),
    ),
  );
}

class _Table extends HookWidget {
  const _Table(this.entry, this.workspace, this.commands);

  final skir.ResourceId entry;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;

  @override
  Widget build(BuildContext context) {
    final binding = useMemoized(() => workspace.attach(entry), [workspace]);
    useEffect(() => binding.detach, [binding]);
    useListenable(binding);
    return IncomingLinksTable(
      binding: binding,
      commands: commands,
      openResource: (_) {},
    );
  }
}
