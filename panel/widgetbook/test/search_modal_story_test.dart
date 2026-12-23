import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/search/presentation/search_modal.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("a ready source lists its results once the search answers", (
    tester,
  ) async {
    final panel = await tester.pumpStory(searchModalDirectUseCase);

    expect(panel.search.result("Story book").isShown, isTrue);
    expect(panel.search.result("Quest").isShown, isTrue);
  });

  testWidgets("a failing source tells the user the search failed", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      searchModalDirectUseCase,
      knobs: {"Source state": "error"},
    );

    expect(panel.shows("Search source failed"), isTrue);
  });

  testWidgets("a source without data shows no results", (tester) async {
    final panel = await tester.pumpStory(
      searchModalDirectUseCase,
      knobs: {"Has data": "false"},
    );

    expect(panel.search.result("Story book").isShown, isFalse);
  });

  testWidgets("a changed order waits, and asking for it keeps the query and "
      "the results that match it", (tester) async {
    final panel = await tester.pumpStory(
      searchModalRealmUseCase,
      knobs: {"Resources": "Order changes"},
    );
    await panel.queryBar.type("quest");
    await tester.runStory(duration: searchOrderChangesAfter);
    expect(panel.shows("(8)"), isTrue);
    final moved = panel.search.result("Zzyzx Road quest");
    final before = moved.rect.top;

    await panel.tapOn(find.widgetWithText(TextButton, searchNewOrderLabel));

    expect(find.text(searchNewOrderLabel), findsNothing);
    expect(panel.shows("(8)"), isTrue);
    expect(panel.queryBar.text, "quest");
    expect(moved.rect.top, greaterThan(before));
  });

  testWidgets("more resources than are loaded count in full", (tester) async {
    final panel = await tester.pumpStory(
      searchModalRealmUseCase,
      knobs: {"Resources": "More than is loaded"},
    );
    await panel.queryBar.type("quest");
    await tester.runStory(duration: const Duration(seconds: 3));

    expect(
      tester.widget<Text>(find.textContaining(RegExp(r"^\(\d+\)$"))).data,
      "(240)",
    );
  });
}
