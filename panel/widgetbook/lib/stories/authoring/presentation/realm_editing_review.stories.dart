import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/retained_rename.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The review of a rename that is not saved yet: against what it changes, or,
/// once someone else saved the same quest, against their version with the
/// choice which one to keep.
@widgetbook.UseCase(
  name: "Conflict review",
  type: RealmEditingReview,
  path: "Inspector/Problems and conflicts",
)
Widget realmEditingReviewUseCase(BuildContext context) {
  final saved = context.knobs.object.dropdown(
    label: "Saved Realm",
    options: savedChanges.keys.toList(),
  );
  return Story(
    [
      ...retainedRenameWorld(savedChanges[saved]!),
      ...context.knobs.traits("Saved values", {
        "Readable": const [],
        "Unreadable": const [savedDocumentUnreadable],
      }),
    ],
    at: PanelLocation.component(
      SizedBox(
        width: context.knobs.double.slider(
          label: "Width",
          initialValue: 720,
          min: 360,
          max: 960,
        ),
        child: RetainedRename(
          builder: (context, workspace, group) => SingleChildScrollView(
            padding: EdgeInsets.all(context.spacing.space3),
            child: RealmEditingReview(workspace: workspace, id: group),
          ),
        ),
      ),
    ),
  );
}
