import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The configurations a resource shares with others, on a resource that takes
/// its values from one, and on the section new ones are made from.
@widgetbook.UseCase(
  name: "Shared configurations",
  type: AuthoredResourceInspection,
  path: "Inspector/Whole inspector",
)
Widget sharedConfigurationsUseCase(BuildContext context) {
  final shown = context.knobs.object.dropdown(
    label: "Inspected",
    options: const [
      "Uses a configuration",
      "Uses one for a part of it",
      "Uses none",
      "Many kinds to find one in",
      "What a value reads as",
      "Section of configurations",
      "Creating a configuration",
    ],
    initialOption: "Uses a configuration",
  );
  final ofSection =
      shown == "Section of configurations" ||
      shown == "Creating a configuration";
  final forPart = shown == "Uses one for a part of it";
  final fixture = InspectorFixture(
    applied:
        shown == "Uses a configuration" ||
        shown == "What a value reads as" ||
        forPart,
    nested: forPart,
    layered: shown == "What a value reads as",
    unused: shown == "Many kinds to find one in" ? _kinds : const [],
  );
  return Story(
    [signedIn(ada, organization: acme), fixture],
    presses: [
      if (shown == "Creating a configuration") ...[
        Press.on("New shared configuration"),
        Press.on("Dialogue"),
      ],
      if (forPart) Press.on("Speech"),
    ],
    at: PanelLocation.component(
      SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: RealmEditingScene(
            builder: (context, workspace, commands) =>
                AuthoredResourceInspection(
                  resource: ofSection ? fixture.section : fixture.subject,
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

const _kinds = [
  "Action bar",
  "Advancements",
  "Boss bar",
  "Cinematics",
  "Compass",
  "Damage numbers",
  "Join message",
  "Name tags",
  "Player list",
  "Scoreboard",
  "Sounds",
  "Titles",
];
