import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What the panel tells at the thing you just touched. Two show with
/// the story: one at a button, and one about something that is gone.
///
/// Rest the pointer on a notice to stop its time. Click somewhere else and it
/// is out of your way: it leaves, or waits in the corner while you can still
/// undo it. The two buttons on the right tell about something that is no longer
/// on screen.
@widgetbook.UseCase(
  name: "Notices",
  type: NoticeBoard,
  path: "Building blocks/Messages",
)
Widget noticesUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Notices()));

class _Notices extends HookWidget {
  const _Notices();

  @override
  Widget build(BuildContext context) {
    final step = useMemoized(GlobalKey.new);
    final filled = useRef(0);

    void fill() {
      final place = "step ${++filled.value}";
      final here = Notices.of(step.currentContext!);
      here.done("Filled $place", undo: () => here.done("Took back $place"));
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Notices.of(context).problem("The harbor is no longer available");
        fill();
      });
      return null;
    }, const []);

    return Center(
      child: Wrap(
        spacing: context.spacing.space2,
        runSpacing: context.spacing.space2,
        alignment: WrapAlignment.center,
        children: [
          Button(key: step, label: "Fill a step", onPressed: fill),
          _Told("Copy a join code", (here) => here.done("Join code copied")),
          _Told(
            "Undo too late",
            (here) =>
                here.problem("Someone else changed this step after you did"),
          ),
          Button(
            label: "Finish in the background",
            onPressed: () => Notices.of(context).done(
              "Filled the last step",
              undo: () => Notices.of(context).done("Took back the last step"),
            ),
          ),
          Button(
            label: "Lose the organization",
            onPressed: () => Notices.of(context).problem(
              "The organization could not be opened because your membership "
              "ended while this page was loading",
            ),
          ),
        ],
      ),
    );
  }
}

/// A button that tells something about itself.
class _Told extends StatelessWidget {
  const _Told(this.label, this.tell);

  final String label;
  final ValueChanged<Teller> tell;

  @override
  Widget build(BuildContext context) =>
      Button(label: label, onPressed: () => tell(Notices.of(context)));
}
