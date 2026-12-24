import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

@widgetbook.UseCase(name: "Default", type: PlayerSelector)
Widget playerSelectorUseCase(BuildContext context) => Story([
  signedIn(ada, organization: acme),
  realm(books: [book("Atlas")]),
  ...context.knobs.traits("Players", {
    "Several": [
      playersOnline(const ["Steve", "Alex", "Notch"]),
    ],
    "Nobody": const [],
    "Not permitted": const [enginesRefuse],
  }),
]);

/// Choose Steve and follow them to see the button in the chosen state.
@widgetbook.UseCase(name: "Follow states", type: PlayerFollowButton)
Widget playerFollowButtonUseCase(BuildContext context) => Story([
  signedIn(ada, organization: acme),
  realm(books: [book("Atlas")]),
  playersOnline(const ["Steve"]),
  ...context.knobs.traits("The player", {
    "Does not answer": const [],
    "Accepts": const [invitationsAccepted],
  }),
]);
