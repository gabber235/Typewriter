import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// A link into an entry that asks for an `amount` and may get a `note`.
@widgetbook.UseCase(
  name: "Inputs of the next entry",
  type: LinkInputsEditor,
  path: "Inspector/Whole inspector",
)
Widget linkInputsEditorStory(BuildContext context) {
  final filled = context.knobs.boolean(
    label: "Amount is filled in",
    initialValue: true,
  );
  final chain = ChainFixture(
    {
      "Smith": [
        ChainLink("Pay", values: {if (filled) "amount": "price * 2"}),
      ],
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
      SizedBox(
        width: 420,
        child: RealmEditingScene(
          builder: (context, workspace, commands) => AuthoredResourceInspection(
            resource: chain.entry("Smith"),
            part: ResourcePart(chain.recordOf("Smith", 0).path),
            workspace: workspace,
            commands: commands,
          ),
        ),
      ),
    ),
  );
}
