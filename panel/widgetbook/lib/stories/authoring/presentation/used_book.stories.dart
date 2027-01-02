import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// Which use of a book a page is seen as, and what a change that makes the
/// width required asks of the uses without one. Every other use leaves its width
/// open.
@widgetbook.UseCase(
  name: "Uses a change touches",
  type: UsesToLookAt,
  path: "Inspector/Links and uses",
)
Widget usesToLookAtUseCase(BuildContext context) {
  final uses = context.knobs.int.slider(
    label: "Uses",
    initialValue: 3,
    min: 1,
    max: 40,
  );
  final gate = ReusedBookFixture({
    for (var index = 1; index <= uses; index++)
      "Gate $index": index.isOdd ? "$index" : null,
  });
  final edit = AuthoringEdit.fromDocument(gate.document)
    ..set(gate.requiredAt, skir.DataValue.wrapBoolean(true));
  return Story(
    [...adaServing(gate.document), RealmIsOpen(storyRealmScope)],
    at: PanelLocation.component(
      RealmEditingScene(
        builder: (context, workspace, commands) => StoryGroups(
          width: 420,
          groups: [
            StoryGroup("Choosing the use a page is seen as", [
              ViewAsChoice(document: workspace.document, page: gate.page),
            ]),
            StoryGroup("Once the width is required", [
              UsesToLookAt(
                before: gate.document,
                after: edit.toDocument(),
                book: gate.book,
              ),
            ], stacked: true),
          ],
        ),
      ),
    ),
  );
}
