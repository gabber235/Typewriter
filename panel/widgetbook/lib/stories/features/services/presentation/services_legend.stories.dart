import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The words of the services page, each with a card that teaches it.
///
/// Point at one, go to it with Tab or press it. The card stays open from one
/// word to the next, and the picture lights the part the word is about. It
/// stands still with reduced motion. Every page can teach its words this way.
@widgetbook.UseCase(
  name: "Words that teach",
  type: TaughtTerms,
  path: "Building blocks/Tooltips and menus",
)
Widget taughtTermsUseCase(BuildContext context) {
  const none = "None";
  final word = context.knobs.object.segmented(
    label: "Open word",
    options: [for (final kind in ServiceKind.values) kind.label, none],
    initialOption: ServiceKind.values.first.label,
  );
  return Story(
    const [],
    presses: [if (word != none) Press.on(word, rests: true)],
    at: PanelLocation.component(
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: const PageHeading(
            title: "Services",
            subtext: servicesSummary,
            below: ServicesLegend(),
          ),
        ),
      ),
    ),
  );
}
