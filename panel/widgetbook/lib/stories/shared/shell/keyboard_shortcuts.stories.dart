import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// What a person does once they see the key that these change.
final _doing = <String, List<Press>>{
  "Looking around": const [],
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

/// All commands with the keys they have right now, one group at a time. Search
/// by name, by what it does or by key. Press a key to replace it, remove it
/// with its cross, or add another with the plus.
@widgetbook.UseCase(
  name: "Shortcuts and changing them",
  type: KeyboardShortcutsDialog,
  path: "Around every page/Keyboard",
)
Widget keyboardShortcutsUseCase(BuildContext context) {
  final doing =
      _doing[context.knobs.object.dropdown(
        label: "Doing",
        options: _doing.keys.toList(),
      )]!;
  return Story(
    const [],
    presses: [
      if (doing.isNotEmpty)
        // A phone has no groups beside the commands, only the search.
        if (StoryWindow.of(context) == StoryWindow.phone) ...[
          Press.on("Search shortcuts"),
          Press.typing("Create item"),
        ] else
          Press.on("Items and lists"),
      ...doing,
    ],
    at: const PanelLocation.component(KeyboardShortcutsDialog()),
  );
}
