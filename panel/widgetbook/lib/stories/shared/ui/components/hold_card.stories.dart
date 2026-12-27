import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/window_edges.dart";

/// What a button that must be held says, and how it shows how far the hold is.
///
/// Point at a button to read it, press once to learn it, hold to feel it. The
/// heavier the action, the longer and harder it is. The edges show that the
/// card finds a place everywhere.
@widgetbook.UseCase(
  name: "Hold card",
  type: HoldHint,
  path: "Building blocks/Tooltips",
)
Widget holdCardUseCase(BuildContext context) {
  final look = context.knobs.object.segmented(
    label: "Look",
    options: HoldCardLook.values,
    initialOption: HoldCardLook.pour,
    labelBuilder: (look) => look.name,
  );
  return Story(
    const [],
    presses: context.knobs.startsOpen([Press.on("Remove Ada")]),
    at: PanelLocation.component(
      HoldCardLooks(
        look: look,
        child: Builder(
          builder: (context) => WindowEdges(
            edge: (name) => Button.icon(
              label: "Remove page",
              icon: const Icon(Icons.delete_outline_rounded),
              color: context.colors.danger,
              hold: const ButtonHold.heavy("Its three entries go with it."),
              onPressed: () {},
            ),
            child: const _Weights(),
          ),
        ),
      ),
    ),
  );
}

class _Weights extends StatelessWidget {
  const _Weights();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 72,
      children: [
        for (final (label, icon, color, hold, strength) in [
          (
            "Discard draft",
            Icons.undo_rounded,
            null,
            const ButtonHold.light("Your 4 changes are gone."),
            ButtonStrength.soft,
          ),
          (
            "Unlink server",
            Icons.link_off_rounded,
            colors.warning,
            const ButtonHold.heavy("Players on it stop seeing your story."),
            ButtonStrength.solid,
          ),
          (
            "Remove Ada",
            Icons.person_remove_outlined,
            colors.danger,
            const ButtonHold.heavy("Ada loses access straight away."),
            ButtonStrength.soft,
          ),
          (
            "Delete realm",
            Icons.delete_forever_outlined,
            colors.danger,
            const ButtonHold.permanent(
              "All 12 books in it are deleted for everyone. "
              "Nobody can bring them back.",
            ),
            ButtonStrength.solid,
          ),
        ])
          Button(
            label: label,
            icon: Icon(icon),
            color: color,
            hold: hold,
            strength: strength,
            onPressed: () {},
          ),
      ],
    );
  }
}
