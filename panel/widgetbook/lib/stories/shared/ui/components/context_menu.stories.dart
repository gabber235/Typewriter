import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// A Book's [ContextMenuRegion]: a right click or long press opens its
/// entries, with shortcuts, a submenu, a divider, a disabled entry
/// that tells why, and one that has to be held.
@widgetbook.UseCase(
  name: "Right click menu",
  type: ContextMenuRegion,
  path: "Building blocks/Tooltips and menus",
)
Widget contextMenuRegionUseCase(BuildContext context) {
  return Story(
    const [],
    presses: context.knobs.startsOpen([
      Press.first<ContextMenuRegion>(right: true),
    ]),
    at: PanelLocation.component(
      ContextMenuRegion(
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
          const MenuItem(
            label: "Publish",
            detail: "Everything is published already",
            icon: Icon(Icons.publish),
          ),
          MenuItem(
            label: "Delete",
            icon: const Icon(Icons.delete_outline),
            color: Colors.red,
            hold: const ButtonHold.light(
              "All 12 things inside go too. You can undo this.",
              about: "The Lost Village",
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
  );
}
