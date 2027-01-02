import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/retained_rename.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// A rename that is not saved yet, in every way someone else can have touched
/// the same quest: the notice, and the review that opens from it. Without the
/// other person the review shows what the rename changes.
@widgetbook.UseCase(
  name: "Review of a conflict",
  type: RealmEditingReview,
  path: "Inspector/Problems and conflicts",
)
Widget realmEditingReviewUseCase(BuildContext context) {
  final saved = context.knobs.object.dropdown(
    label: "Someone else",
    options: savedChanges.keys.toList(),
    initialOption: "Renamed elsewhere",
    labelBuilder: (saved) => switch (saved) {
      "Unchanged" => "Changed nothing",
      "Renamed elsewhere" => "Renamed it",
      "Name cleared elsewhere" => "Cleared its name",
      "Removed elsewhere" => "Removed it",
      _ => "Renamed it twice",
    },
  );
  return Story(
    [
      ...retainedRenameWorld(savedChanges[saved]!),
      ...context.knobs.traits("What they saved", {
        "Can be read": const [],
        "Cannot be read": const [savedDocumentUnreadable],
      }),
    ],
    at: PanelLocation.component(
      RetainedRename(
        builder: (context, workspace, group) => StoryGroups(
          width: 720,
          groups: [
            if (saved != "Unchanged")
              StoryGroup("The notice", [
                SizedBox(
                  width: 420,
                  child: AuthoringConflictNotice(
                    workspace: workspace,
                    group: group,
                  ),
                ),
              ]),
            StoryGroup("The review", [
              RealmEditingReview(workspace: workspace, id: group),
            ], stacked: true),
          ],
        ),
      ),
    ),
  );
}
