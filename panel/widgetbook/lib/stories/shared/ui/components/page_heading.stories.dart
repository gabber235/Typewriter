import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// The heading of a page, and the titles of the parts below it. Everything
/// glides when something comes beside the heading or its words get longer.
@widgetbook.UseCase(
  name: "Headings",
  type: PageHeading,
  path: "Building blocks/Colors and text",
)
Widget pageHeadingUseCase(BuildContext context) => Story(
  const [],
  at: PanelLocation.component(
    Switched(
      states: const [
        "Short",
        "Long description",
        "Something beside it",
        "Something below it",
        "All of it",
      ],
      builder: (context, state) => Align(
        alignment: Alignment.topLeft,
        child: _Page(
          long: state == 1 || state == 4,
          beside: state == 2 || state == 4,
          below: state == 3 || state == 4,
        ),
      ),
    ),
  ),
);

class _Page extends StatelessWidget {
  const _Page({required this.long, required this.beside, required this.below});

  final bool long;
  final bool beside;
  final bool below;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeading(
          title: "Library",
          subtext: long
              ? "Browse books containing your quests, dialogues, and "
                    "cinematics. Search by title or tag, organize related "
                    "content, then open a book to continue editing its pages."
              : "Books of this Realm",
          trailing: beside ? const Text("4 need attention") : null,
          below: below ? const Text("Quests, dialogues, cinematics") : null,
        ),
        Padding(
          padding: EdgeInsets.all(context.spacing.space6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: context.spacing.space6,
              children: [
                for (final (title, hint) in const [
                  ("Name", "The name on the cover"),
                  (
                    "What players read when they open the book for the first "
                        "time in this Realm",
                    "A few words",
                  ),
                ])
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: context.spacing.space3,
                    children: [
                      SectionTitle(title: title),
                      EditorTextField(
                        semanticLabel: title,
                        look: FieldLook(hint: hint),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
