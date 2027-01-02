import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The player at the foot of the sidebar. Choose one, and the X-ray turns on:
/// whatever that player selects in the game then opens here. The eye turns it
/// off and on again, which goes over the whole page.
@widgetbook.UseCase(
  name: "Player and X-ray",
  type: XRayCard,
  path: "Around every page/App bar and sidebar",
)
Widget xrayCardUseCase(BuildContext context) => Story(
  presses: context.knobs.startsOpen(
    pressesInSidebar(context, [Press.first<PlayerSelector>()]),
  ),
  [
    signedIn(ada, organization: acme),
    showcaseRealm(),
    ...context.knobs.traits("Players", {
      "Several": [
        playersOnline(const ["Steve", "Alex", "Notch"]),
      ],
      "A hundred": [
        playersOnline(_crowd),
        choseBefore(const ["Steve", "Notch", "Herobrine", "Alex"]),
      ],
      "One, already chosen": [
        playersOnline(const ["Steve"]),
        remembersPlayer("Steve"),
      ],
      "Nobody": const [],
      "Not permitted": const [enginesRefuse],
    }),
  ],
);

/// As many players as a busy server has, with names like theirs.
final _crowd = [
  "Steve",
  "Alex",
  "Notch",
  for (final first in const [
    "Creeper",
    "Diamond",
    "Ender",
    "Frosty",
    "Lava",
    "Mossy",
    "Pixel",
    "Redstone",
    "Shadow",
    "Turtle",
  ])
    for (final last in const [
      "Baker",
      "Digger",
      "Fan",
      "Hunter",
      "King",
      "Miner",
      "Queen",
      "Rider",
      "Smith",
      "Wolf",
    ])
      "$first$last",
];
