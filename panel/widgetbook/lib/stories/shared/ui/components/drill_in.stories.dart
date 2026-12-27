import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// How the sidebar goes into a book and back out. Open a book, pick a page,
/// and go back: the pages slide, and the highlight glides to what is open.
/// Press quickly, also halfway a move.
@widgetbook.UseCase(
  name: "Going into a book",
  type: DrillIn,
  path: "Building blocks/Motion",
)
Widget drillInUseCase(BuildContext context) => const Story(
  [],
  at: PanelLocation.component(
    SizedBox(width: 248, height: 420, child: DrillInStory()),
  ),
);

const _books = {
  "The Lost Village": ["Arrival", "Market", "The old well", "Finale"],
  "Atlas of Echoes": ["Prologue", "Harbor"],
  "Night watch": ["First shift", "The lantern", "Dawn"],
};

class DrillInStory extends HookWidget {
  const DrillInStory({super.key});

  @override
  Widget build(BuildContext context) {
    final book = useState<String?>(null);
    final page = useState("");
    Widget list(List<Widget> rows) => GlidingSelection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
    return DrillIn(
      page: book.value ?? "books",
      depth: book.value == null ? 0 : 1,
      child: switch (book.value) {
        null => list([
          for (final name in _books.keys)
            NavigationRow(
              icon: const Icon(Icons.menu_book_rounded),
              label: name,
              onPressed: () {
                page.value = _books[name]!.first;
                book.value = name;
              },
            ),
        ]),
        final open => list([
          NavigationRow(
            icon: const Icon(Icons.arrow_back_rounded),
            label: "Library",
            onPressed: () => book.value = null,
          ),
          SizedBox(height: context.spacing.space3),
          for (final name in _books[open]!)
            NavigationRow(
              icon: const Icon(Icons.description_outlined),
              label: name,
              selected: page.value == name,
              onPressed: () => page.value = name,
            ),
        ]),
      },
    );
  }
}
