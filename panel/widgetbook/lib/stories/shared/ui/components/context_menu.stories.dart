import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// A Book's [ContextMenuRegion]: a right click or long press opens its
/// entries, with shortcuts, a submenu, a divider, a disabled entry
/// and one that has to be held.
@widgetbook.UseCase(
  name: "Right click menu",
  type: ContextMenuRegion,
  path: "Building blocks/Menus and dialogs",
)
Widget contextMenuRegionUseCase(BuildContext context) {
  final look = context.knobs.object.segmented(
    label: "Entries",
    options: MenuRowLook.values,
    initialOption: MenuRowLook.lit,
    labelBuilder: (look) => switch (look) {
      MenuRowLook.lit => "Light",
      MenuRowLook.raised => "Like buttons",
    },
  );
  return Story(
    const [],
    presses: context.knobs.startsOpen([
      Press.first<ContextMenuRegion>(right: true),
    ]),
    at: PanelLocation.component(
      MenuRowLooks(
        look: look,
        child: ContextMenuRegion(
          items: [
            MenuItem(
              label: "Open",
              icon: const Icon(Icons.open_in_new),
              onPressed: () {},
              command: ItemCommands.mainAction,
            ),
            MenuItem(
              label: "Copy",
              icon: const Icon(Icons.copy),
              onPressed: () {},
              command: ItemCommands.copy,
            ),
            MenuItem.submenu(
              label: "Move to",
              icon: const Icon(Icons.drive_file_move_outline),
              items: [
                MenuItem(label: "Library", onPressed: () {}),
                MenuItem(label: "Archive", onPressed: () {}),
              ],
            ),
            const MenuItem.divider(),
            const MenuItem(label: "Publish", icon: Icon(Icons.publish)),
            MenuItem(
              label: "Delete",
              icon: const Icon(Icons.delete_outline),
              color: Colors.red,
              hold: const ButtonHold.heavy(
                "The Lost Village is gone for good.",
              ),
              onPressed: () {},
              command: ItemCommands.delete,
            ),
          ],
          child: const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text("The Lost Village"),
            ),
          ),
        ),
      ),
    ),
  );
}
