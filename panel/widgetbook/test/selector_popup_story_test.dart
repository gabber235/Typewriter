import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/shared/selectables/presentation/selector_popup.stories.dart";

import "support/stories.dart";

void main() {
  for (final MapEntry(key: name, value: loads) in {
    "a known selection": "false",
    "a loaded selection": "true",
  }.entries) {
    testWidgets(
      "with $name the popup searches by section and the button shows the chosen "
      "book",
      (tester) async {
        final panel = await tester.pumpStory(
          selectorPopupUseCase,
          knobs: {"Loads its selection": loads},
        );

        expect(panel.shows("Main story"), isTrue);
        expect(panel.shows("Side quests"), isTrue);

        await tester.typeInStory("Search books", "merchant");
        expect(panel.shows("Main story"), isFalse);
        expect(panel.shows("Fishing contest"), isFalse);

        await panel.tapOn(find.text("The wandering merchant"));
        expect(panel.shows("Side quests"), isFalse);
        expect(panel.shows("The wandering merchant"), isTrue);
        expect(panel.shows("The lost lantern"), isFalse);
      },
    );
  }

  testWidgets("the selector opens from the keyboard", (tester) async {
    final panel = await tester.pumpStory(
      selectorPopupUseCase,
      knobs: {"Open": "false"},
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await panel.settle();

    expect(panel.shows("Main story"), isTrue);
  });

  testWidgets("a search without matches says so", (tester) async {
    final panel = await tester.pumpStory(selectorPopupUseCase);

    await tester.typeInStory("Search books", "dragon");

    expect(panel.shows("Nothing matches “dragon”"), isTrue);
  });

  testWidgets("loading and failing choices offer no books, and only a "
      "failure says why", (tester) async {
    final failed = await tester.pumpStory(
      selectorPopupUseCase,
      knobs: {"Choices": "Failed"},
    );
    expect(find.textContaining("did not return its books"), findsOneWidget);
    expect(failed.shows("The lost lantern"), isFalse);

    final loading = await tester.pumpStory(
      selectorPopupUseCase,
      knobs: {"Choices": "Loading"},
    );
    expect(loading.shows("The lost lantern"), isFalse);
    expect(find.textContaining("did not return its books"), findsNothing);
  });
}
