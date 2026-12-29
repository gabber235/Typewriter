import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Links into an entry that asks for an `amount`, where some do not say how
/// much yet.
@widgetbook.UseCase(
  name: "Incoming links",
  type: IncomingLinksTable,
  path: "Inspector/Whole inspector",
)
Widget incomingLinksTableStory(BuildContext context) {
  final open = context.knobs.int.slider(
    label: "Links that are still open",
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
      for (var index = 1; index <= open; index++)
        "Witch $index": const [ChainLink("Pay")],
      "Pay": const [],
    },
    inputs: {
      "Pay": {"amount": rewardAmountType},
    },
  );
  return Story(
    adaServing(chain.document),
    at: PanelLocation.component(
      SizedBox(
        width: 380,
        child: RealmEditingScene(
          builder: (context, workspace, commands) => SingleChildScrollView(
            child: _Table(chain.entry("Pay"), workspace, commands),
          ),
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
