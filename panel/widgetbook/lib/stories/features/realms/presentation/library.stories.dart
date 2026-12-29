import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/data/authoring/libraries.dart";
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
/// it, rename, drag, make pages and take it all back.
@widgetbook.UseCase(
  name: "Inside a book",
  type: ResourceTree,
  path: "Library and pages/Realm",
)
Widget insideBookUseCase(BuildContext context) {
  final size = context.knobs.object.dropdown(
    label: "Book",
    options: _books.keys.toList(),
    initialOption: _books.keys.first,
  );
  final onBook = context.knobs.boolean(label: "On the book itself");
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
        ...pressesInSidebar(context, [Press.on("Market")]),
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

/// The tree that an extension puts among its own content, such as the chapters of
/// a book in an overview. The tree beside an open book is the one above.
@widgetbook.UseCase(
  name: "A tree in other content",
  type: AuthoredResourceNavigator,
  path: "Library and pages/Realm",
)
Widget treeInContentUseCase(BuildContext context) {
  final empty = context.knobs.boolean(label: "No pages yet");
  return Story(
    [
      signedIn(ada, organization: acme),
      if (empty) emptyBook else everydayBook,
      const _RealmIsOpen(),
    ],
    at: PanelLocation.component(
      Center(
        child: SizedBox(
          width: 320,
          child: SingleChildScrollView(
            child: AuthoredResourceNavigator(
              scope: showcaseScope,
              resource: openBook,
              routedResource: empty ? null : openPage,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Has the showcase Realm open without a page around it, so that what a story
/// shows on its own can be dragged and changed like in the panel.
final class _RealmIsOpen extends Trait {
  const _RealmIsOpen();

  @override
  Slot get slot => const Slot("the Realm a component stands in");

  @override
  String get description => "the showcase Realm is open";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    selectedAuthoringScopeProvider.overrideWithValue(showcaseScope),
  );
}

final _books = {
  "Everyday": everydayBook,
  "Ten levels deep": deepBook,
  "Two thousand pages": hugeBook,
  "No pages yet": emptyBook,
};
