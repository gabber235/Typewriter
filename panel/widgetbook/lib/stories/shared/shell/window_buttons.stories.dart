import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/support/story.dart";

const _systems = {
  "Windows": WindowControls(
    look: WindowButtonLook.square,
    right: WindowButton.values,
  ),
  "Linux with every button": WindowControls(right: WindowButton.values),
  "Linux with the buttons at the left": WindowControls(
    left: [WindowButton.close, WindowButton.minimize, WindowButton.maximize],
  ),
  "Linux as GNOME starts": WindowControls(right: [WindowButton.close]),
  "Mac": WindowControls(taken: 78),
};

/// The app bar as the title bar of the window, with the buttons the system
/// leaves to the panel. On a Mac the system draws them itself, in the room at
/// the left.
@widgetbook.UseCase(
  name: "Buttons of the window",
  type: WindowButtons,
  path: "Around every page/App bar and sidebar",
)
Widget windowButtonsUseCase(BuildContext context) {
  final controls =
      _systems[context.knobs.object.dropdown(
        label: "System",
        options: _systems.keys.toList(),
      )]!;
  final buttons = [...controls.left, ...controls.right];
  return Story([
    signedIn(ada, organization: acme),
    showcaseRealm(),
    windowBar(
      controls.copyWith(
        maximized:
            buttons.contains(WindowButton.maximize) &&
            context.knobs.boolean(label: "Maximized"),
        active:
            buttons.isEmpty ||
            context.knobs.boolean(label: "Active window", initialValue: true),
      ),
    ),
  ]);
}
