import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// How the panel writes a key, and how it says what the keyboard does now. A
/// command with several keys shows them one after the other where there is
/// little room, such as on a button.
@widgetbook.UseCase(
  name: "Keys and keyboard modes",
  type: ShortcutDisplay,
  path: "Around every page/Keyboard",
)
Widget shortcutDisplayUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    StoryGroups(
      width: 620,
      groups: [
        StoryGroup("Every key that can be held with another", [
          for (final style in _styles)
            ShortcutDisplay(
              style: style,
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyD,
                meta: true,
                control: true,
                shift: true,
                alt: true,
              ),
            ),
        ]),
        const StoryGroup("One after the other, where there is little room", [
          CommandKeysDisplay(ItemCommands.delete),
          CommandKeysDisplay(ItemCommands.create),
          CommandKeysDisplay(NavigationCommands.switchPane),
        ]),
        const StoryGroup("All of them side by side", [
          CommandKeysList(ItemCommands.delete),
          CommandKeysList(ItemCommands.create),
          CommandKeysList(NavigationCommands.switchPane),
        ]),
        StoryGroup("What the keyboard does now, in the app bar", [
          for (final mode in <InteractionMode>[
            const InsertMode(),
            GraphMoveMode(),
            GraphResizeMode(),
          ])
            ProviderScope(
              overrides: [
                currentInteractionModeProvider.overrideWithBuild(
                  (_, _) => mode,
                ),
              ],
              child: const ModeDisplayWidget(),
            ),
        ]),
      ],
    ),
  ),
);

/// On a page, with only an edge, and on something with a color of its own.
const _styles = [
  KeyStyle.solid(),
  KeyStyle.outline(),
  KeyStyle.solid(
    backgroundColor: Colors.blue,
    foregroundColor: Colors.white,
    shadowColor: Colors.blueGrey,
  ),
  KeyStyle.outline(foregroundColor: Colors.blue, borderColor: Colors.blue),
];
