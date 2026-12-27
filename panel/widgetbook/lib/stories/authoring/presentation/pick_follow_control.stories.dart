import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Choose Steve, turn the X-ray on, and see what a pane does with their picks.
@widgetbook.UseCase(
  name: "Follow a player's picks",
  type: PickFollowControl,
  path: "Around every page/Sidebar",
)
Widget pickFollowControlUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    realm(books: [book("Atlas")]),
    ...context.knobs.traits("The player", {
      "Does not answer": [
        playersOnline(const ["Steve"]),
      ],
      "Accepts": [
        playersOnline(const ["Steve"]),
        invitationsAccepted,
      ],
      "Not permitted": const [enginesRefuse],
    }),
  ],
  at: PanelLocation.component(
    Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 260, child: XRayCard(scope: storyRealmScope)),
          PickFollowControl(
            scope: storyRealmScope,
            events: [PlayerFollow.picked],
            onPick: (_) {},
          ),
        ],
      ),
    ),
  ),
);
