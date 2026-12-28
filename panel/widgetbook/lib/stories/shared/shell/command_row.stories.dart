import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

final _doing = <String, List<Press>>{
  "Nothing": const [],
  "Waiting for a key": [Press.on("Replace N")],
  "Asking for a taken key": [
    Press.on("Replace N"),
    Press.key(LogicalKeyboardKey.keyD),
  ],
  "Refusing a key": [
    Press.on("Replace N"),
    Press.key(LogicalKeyboardKey.enter),
  ],
};

/// A few commands with their keys. Press a key to replace it, remove it with
/// its cross, or add another with the plus. Activate always keeps its key, and D belongs to
/// Delete.
@widgetbook.UseCase(
  name: "Changing the keys of a command",
  type: CommandRow,
  path: "Around every page/Keyboard",
)
Widget commandRowUseCase(BuildContext context) {
  final doing = context.knobs.object.dropdown(
    label: "Doing",
    options: _doing.keys.toList(),
  );
  return Story(
    const [],
    presses: _doing[doing]!,
    at: const PanelLocation.component(
      Center(
        child: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CommandRow(ItemCommands.create),
              CommandRow(ItemCommands.delete),
              CommandRow(ItemCommands.activate),
              CommandRow(NavigationCommands.switchPane),
            ],
          ),
        ),
      ),
    ),
  );
}
