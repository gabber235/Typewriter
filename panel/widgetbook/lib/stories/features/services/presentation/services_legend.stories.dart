import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// The words of the services page, each with a card that teaches it.
///
/// Point at one, go to it with Tab or press it. The card stays open from one
/// word to the next, and the picture lights the part the word is about. Every
/// page can teach its words this way.
@widgetbook.UseCase(
  name: "Words that teach",
  type: TaughtTerms,
  path: "Building blocks/Tooltips",
)
Widget taughtTermsUseCase(BuildContext context) => Story(
  const [],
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

/// The card of one word: the four kinds of services as one picture, with the
/// part the word is about lit. It stands still with reduced motion.
@widgetbook.UseCase(
  name: "Card that teaches",
  type: TeachingCard,
  path: "Building blocks/Tooltips",
)
Widget teachingCardUseCase(BuildContext context) {
  final lit = context.knobs.object.dropdown(
    label: "Word",
    options: ServiceKind.values,
    labelBuilder: (kind) => kind.label,
  );
  return Story(
    const [],
    at: PanelLocation.component(
      Center(
        child: TeachingCard(
          terms: ServicesLegend.terms,
          current: lit.index,
          picture: ServicesPicture(lit: lit),
        ),
      ),
    ),
  );
}
