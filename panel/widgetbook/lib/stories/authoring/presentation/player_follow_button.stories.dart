import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The player in the app bar of a Realm and the button that follows them;
/// choose Steve and follow them to see the button in the chosen state.
@widgetbook.UseCase(
  name: "Player selector and follow button",
  type: PlayerSelector,
  path: "Around every page/App bar",
)
Widget playerSelectorUseCase(BuildContext context) =>
    Story(presses: context.knobs.startsOpen([Press.first<PlayerSelector>()]), [
      signedIn(ada, organization: acme),
      realm(books: [book("Atlas")]),
      ...context.knobs.traits("Players", {
        "Several": [
          playersOnline(const ["Steve", "Alex", "Notch"]),
        ],
        "One, who accepts": [
          playersOnline(const ["Steve"]),
          invitationsAccepted,
        ],
        "Nobody": const [],
        "Not permitted": const [enginesRefuse],
      }),
    ]);
