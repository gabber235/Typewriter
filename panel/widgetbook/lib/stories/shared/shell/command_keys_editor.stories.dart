import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The controls to change the keys of one command.
@widgetbook.UseCase(
  name: "Changing the keys of a command",
  type: CommandKeysEditor,
  path: "Around every page/Keyboard",
)
Widget commandKeysEditorUseCase(BuildContext context) => Story(
  const [],
  presses: context.knobs.object.dropdown(
    label: "Doing",
    options: [
      const <Press>[],
      [Press.on("Add key")],
      [Press.on("Add key"), Press.key(LogicalKeyboardKey.keyD)],
      [Press.on("Add key"), Press.key(LogicalKeyboardKey.enter)],
    ],
    labelBuilder: (presses) => switch (presses) {
      [] => "Nothing",
      [_] => "Waiting for a key",
      [_, final key] when key.name.contains("D") => "Asking for a taken key",
      _ => "Refusing a key",
    },
  ),
  at: PanelLocation.component(
    CommandKeysEditor(
      context.knobs.object.dropdown(
        label: "Command",
        options: const [
          ItemCommands.create,
          ItemCommands.delete,
          NavigationCommands.goLeft,
          NavigationCommands.switchPane,
          ItemCommands.activate,
        ],
        labelBuilder: (command) => command.label,
      ),
    ),
  ),
);
