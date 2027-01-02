import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// What a field is for, behind the mark beside its name. Point at the name or
/// the mark to read it, tap the mark, or ask for it with the keyboard while the
/// field is in use.
@widgetbook.UseCase(
  name: "A name that explains itself",
  type: Explained,
  path: "Inspector/Layout and text",
)
Widget explainedUseCase(BuildContext context) {
  final long = context.knobs.boolean(label: "A long explanation");
  final about = long
      ? "Enter the minute, hour, day of month, month and day of week, "
            "separated by spaces. Use `*` for any value. `0 9 * * MON` means "
            "every Monday at 9 am."
      : "How often it comes back, such as `10m`.";
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 348,
        child: ExplainsByKey(
          explains: true,
          child: TitledControl(
            title: Explained(about: about, name: const Text("When")),
            control: EditorTextField(
              text: long ? "0 9 * * MON" : "10m",
              semanticLabel: "When",
            ),
          ),
        ),
      ),
    ),
  );
}
