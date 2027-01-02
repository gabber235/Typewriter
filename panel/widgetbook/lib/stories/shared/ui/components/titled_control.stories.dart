import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// A short control stands beside its name while there is room for both, and
/// below it where there is not. A long one always stands below.
@widgetbook.UseCase(
  name: "Name beside a field",
  type: TitledControl,
  path: "Inspector/Layout and text",
)
Widget titledControlUseCase(BuildContext context) {
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 348,
    min: 180,
    max: 640,
  );
  final long = context.knobs.boolean(label: "Long names");
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: width,
        child: HookBuilder(
          builder: (context) {
            final blocks = useState(true);
            final kind = useState("always");
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space4,
              children: [
                TitledControl(
                  title: Text(
                    long ? "Keep the block that was broken" : "Keep the block",
                  ),
                  beside: 48,
                  end: Button.icon(
                    label: "Use a formula",
                    size: ButtonSize.small,
                    icon: const Icon(Icons.functions_rounded),
                    onPressed: () {},
                  ),
                  control: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Switch(
                      value: blocks.value,
                      onChanged: (value) => blocks.value = value,
                    ),
                  ),
                ),
                TitledControl(
                  title: Text(long ? "When this one runs" : "Runs"),
                  beside: 200,
                  control: ChoiceBar<String>(
                    choices: const [
                      Choice(value: "always", label: "Always"),
                      Choice(value: "never", label: "Never"),
                    ],
                    selected: kind.value,
                    onSelected: (value) => kind.value = value,
                  ),
                ),
                TitledControl(
                  title: const Text("Message"),
                  control: Well(
                    child: Padding(
                      padding: EdgeInsets.all(context.spacing.space3),
                      child: const Text("The lamp went out again."),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
