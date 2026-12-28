import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// All commands with the keys they have right now, one group at a time. Search
/// by name, by what it does or by key, and press a key to change it.
@widgetbook.UseCase(
  name: "Shortcut overview",
  type: KeyboardShortcutsDialog,
  path: "Around every page/Keyboard",
)
Widget keyboardShortcutsUseCase(BuildContext context) => Story(
  const [],
  at: const PanelLocation.component(KeyboardShortcutsDialog()),
);
