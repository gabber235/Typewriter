import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/opens_at_once.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The message at the bottom of the window after something succeeded or
/// failed. It opens with the story and again from the button.
@widgetbook.UseCase(
  name: "Notification",
  type: SnackBar,
  path: "Building blocks/Messages",
)
Widget notificationsUseCase(BuildContext context) {
  final failed = context.knobs.boolean(label: "Failed");
  final long = context.knobs.boolean(label: "Long message");
  return Story(
    context.knobs.traits("Window", {
      "Desktop": const [],
      "Compact": const [compact],
    }),
    at: PanelLocation.component(
      OpensAtOnce(
        label: "Show notification",
        open: (context) => failed
            ? showErrorSnackBar(
                context,
                long
                    ? "The organization could not be opened because your "
                          "membership ended while this page was loading"
                    : "This resource is no longer available",
              )
            : showSuccessSnackBar(
                context,
                long
                    ? "Join request submitted. An administrator of the "
                          "organization has to accept it before you can enter"
                    : "Join code copied",
              ),
      ),
    ),
  );
}
