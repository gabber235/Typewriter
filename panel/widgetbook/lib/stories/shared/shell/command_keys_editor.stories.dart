import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The controls to change the keys of one command. Add D to New to see the
/// question about a taken key, or Enter to see a refused one.
@widgetbook.UseCase(name: "Default", type: CommandKeysEditor)
Widget commandKeysEditorUseCase(BuildContext context) => Story(
  const [],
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
