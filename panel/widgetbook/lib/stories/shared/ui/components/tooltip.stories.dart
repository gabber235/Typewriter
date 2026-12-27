import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The tools above a book. Each says its name and its keys when a person points
/// at it, and one that cannot be used says why.
@widgetbook.UseCase(
  name: "Tooltip",
  type: Tooltip,
  path: "Building blocks/Menus and dialogs",
)
Widget tooltipUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        for (final (label, icon, command) in [
          ("New page", Icons.add_rounded, ItemCommands.create),
          ("Copy the link", Icons.link_rounded, ItemCommands.copy),
          (
            "Show details",
            Icons.info_outline_rounded,
            ItemCommands.showDetails,
          ),
          ("History", Icons.history_rounded, null),
        ])
          Button.icon(
            label: label,
            icon: Icon(icon),
            command: command,
            onPressed: () {},
          ),
        const SizedBox(width: 12),
        const Button(
          label: "Publish",
          strength: ButtonStrength.solid,
          tooltip:
              "Two pages still have a problem. Solve them first, and then "
              "everyone on the server can read the book.",
          onPressed: null,
        ),
      ],
    ),
  ),
);
