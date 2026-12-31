import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Scroll all the way down and press the button. What is below it goes, and the
/// button stays under the pointer.
@widgetbook.UseCase(
  name: "A control stays under the pointer",
  type: SteadyPlace,
  path: "Building blocks/Motion",
)
Widget steadyPlaceStory(BuildContext context) =>
    const Story([], at: PanelLocation.component(_ShorterContent()));

class _ShorterContent extends HookWidget {
  const _ShorterContent();

  @override
  Widget build(BuildContext context) {
    final long = useState(true);
    return Center(
      child: SizedBox(
        width: 320,
        height: 360,
        child: SingleChildScrollView(
          child: SteadyPlace(
            subject: null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 300),
                Builder(
                  builder: (context) => Button(
                    label: long.value
                        ? "Take away what is below"
                        : "Bring back",
                    onPressed: () {
                      SteadyPlace.hold(context);
                      long.value = !long.value;
                    },
                  ),
                ),
                ChangingSize(
                  duration: const Duration(milliseconds: 220),
                  alignment: AlignmentDirectional.topStart,
                  child: SizedBox(
                    height: long.value ? 260 : 20,
                    child: const Center(child: Text("What is below")),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
