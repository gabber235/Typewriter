import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/retained_rename.dart";
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(
  name: "Conflict notice",
  type: AuthoringConflictNotice,
  path: "Inspector/Problems and conflicts",
)
Widget authoringConflictNoticeUseCase(BuildContext context) {
  return Story(
    [
      ...retainedRenameWorld(_savedKnob(context)),
      ...context.knobs.traits("Saved values", {
        "Readable": const [],
        "Unreadable": const [savedDocumentUnreadable],
      }),
    ],
    at: PanelLocation.component(
      SizedBox(
        width: context.knobs.double.slider(
          label: "Width",
          initialValue: 420,
          min: 320,
          max: 900,
        ),
        child: RetainedRename(
          builder: (context, workspace, group) =>
              AuthoringConflictNotice(workspace: workspace, group: group),
        ),
      ),
    ),
  );
}

List<void Function(AuthoringEdit edit)> _savedKnob(BuildContext context) {
  final saved = context.knobs.object.dropdown(
    label: "Saved Realm",
    options: savedChanges.keys.skip(1).toList(),
  );
  return savedChanges[saved]!;
}
