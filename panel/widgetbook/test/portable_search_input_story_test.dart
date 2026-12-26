import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/editors/presentation/portable_search_input.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("choosing a reward from the search binds it as the value", (
    tester,
  ) async {
    final panel = await tester.pumpStory(authoredSearchInputUseCase);
    expect(panel.shows("Coin reward"), isTrue);

    await tester.tapAt(tester.getCenter(find.text("Experience reward")));
    await tester.runStory();

    expect(panel.shows("Experience reward"), isTrue);
    expect(panel.shows("Coin reward"), isFalse);
  });

  testWidgets("a search without choices says nothing matches", (tester) async {
    final panel = await tester.pumpStory(
      authoredSearchInputUseCase,
      knobs: {"Choices": "None"},
    );

    expect(panel.shows("No matching rewards"), isTrue);
  });

  testWidgets("the query narrows the rewards", (tester) async {
    final panel = await tester.pumpStory(authoredSearchInputUseCase);
    expect(panel.shows("Search with the keyboard or select a result"), isFalse);

    await panel.searchInput.query.type("EXP");
    await tester.runStory();
    expect(panel.shows("Experience reward"), isTrue);
    expect(panel.shows("Coin reward"), isFalse);

    await panel.searchInput.query.type("map");
    await tester.runStory();
    expect(panel.shows("Experience reward"), isFalse);
    expect(panel.shows("No matching rewards"), isTrue);
  });
}
