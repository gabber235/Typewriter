import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The buttons for a little less and a little more, which show once a person
/// turns to the field. At the end of what is allowed one of them stops working.
@widgetbook.UseCase(
  name: "Less and more",
  type: StepButtons,
  path: "Building blocks/Text fields",
)
Widget stepButtonsUseCase(BuildContext context) {
  final most = context.knobs.int.slider(
    label: "Most",
    initialValue: 5,
    min: 1,
    max: 64,
  );
  final narrow = context.knobs.boolean(label: "In a small field");
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: narrow ? 80 : 180,
        child: HookBuilder(
          builder: (context) {
            final amount = useState(3);
            final shown = min(amount.value, most);
            return SteppedField(
              child: Well(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space2,
                    vertical: context.spacing.space1,
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text("$shown")),
                      StepButtons(
                        onLess: shown > 1
                            ? () => amount.value = shown - 1
                            : null,
                        onMore: shown < most
                            ? () => amount.value = shown + 1
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}
