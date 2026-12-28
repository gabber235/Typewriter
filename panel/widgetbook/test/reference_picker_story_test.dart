import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/editors/presentation/reference_picker.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("a new page asks for its book, one there is or a new one", (
    tester,
  ) async {
    final panel = await tester.pumpStory(referencePickerUseCase);

    for (final book in ["The Lost Village", "Atlas of Echoes", "Create book"]) {
      expect(panel.search.result(book).isShown, isTrue, reason: book);
    }
    expect(panel.search.result("Quest").isShown, isFalse);

    await tester.tapInStory(
      find.descendant(
        of: find.byType(PaletteContent),
        matching: find.widgetWithText(SearchResultRow, "Atlas of Echoes"),
      ),
    );
    expect(panel.world.requireRealm.saves, hasLength(1));
  });

  testWidgets("an Entry joins the compatible current page without asking", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      resourceCreationFlowUseCase,
      knobs: {"Compatible current page": "true"},
    );

    await panel.tapOn(find.text("Create Entry"));

    await panel.eventually(
      () => expect(panel.world.requireRealm.saves, hasLength(1)),
    );
    expect(panel.search.result("Create Page").isShown, isFalse);
  });

  testWidgets("an Entry without a page creates its Page and Book on the way", (
    tester,
  ) async {
    final panel = await tester.pumpStory(resourceCreationFlowUseCase);

    await panel.tapOn(find.text("Create Entry"));
    await panel.search.result("Create Page").tap();
    expect(panel.world.requireRealm.saves, isEmpty);
    await panel.search.result("Create Book").tap();

    await panel.eventually(
      () => expect(panel.world.requireRealm.saves, hasLength(1)),
    );
  });
}
