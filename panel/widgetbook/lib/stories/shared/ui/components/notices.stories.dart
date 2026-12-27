import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What the panel tells at the bottom of the window, for things without a
/// button of their own on screen. The first one shows with the story.
///
/// Rest the pointer on a notice to keep it, swipe it down to be rid of it, and
/// press several buttons to see them make room for each other.
@widgetbook.UseCase(
  name: "Notices",
  type: NoticeBoard,
  path: "Building blocks/Messages",
)
Widget noticesUseCase(BuildContext context) => Story(
  context.knobs.traits("Window", {
    "Desktop": const [],
    "Compact": const [compact],
  }),
  at: const PanelLocation.component(_Notices()),
);

class _Notices extends HookWidget {
  const _Notices();

  @override
  Widget build(BuildContext context) {
    final notices = Notices.of(context);
    final filled = useRef(0);

    void fill() {
      final place = "step ${++filled.value}";
      notices.done(
        "Filled $place",
        undo: () => notices.done("Took back $place"),
      );
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => fill());
      return null;
    }, const []);

    return Center(
      child: Wrap(
        spacing: context.spacing.space2,
        runSpacing: context.spacing.space2,
        alignment: WrapAlignment.center,
        children: [
          Button(label: "Fill a step", onPressed: fill),
          Button(
            label: "Copy a join code",
            onPressed: () => notices.done("Join code copied"),
          ),
          Button(
            label: "Undo too late",
            onPressed: () =>
                notices.problem("Someone else changed this step after you did"),
          ),
          Button(
            label: "Lose the organization",
            onPressed: () => notices.problem(
              "The organization could not be opened because your membership "
              "ended while this page was loading",
            ),
          ),
        ],
      ),
    );
  }
}
