import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Configuration overrides",
  type: AuthoredResourceInspection,
)
Widget configurationOverrides(BuildContext context) {
  final fixture = InspectorFixture(
    applied: context.knobs.boolean(label: "Shared prefix", initialValue: true),
  );
  return Story(
    [signedIn(ada, organization: acme), fixture],
    at: PanelLocation.component(
      SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: RealmEditingScene(
            builder: (context, workspace, commands) =>
                AuthoredResourceInspection(
                  resource: fixture.subject,
                  workspace: workspace,
                  commands: commands,
                  commitPolicy: EditorCommitPolicy.applyResource,
                ),
          ),
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(
  name: "New shared configuration",
  type: AuthoredResourceInspection,
)
Widget newConfiguration(BuildContext context) {
  final fixture = InspectorFixture(applied: false);
  return Story(
    [signedIn(ada, organization: acme), fixture],
    at: PanelLocation.component(
      SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: RealmEditingScene(
            builder: (context, workspace, commands) =>
                AuthoredResourceInspection(
                  resource: fixture.section,
                  workspace: workspace,
                  commands: commands,
                  commitPolicy: EditorCommitPolicy.applyResource,
                ),
          ),
        ),
      ),
    ),
  );
}
