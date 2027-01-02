import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// An override of a variable that is kept for each faction, which can have
/// fields to choose from.
@widgetbook.UseCase(
  name: "What an override changes",
  type: OverrideTargetEditor,
  path: "Inspector/Links and uses",
)
Widget overrideTargetEditorStory(BuildContext context) {
  final hasFields = context.knobs.boolean(
    label: "The variable has fields",
    initialValue: true,
  );
  final faction = OverrideFixture(
    keys: {"name": rewardAmountType, "rank": rewardAmountType},
    fields: [
      if (hasFields) ...["war_points", "bank"],
    ],
  );
  return Story(
    adaServing(faction.document),
    at: PanelLocation.component(
      SizedBox(
        width: 420,
        child: RealmEditingScene(
          builder: (context, workspace, commands) => SingleChildScrollView(
            child: AuthoredResourceInspection(
              resource: faction.entry,
              workspace: workspace,
              commands: commands,
            ),
          ),
        ),
      ),
    ),
  );
}
