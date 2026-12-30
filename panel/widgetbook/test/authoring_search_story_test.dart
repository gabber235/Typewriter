import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/authoring/search/presentation/authoring_search_result_items.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("a Book result names its tags", (tester) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"Kind": "Book"},
    );

    expect(panel.shows("Main Quest"), isTrue);
    expect(panel.shows("Quest tag"), isTrue);
  });

  testWidgets("a Page result names its type, Book and chapter", (tester) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"Kind": "Page"},
    );

    expect(panel.shows("Meet the Mayor"), isTrue);
    expect(panel.shows("Dialogue page"), isTrue);
    expect(panel.shows("Main Quest"), isTrue);
    expect(panel.shows("Village"), isTrue);
  });

  for (final dark in [false, true]) {
    for (final density in SearchResultDensity.values) {
      testWidgets("the location tags of a ${dark ? "dark" : "light"} "
          "${density.name} Page result stay readable tints in every state", (
        tester,
      ) async {
        for (final focused in [false, true]) {
          await tester.pumpWidget(const SizedBox.shrink());
          final panel = await tester.pumpStory(
            authoringSearchResultUseCase,
            dark: dark,
            knobs: {
              "Kind": "Page",
              "Density": density.name,
              "Focused": "$focused",
            },
          );
          for (final selected in [false, true]) {
            if (selected) {
              await panel.tapOn(find.text("Meet the Mayor"));
              await tester.runStory();
            }
            final row = Surface.colorOf(
              tester.element(find.text("Meet the Mayor")),
            );
            for (final tag in ["Main Quest", "Village"]) {
              final reason = "$tag, focused $focused, selected $selected";
              final label = tester.paragraphOf(tag);
              final fill = Surface.colorOf(tester.element(find.text(tag)));

              expect(
                wcagContrast(label.text.style!.color!, fill),
                greaterThanOrEqualTo(4.5),
                reason: reason,
              );
              expect(fill, isNot(row), reason: reason);
              expect(wcagContrast(fill, row), lessThan(2), reason: reason);
              expect(
                label.scaledFontSize,
                greaterThanOrEqualTo(12),
                reason: reason,
              );
            }
          }
        }
      });
    }
  }

  testWidgets("an Element result follows a renamed Book", (tester) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"Kind": "Element", "Book title": "The Coast"},
    );

    expect(panel.shows("Mayor greeting"), isTrue);
    expect(panel.shows("Speaker"), isTrue);
    expect(panel.shows("Meet the Mayor"), isTrue);
    expect(panel.shows("The Coast"), isTrue);
    expect(panel.shows("Main Quest"), isFalse);
  });

  testWidgets("opened from its Page, an Element result leaves out the "
      "location the user is already in", (tester) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"Kind": "Element", "Opened from": "The Page"},
    );

    expect(panel.shows("Mayor greeting"), isTrue);
    expect(panel.shows("Meet the Mayor"), isFalse);
    expect(panel.shows("Village"), isFalse);
  });

  testWidgets("a Book whose tag is gone says the tag is unavailable", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"Kind": "Book", "State": "Missing tag", "Width": "240"},
    );

    expect(panel.shows("Unavailable tag"), isTrue);
  });

  testWidgets("a removed resource keeps its row as unavailable", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"State": "Removed"},
    );

    expect(panel.shows("Removed resource"), isTrue);
    expect(panel.shows("Unavailable"), isTrue);
  });

  testWidgets("a result without one clear presentation says why", (
    tester,
  ) async {
    var panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"State": "Ambiguous presentation"},
    );
    expect(panel.shows("Meet the Mayor"), isTrue);
    expect(panel.shows("The search result presentation is ambiguous"), isTrue);

    panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {"State": "Unavailable presentation"},
    );
    expect(panel.shows("Meet the Mayor"), isTrue);
    expect(
      panel.shows("The search result presentation is unavailable"),
      isTrue,
    );
  });

  testWidgets("clicking a result selects it", (tester) async {
    final panel = await tester.pumpStory(
      authoringSearchResultUseCase,
      knobs: {},
    );
    final row = find.text("Meet the Mayor");
    expect(tester.getSemantics(row), isNot(isSemantics(isSelected: true)));

    await panel.tapOn(row);

    expect(tester.getSemantics(row), isSemantics(isSelected: true));
  });

  testWidgets("narrow compact results lay out every kind", (tester) async {
    for (final kind in ["Book", "Tag", "Page", "Element"]) {
      await tester.pumpStory(
        authoringSearchResultUseCase,
        knobs: {"Kind": kind, "Density": "compact", "Width": "240"},
      );
      expect(tester.takeException(), isNull, reason: kind);
    }
  });

  testWidgets("a creation result names the type and why it is unavailable", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      authoringCreationResultUseCase,
      knobs: {"Unavailable": "true"},
    );

    expect(panel.shows("Dialogue page"), isTrue);
    expect(panel.shows("The Realm is read only"), isTrue);
  });
}
