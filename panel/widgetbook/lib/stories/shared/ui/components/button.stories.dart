import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The buttons of the panel where they are used: a page, a dialog, a row, a
/// toolbar and things with a color of their own. Every press takes a moment,
/// then succeeds or fails.
@widgetbook.UseCase(
  name: "Button",
  type: Button,
  path: "Building blocks/Buttons",
)
Widget buttonUseCase(BuildContext context) {
  final fails = context.knobs.boolean(label: "Fails", initialValue: false);
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  Future<void> run() async {
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    if (fails) {
      throw const ApiException(
        code: 500,
        message: "The server refused the request",
      );
    }
  }

  return Story(
    const [],
    // Turned to fail, the first button shows at once how that looks.
    presses: [if (fails && enabled) Press.on("Publish")],
    at: PanelLocation.component(
      // A width of its own, so a button that changes its width moves only the
      // ones after it.
      SizedBox(width: 780, child: _Buttons(onPressed: enabled ? run : null)),
    ),
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.onPressed});

  final Future<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      padding: EdgeInsets.all(context.spacing.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space8,
        children: [
          for (final size in ButtonSize.values.reversed)
            _Group(
              title: switch (size) {
                ButtonSize.large => "Large, for what a page is about",
                ButtonSize.medium => "Medium, for most places",
                ButtonSize.small => "Small, inside rows and headers",
              },
              children: [
                Button(
                  label: "Publish",
                  busyLabel: "Publishing",
                  doneLabel: "Published",
                  icon: const Icon(Icons.rocket_launch_rounded),
                  strength: ButtonStrength.solid,
                  size: size,
                  onPressed: onPressed,
                ),
                Button(
                  label: "New book",
                  busyLabel: "Creating",
                  icon: const Icon(Icons.add_rounded),
                  size: size,
                  command: ItemCommands.create,
                  onPressed: onPressed,
                ),
                Button(
                  label: "Copy code",
                  busyLabel: "Copying",
                  doneLabel: "Copied",
                  size: size,
                  onPressed: onPressed,
                ),
                Button(
                  label: "Cancel",
                  strength: ButtonStrength.plain,
                  size: size,
                  onPressed: onPressed,
                ),
                for (final (label, icon) in [
                  ("Refresh", Icons.refresh_rounded),
                  ("More", Icons.more_horiz_rounded),
                ])
                  Button.icon(
                    label: label,
                    icon: Icon(icon),
                    size: size,
                    onPressed: onPressed,
                  ),
              ],
            ),
          for (final strength in [ButtonStrength.solid, ButtonStrength.soft])
            _Group(
              title: strength == ButtonStrength.solid
                  ? "In the color of what it is about"
                  : "The same colors, softer",
              children: [
                for (final (label, icon, color) in [
                  (
                    "Open book",
                    Icons.menu_book_rounded,
                    const Color(0xff3f51b5),
                  ),
                  ("Add quest", Icons.flag_rounded, const Color(0xff009688)),
                  ("Follow Ada", Icons.person_rounded, colors.success),
                  ("Unbind", Icons.link_off_rounded, colors.warning),
                  ("Delete", Icons.delete_rounded, colors.danger),
                ])
                  Button(
                    label: label,
                    icon: Icon(icon),
                    color: color,
                    strength: strength,
                    onPressed: onPressed,
                  ),
              ],
            ),
          _Dialog(onPressed: onPressed),
        ],
      ),
    );
  }
}

/// Buttons for what cannot be undone. A click only says what holding does.
@widgetbook.UseCase(
  name: "Hold to confirm",
  type: Button,
  path: "Building blocks/Buttons",
)
Widget holdButtonUseCase(BuildContext context) {
  final fails = context.knobs.boolean(label: "Fails", initialValue: false);
  final enabled = context.knobs.boolean(label: "Enabled", initialValue: true);
  Future<void> run() async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (fails) {
      throw const ApiException(
        code: 500,
        message: "The server refused the request",
      );
    }
  }

  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 780,
        child: _HoldButtons(onPressed: enabled ? run : null),
      ),
    ),
  );
}

