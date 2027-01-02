import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/resource_drop_target.stories.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The row at the bottom of the real Library and of a real page. Select
/// something, move the focus or press Shift with M on a page: the row then
/// shows what fits, the closest at the far right.
@widgetbook.UseCase(
  name: "Action row",
  type: ActionRow,
  path: "Building blocks/Buttons and choices",
)
Widget actionRowUseCase(BuildContext context) {
  final doing = context.knobs.object.dropdown(
    label: "Doing",
    options: const [
      "Looking around",
      "Selected a book",
      "Selected an item on a page",
    ],
    initialOption: "Selected a book",
  );
  final onPage = doing == "Selected an item on a page";
  return Story(
    [
      signedIn(ada, organization: acme),
      if (onPage)
        realmServing(
          compiledEntryGraphDocument(
            narrow: false,
            operations: entryOperations,
          ),
        )
      else
        showcaseRealm(),
      operations(onPage ? entryOperations : const [RealmOperation.delete()]),
    ],
    presses: [if (doing != "Looking around") Press.first<Selector>()],
    at: realmSurface(onPage ? compiledEntryPageId : libraryId),
  );
}
