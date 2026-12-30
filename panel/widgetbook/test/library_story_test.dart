import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/library.stories.dart";

import "support/stories.dart";

void main() {
  for (final MapEntry(key: book, value: shown) in {
    "Everyday": "A stranger at the well",
    "Ten levels deep": "A stranger at the well",
    "Two thousand pages": "Talk to the smith 92",
  }.entries) {
    testWidgets("the book $book shows its open page in the tree", (
      tester,
    ) async {
      await tester.pumpStory(insideBookUseCase, knobs: {"Book": book});

      expect(
        find.descendant(
          of: find.byType(ResourceTree),
          matching: find.text(shown, findRichText: true),
        ),
        findsWidgets,
      );
      await tester.runStory();
    });
  }

  testWidgets("a library of 150 books can be searched, one of 3 needs no "
      "search", (tester) async {
    await tester.pumpStory(libraryUseCase, knobs: {"Books": "150"});
    expect(find.text("Find here"), findsOneWidget);

    await tester.pumpStory(libraryUseCase, knobs: {"Books": "3"});
    expect(find.text("Find here"), findsNothing);
    await tester.runStory();
  });
}