class _HoldButtons extends HookWidget {
  const _HoldButtons({required this.onPressed});

  final Future<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Opens with the hint of a press that was too short.
    final tapped = useButtonController();
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) tapped.press();
      });
      return null;
    }, const []);
    const removeAda = ButtonHold.heavy("Ada loses access straight away.");
    return SingleChildScrollView(
      padding: EdgeInsets.all(context.spacing.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space8,
        children: [
          _Group(
            title: "The more is lost, the longer it takes",
            children: [
              for (final (label, busy, done, icon, hold) in [
                (
                  "Discard draft",
                  "Discarding",
                  "Discarded",
                  Icons.undo_rounded,
                  const ButtonHold.light("Your 4 changes are gone."),
                ),
                (
                  "Remove Ada",
                  "Removing",
                  "Removed",
                  Icons.person_remove_rounded,
                  removeAda,
                ),
                (
                  "Delete realm",
                  "Deleting",
                  "Deleted",
                  Icons.delete_forever_rounded,
                  const ButtonHold.permanent(
                    "All 12 books in it are deleted for everyone.",
                  ),
                ),
              ])
                Button(
                  label: label,
                  busyLabel: busy,
                  doneLabel: done,
                  icon: Icon(icon),
                  color: colors.danger,
                  hold: hold,
                  controller: hold == removeAda ? tapped : null,
                  onPressed: onPressed,
                ),
            ],
          ),
          _Group(
            title: "Every strength, size and color",
            children: [
              for (final (strength, size, color) in [
                (ButtonStrength.solid, ButtonSize.large, colors.danger),
                (ButtonStrength.solid, ButtonSize.medium, colors.danger),
                (ButtonStrength.soft, ButtonSize.medium, colors.warning),
                (ButtonStrength.plain, ButtonSize.medium, colors.danger),
                (ButtonStrength.soft, ButtonSize.small, null),
              ])
                Button(
                  label: "Decline",
                  busyLabel: "Declining",
                  doneLabel: "Declined",
                  strength: strength,
                  size: size,
                  color: color,
                  hold: const ButtonHold.heavy("Ada has to ask again."),
                  onPressed: onPressed,
                ),
            ],
          ),
          _Group(
            title: "In a row, with only an icon",
            children: [
              SizedBox(
                width: 420,
                child: Row(
                  children: [
                    const Expanded(child: Text("Ada Lovelace")),
                    Button.icon(
                      label: "Copy email",
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: onPressed,
                    ),
                    Button.icon(
                      label: "Remove Ada",
                      icon: const Icon(Icons.person_remove_rounded),
                      color: colors.danger,
                      hold: removeAda,
                      onPressed: onPressed,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: context.spacing.space3,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: context.colors.contentSecondary),
      ),
      Wrap(
        spacing: context.spacing.space3,
        runSpacing: context.spacing.space3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    ],
  );
}

class _Dialog extends StatelessWidget {
  const _Dialog({required this.onPressed});

  final Future<void> Function()? onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: context.colors.surfaceRaised,
    borderRadius: context.shapes.largeBorderRadius,
    elevation: 6,
    child: Padding(
      padding: EdgeInsets.all(context.spacing.space6),
      child: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Delete The Lost Village?",
              style: Theme.of(context).textTheme.titleLarge,
            ),
            SizedBox(height: context.spacing.space2),
            const Text("Its three pages go with it."),
            SizedBox(height: context.spacing.space6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: context.spacing.space2,
              children: [
                Button(
                  label: "Keep it",
                  strength: ButtonStrength.plain,
                  onPressed: onPressed,
                ),
                Button(
                  label: "Delete book",
                  busyLabel: "Deleting",
                  icon: const Icon(Icons.delete_rounded),
                  color: context.colors.danger,
                  strength: ButtonStrength.solid,
                  onPressed: onPressed,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
