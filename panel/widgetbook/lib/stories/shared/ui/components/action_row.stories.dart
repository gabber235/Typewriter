import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

ActionShortcut _action(
  String label,
  IconData icon,
  int priority,
  Command command, {
  bool slow = false,
}) => ActionShortcut(
  command: command,
  label: label,
  description: label,
  priority: priority,
  icon: Icon(icon),
  onInvoke: slow
      ? (ref) => Future<void>.delayed(const Duration(milliseconds: 800))
      : (ref) {},
);

/// The [ActionRow] of a selected resource: its actions with their shortcuts,
/// highest priority on the right; in a narrow window the lowest priority
/// actions are dropped first.
@widgetbook.UseCase(
  name: "Action row",
  type: ActionRow,
  path: "Building blocks/Buttons",
)
Widget actionRowUseCase(BuildContext context) {
  final shortcuts = [
    _action(
      "Save",
      Icons.save_outlined,
      3,
      ItemCommands.mainAction,
      slow: true,
    ),
    _action("Copy", Icons.copy, 2, ItemCommands.copy),
    _action(
      "Show details",
      Icons.info_outline,
      1,
      ItemCommands.showDetails,
      slow: true,
    ),
    _action("Delete", Icons.delete_outline, 0, ItemCommands.delete),
  ];
  return Story(
    context.knobs.traits("Window", {
      "Desktop": const [],
      "Compact": const [compact],
      "Phone": [window(const Size(360, 720))],
    }),
    at: PanelLocation.component(
      ActionSet(
        shortcuts: shortcuts,
        child: const Align(
          alignment: Alignment.bottomCenter,
          child: ActionRow(),
        ),
      ),
    ),
  );
}
