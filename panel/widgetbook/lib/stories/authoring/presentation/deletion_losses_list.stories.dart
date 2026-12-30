import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What deleting an entry takes along. A long list ends with how many more
/// there are.
@widgetbook.UseCase(
  name: "What a delete takes along",
  type: DeletionLossesList,
  path: "Inspector/Actions",
)
Widget deletionLossesListStory(BuildContext context) {
  int count(String label, int initial) =>
      context.knobs.int.slider(label: label, initialValue: initial, max: 20);
  final links = count("Links", 3);
  final formulas = count("Formulas", 1);
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 420,
        child: DeletionLossesList(
          losses: DeletionLosses(
            links: [
              for (var index = 1; index <= links; index++)
                "Link from Guard $index to Smith",
            ],
            formulas: [
              for (var index = 1; index <= formulas; index++)
                "Link from Pay $index to Thanks, with a condition",
            ],
          ),
        ),
      ),
    ),
  );
}
