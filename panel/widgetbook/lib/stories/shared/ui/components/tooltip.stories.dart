import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/window_edges.dart";

/// A tooltip says what something is, once a person points at it for a moment.
///
/// The next one comes at once, so a row of icons reads quickly. It stands above,
/// or below without room there, and never leaves the window: the buttons along
/// the edges show that. The knobs change the one in the middle.
@widgetbook.UseCase(
  name: "Tooltip",
  type: Tooltip,
  path: "Building blocks/Tooltips and menus",
)
Widget tooltipUseCase(BuildContext context) {
  final message = context.knobs.string(
    label: "Words",
    initialValue: "Opens the book",
  );
  final keys = context.knobs.boolean(label: "Keys", initialValue: true);
  final below = context.knobs.boolean(label: "Below", initialValue: false);
  final atOnce = context.knobs.boolean(label: "At once", initialValue: false);
  final own = context.knobs.boolean(label: "Own colors", initialValue: false);
  return Story(
    const [],
    at: PanelLocation.component(
      WindowEdges(
        edge: (name) => Button.icon(
          label: "$name, and still whole",
          icon: const Icon(Icons.info_outline_rounded),
          onPressed: () {},
        ),
        child: _Examples(
          tried: Tooltip(
            message: message,
            command: keys ? ItemCommands.activate : null,
            look: TooltipLook(
              below: below,
              waits: atOnce ? Duration.zero : null,
              card: own
                  ? const PointingCardLook(
                      fill: Color(0xFF7A3E9D),
                      radius: BorderRadius.all(Radius.circular(4)),
                    )
                  : const PointingCardLook(),
              text: own
                  ? Theme.of(context).textTheme.labelMedium!
                        .copyWith(color: Colors.white)
                  : null,
            ),
            child: const _Book(),
          ),
        ),
      ),
    ),
  );
}

class _Examples extends StatelessWidget {
  const _Examples({required this.tried});

  final Widget tried;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space8,
    children: [
      _Labeled("What the knobs change", tried),
      _Labeled(
        "Going from one to the next",
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            for (final (label, icon, command) in [
              ("New page", Icons.add_rounded, ItemCommands.create),
              ("Copy the link", Icons.link_rounded, ItemCommands.copy),
              ("Remove", Icons.delete_outline_rounded, ItemCommands.delete),
              ("History", Icons.history_rounded, null),
            ])
              Button.icon(
                label: label,
                icon: Icon(icon),
                command: command,
                onPressed: () {},
              ),
          ],
        ),
      ),
      const _Labeled(
        "Why something cannot be used",
        Button(
          label: "Publish",
          strength: ButtonStrength.solid,
          tooltip:
              "Two pages still have a problem. Solve them first, and then "
              "everyone on the server can read the book.",
          onPressed: null,
        ),
      ),
    ],
  );
}

class _Labeled extends StatelessWidget {
  const _Labeled(this.label, this.child);

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space2,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: context.colors.contentSecondary),
      ),
      child,
    ],
  );
}

class _Book extends StatelessWidget {
  const _Book();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: EdgeInsets.all(context.spacing.space4),
      child: Text(
        "The Lost Village",
        style: Theme.of(context).textTheme.titleSmall,
      ),
    ),
  );
}
