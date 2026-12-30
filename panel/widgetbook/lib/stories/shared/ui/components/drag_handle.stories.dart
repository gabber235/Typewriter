import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The two handles of the real Library: right of the sidebar and left of the
/// inspector. Point at the gap to see one, drag it, or go there by keyboard
/// and press Enter.
@widgetbook.UseCase(
  name: "Drag handle",
  type: DragHandle,
  path: "Building blocks/Buttons",
)
Widget dragHandleUseCase(BuildContext context) => Story(
  [signedIn(ada, organization: acme), showcaseRealm()],
  presses: [Press.first<Selector>()],
  at: realmSurface(libraryId),
);
