import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Asynchronous states a selector can be opened from.
enum SelectorStoryState { loaded, loading, failed }

@widgetbook.UseCase(
  name: "Selector popup",
  type: SelectorPopup,
  path: "Building blocks/Choices",
)
Widget selectorPopupUseCase(BuildContext context) {
  final state = context.knobs.object.dropdown(
    label: "Choices",
    options: SelectorStoryState.values,
    initialOption: SelectorStoryState.loaded,
    labelBuilder: (state) => state.name.formatted,
  );
  final longNames = context.knobs.boolean(label: "Long names");
  final withSelection = context.knobs.boolean(label: "Loads its selection");
  return Story(
    const [],
    presses: context.knobs.startsOpen([Press.first<SelectorPopupStory>()]),
    at: PanelLocation.component(
      SelectorPopupStory(
        state: state,
        longNames: longNames,
        withSelection: withSelection,
      ),
    ),
  );
}

/// One book offered by the story selector.
final class _StoryBook {
  const _StoryBook(this.id, this.title, this.section, this.color);

  final String id;
  final String title;
  final String section;
  final Color color;
}

const _books = [
  _StoryBook("main_story", "The lost lantern", "Main story", Colors.amber),
  _StoryBook("harbor", "Harbor at dawn", "Main story", Colors.blue),
  _StoryBook("fishing", "Fishing contest", "Side quests", Colors.teal),
  _StoryBook("merchant", "The wandering merchant", "Side quests", Colors.red),
];

/// Selects a book through the shared popup; its button shows the chosen book.
class SelectorPopupStory extends HookWidget {
  const SelectorPopupStory({
    this.state = SelectorStoryState.loaded,
    this.longNames = false,
    this.withSelection = false,
    super.key,
  });

  final SelectorStoryState state;
  final bool longNames;
  final bool withSelection;

  @override
  Widget build(BuildContext context) {
    final selected = useState<_StoryBook?>(_books.first);
    final books = [
      for (final book in _books)
        if (longNames)
          _StoryBook(
            book.id,
            "${book.title} and the chapter that keeps going",
            book.section,
            book.color,
          )
        else
          book,
    ];
    final items = switch (state) {
      SelectorStoryState.loaded => AsyncData(books),
      SelectorStoryState.loading => const AsyncLoading<List<_StoryBook>>(),
      SelectorStoryState.failed => AsyncError<List<_StoryBook>>(
        "The Realm did not return its books",
        StackTrace.empty,
      ),
    };
    Widget button(_StoryBook? current) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Icon(Icons.menu_book, size: 16, color: current?.color),
        Text(current?.title ?? "Select a book"),
        const Icon(Icons.expand_more, size: 16),
      ],
    );
    Widget content(
      List<_StoryBook> choices,
      _StoryBook? current,
      void Function(_StoryBook) onSelect,
    ) => _BookMenu(
      books: choices,
      selected: current ?? selected.value,
      onSelect: (book) {
        selected.value = books.firstWhere((item) => item.id == book.id);
        onSelect(book);
      },
    );
    return withSelection
        ? SelectorPopupWithSelection<_StoryBook>(
            itemsAsync: items,
            selectedAsync: AsyncData(
              books.firstWhereOrNull((book) => book.id == selected.value?.id),
            ),
            name: "books",
            buttonBuilder: button,
            contentBuilder: content,
          )
        : SelectorPopup<_StoryBook>(
            asyncValue: items,
            name: "books",
            buttonBuilder: (_) => button(selected.value),
            contentBuilder: content,
          );
  }
}

class _BookMenu extends StatelessWidget {
  const _BookMenu({
    required this.books,
    required this.selected,
    required this.onSelect,
  });

  final List<_StoryBook> books;
  final _StoryBook? selected;
  final void Function(_StoryBook) onSelect;

  @override
  Widget build(BuildContext context) => SelectorMenu(
    searchHint: "Search books",
    sections: [
      for (final section in books.groupListsBy((book) => book.section).entries)
        SelectorSection(
          title: section.key,
          entries: [
            for (final book in section.value)
              SelectorEntry(
                label: book.title,
                icon: Icon(Icons.menu_book, color: book.color),
                checked: book.id == selected?.id,
                onSelected: () => onSelect(book),
              ),
          ],
        ),
    ],
  );
}
