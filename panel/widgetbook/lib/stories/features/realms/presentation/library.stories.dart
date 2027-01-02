import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/libraries.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_story.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// The library on the first day, with a few books and after years, when a page
/// has a problem. Search, sort, put a book somewhere else, open one and come
/// back.
@widgetbook.UseCase(
  name: "Library",
  type: ResourceShelf,
  path: "Library and pages/Realm",
)
Widget libraryUseCase(BuildContext context) {
  final books = context.knobs.object.segmented(
    label: "Books",
    options: const ["None", "3", "150"],
    initialOption: "3",
  );
  return realmStory(
    context,
    realm: libraryOf(int.tryParse(books) ?? 0),
    traits: [
      if (books == "150")
        publication(
          publicationObservation(
            publicationBlockedBy(const [
              "A title is required",
            ], resource: "page:0:0"),
          ),
        ),
    ],
    target: SurfaceTarget.resource(routed: exampleLibraryId),
  );
}

/// A book with its pages beside it. Everything in the tree is real: filter
/// it, rename, drag, make pages and take it all back. An extension can put the
/// same tree among its own content.
@widgetbook.UseCase(
  name: "Inside a book",
  type: ResourceTree,
  path: "Library and pages/Realm",
)
Widget insideBookUseCase(BuildContext context) {
  const inContent = "In the content of an extension";
  final place = context.knobs.object.segmented(
    label: "The tree",
    options: const ["Beside the page", "Beside the book itself", inContent],
    initialOption: "Beside the page",
  );
  if (place == inContent) {
    return _treeInContent(
      hasPages: context.knobs.boolean(label: "Has pages", initialValue: true),
    );
  }
  final size = context.knobs.object.dropdown(
    label: "Book",
    options: _books.keys.toList(),
    initialOption: _books.keys.first,
  );
  final onBook = place == "Beside the book itself";
  final problems = context.knobs.boolean(label: "Problems");
  final doing = context.knobs.object.dropdown(
    label: "At the start",
    options: const [
      "Nothing",
      "Points at a line",
      "Names a chapter",
      "Looks for the page before",
    ],
    initialOption: "Nothing",
  );
  return realmStory(
    context,
    realm: _books[size],
    presses: (_) => switch (doing) {
      "Points at a line" => pressesInSidebar(context, [
        Press.resting<ResourceTree>(from: 60),
      ]),
      "Names a chapter" => pressesInSidebar(context, [
        Press.on("Harbour"),
        Press.key(LogicalKeyboardKey.f2),
      ]),
      "Looks for the page before" => [
        // The sheet with the pages stays over everything on a phone.
        if (StoryWindow.of(context) != StoryWindow.phone) Press.on("Market"),
        Press.on("Opened last"),
      ],
      _ => const [],
    },
    traits: [
      if (problems && size != "No pages yet")
        publication(
          publicationObservation(
            publicationBlockedBy([
              "A title is required",
              "The speaker is missing",
            ], resource: openPage.value),
          ),
        ),
    ],
    target: SurfaceTarget.resource(
      routed: onBook || size == "No pages yet" ? openBook : openPage,
    ),
  );
}

/// The tree that an extension puts among its own content, such as the chapters
/// of a book in an overview.
Widget _treeInContent({required bool hasPages}) => Story(
  [
    signedIn(ada, organization: acme),
    if (hasPages) everydayBook else emptyBook,
    RealmIsOpen(showcaseScope),
  ],
  at: PanelLocation.component(
    Center(
      child: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: AuthoredResourceNavigator(
            scope: showcaseScope,
            resource: openBook,
            routedResource: hasPages ? openPage : null,
          ),
        ),
      ),
    ),
  ),
);

final _books = {
  "Everyday": everydayBook,
  "Ten levels deep": deepBook,
  "Two thousand pages": hugeBook,
  "No pages yet": emptyBook,
};
