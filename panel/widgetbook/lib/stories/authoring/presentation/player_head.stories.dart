import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The faces players get. Each is drawn from the name, so a player always has
/// the same one. Type a name to see its face.
@widgetbook.UseCase(
  name: "Player faces",
  type: PlayerHead,
  path: "Around every page/Sidebar",
)
Widget playerHeadUseCase(BuildContext context) {
  final typed = context.knobs.string(label: "Name", initialValue: "Steve");
  return Story(
    const [],
    at: PanelLocation.component(
      Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space6,
          children: [
            PlayerHead(name: typed.isEmpty ? null : typed, size: 96),
            Wrap(
              spacing: context.spacing.space3,
              runSpacing: context.spacing.space3,
              alignment: WrapAlignment.center,
              children: [
                for (final name in const [
                  "Alex",
                  "Notch",
                  "Herobrine",
                  "Ferryman",
                  "Lantern",
                  "Harbor",
                  "Miner",
                  "Dawn",
                ])
                  PlayerHead(name: name),
                const PlayerHead(name: null),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
