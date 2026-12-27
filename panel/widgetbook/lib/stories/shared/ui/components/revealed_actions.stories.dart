import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// [RevealedActions] beside a button that fills a position: hover it, or move
/// focus into it, to see the less used actions.
@widgetbook.UseCase(
  name: "Actions that show on hover",
  type: RevealedActions,
  path: "Building blocks/Buttons",
)
Widget revealedActionsUseCase(BuildContext context) => Story(
  context.knobs.traits("Window", {
    "Desktop": const [],
    "Phone": [window(const Size(360, 720))],
  }),
  at: PanelLocation.component(
    Center(
      child: RevealedActions(
        actions: [
          Button.icon(
            label: "Use the block you look at",
            onPressed: () {},
            icon: const Icon(Icons.ads_click),
          ),
          Button.icon(
            label: "Use the centre of the block",
            onPressed: () {},
            icon: const Icon(Icons.filter_center_focus),
          ),
        ],
        child: Button(
          onPressed: () {},
          label: "Use player position",
          strength: ButtonStrength.solid,
        ),
      ),
    ),
  ),
);
