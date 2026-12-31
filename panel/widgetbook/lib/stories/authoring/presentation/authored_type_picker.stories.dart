import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/showcase.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/authored_resource_editor.stories.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Choosing the type of a new page.
///
/// The question comes up when a page is created in a book. So the story shows
/// a book without pages and presses its button for a new one.
@widgetbook.UseCase(
  name: "Page type picker",
  type: PaletteContent,
  path: "Search/Pickers",
)
Widget authoredTypePickerUseCase(BuildContext context) => Story(
  [
    signedIn(ada, organization: acme),
    realm(
      books: [showcaseBook.copyWith(tagIds: const [])],
      catalog: libraryCatalog(
        pageKinds: const {
          "Sequence": "Entries that follow each other",
          "Static": "Entries other pages use",
          "Scene": "A cinematic on a timeline",
          "Manifest": "Entries that are always active",
        },
      ),
    ),
  ],
  presses: context.knobs.startsOpen([Press.on("New page")]),
  at: PanelLocation.route(
    const RealmRouteTree().surface(
      showcaseScope,
      SurfaceTarget.resource(routed: showcaseBook.bookId),
    ),
  ),
);

/// Choosing any type, the way the type of an input is chosen.
@widgetbook.UseCase(
  name: "Any type picker",
  type: PaletteContent,
  path: "Search/Pickers",
)
Widget typeUsePickerUseCase(BuildContext context) =>
    Story(const [], at: PanelLocation.component(const _AnyTypePicker()));

class _AnyTypePicker extends HookWidget {
  const _AnyTypePicker();

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        unawaited(
          showTypeUsePicker(
            context,
            title: "Choose a type",
            catalog: messageFixture().draft.toDocument().catalog,
          ),
        );
      });
      return null;
    }, const []);
    return const SizedBox.shrink();
  }
}
