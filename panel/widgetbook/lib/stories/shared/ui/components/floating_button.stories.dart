import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/stories/shared/ui/components/loading_button/action_outcome.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The New book button of the real Library. A Realm that answers slowly or
/// not at all is hard to catch there, so those options show the same button on
/// a page of its own.
@widgetbook.UseCase(
  name: "Floating button",
  type: FloatingButton,
  path: "Building blocks/Buttons",
)
Widget floatingButtonUseCase(BuildContext context) {
  final outcome = context.knobs.object.segmented(
    label: "New book",
    options: ActionOutcome.values,
    labelBuilder: (outcome) => outcome.label,
    initialOption: ActionOutcome.succeeds,
  );
  if (outcome == ActionOutcome.succeeds) {
    return Story([
      signedIn(ada, organization: acme),
      showcaseRealm(),
    ], at: realmSurface(libraryId));
  }
  return Story(
    const [],
    presses: outcome.presses<FloatingActionButton>(1),
    at: PanelLocation.component(
      FloatingButton(
        icon: const Icon(Icons.add),
        label: "New book",
        onPressed: outcome.run,
        child: const Align(
          alignment: Alignment.topLeft,
          child: PageHeading(
            title: "Library",
            subtext: "Every book of the realm",
          ),
        ),
      ),
    ),
  );
}
