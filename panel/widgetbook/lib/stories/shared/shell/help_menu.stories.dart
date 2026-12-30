import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Everything that helps a person who is stuck, at the end of the sidebar.
@widgetbook.UseCase(
  name: "Help menu",
  type: HelpMenu,
  path: "Around every page/Sidebar",
)
Widget helpMenuUseCase(BuildContext context) => Story(
  [signedIn(ada, organization: acme), membership()],
  presses: context.knobs.startsOpen(
    pressesInSidebar(context, [Press.first<HelpMenu>()]),
  ),
);
