import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The overview of all commands with the keys they have right now. Pressing a
/// command shows what it does.
@widgetbook.UseCase(
  name: "Shortcut overview",
  type: KeyboardShortcutsDialog,
  path: "Around every page/Keyboard",
)
Widget keyboardShortcutsUseCase(BuildContext context) => Story(
  const [],
  at: const PanelLocation.component(KeyboardShortcutsDialog()),
);
