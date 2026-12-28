import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// A [PageHeading] with a short or a long description, and with something
/// beside its title and below its words. Everything glides when one of them
/// changes.
@widgetbook.UseCase(
  name: "Page heading",
  type: PageHeading,
  path: "Building blocks/Headings",
)
Widget pageHeadingUseCase(BuildContext context) {
  final long = context.knobs.boolean(label: "Long description");
  final beside = context.knobs.boolean(label: "Something beside the title");
  final below = context.knobs.boolean(label: "Something below");
  return Story(
    const [],
    at: PanelLocation.component(
      Align(
        alignment: Alignment.topLeft,
        child: PageHeading(
          title: "Library",
          subtext: long
              ? "Browse books containing your quests, dialogues, and "
                    "cinematics. Search by title or tag, organize related "
                    "content, then open a book to continue editing its pages."
              : "Books of this Realm",
          trailing: beside ? const Text("4 need attention") : null,
          below: below ? const Text("Quests, dialogues, cinematics") : null,
        ),
      ),
    ),
  );
}
