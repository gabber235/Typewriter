import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The small text that groups what is around it, on a form like the one that
/// joins or creates an organization: a [SectionTitle] above each part and a
/// [LabeledDivider] between the two alternatives.
@widgetbook.UseCase(
  name: "Section titles and dividers",
  type: SectionTitle,
  path: "Building blocks/Headings",
)
Widget sectionTitleUseCase(BuildContext context) {
  final long = context.knobs.boolean(label: "Long text");
  final width = context.knobs.double.slider(
    label: "Width",
    initialValue: 420,
    min: 240,
    max: 720,
  );
  return Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: width,
        child: Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space6,
            children: [
              _Section(
                title: long
                    ? "Join an organization with the code that one of its "
                          "administrators sent you"
                    : "Join with a code",
                child: FilledButton(
                  onPressed: () {},
                  child: const Text("Join organization"),
                ),
              ),
              const LabeledDivider(),
              _Section(
                title: "Start your own",
                child: OutlinedButton(
                  onPressed: () {},
                  child: const Text("Create organization"),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: context.spacing.space3,
    children: [
      SectionTitle(title: title),
      child,
    ],
  );
}
