import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/real_inspectors.stories.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  Finder row(String page) => find.descendant(
    of: find.byType(PaletteContent),
    matching: find.widgetWithText(SearchResultRow, page),
  );

  testWidgets("each page shows once, and only two of one name say where they "
      "lie", (tester) async {
    await tester.pumpStory(
      choosingALinkUseCase,
      knobs: {"Opens": "The page of an element, with two of one name"},
      run: const Duration(seconds: 3),
    );

    final twins = row("Arrival at the quay");
    expect(twins, findsNWidgets(2));
    for (final chapter in ["The harbour", "The lighthouse"]) {
      expect(
        find.descendant(
          of: twins,
          matching: find.textContaining("› $chapter", findRichText: true),
        ),
        findsWidgets,
        reason: chapter,
      );
    }
    expect(row("Gifts and tolls"), findsOneWidget);
    expect(
      find.descendant(
        of: row("Gifts and tolls"),
        matching: find.textContaining("›", findRichText: true),
      ),
      findsNothing,
    );
  });

  testWidgets("a phone shows the whole place of two pages of one name", (
    tester,
  ) async {
    await tester.pumpStory(
      choosingALinkUseCase,
      knobs: {"Opens": "The page of an element, with two of one name"},
      window: const Size(390, 844),
    );
    // The fields are in a sheet that a person pulls up first.
    final fields = find
        .descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(CustomScrollView),
        )
        .first;
    await tester.dragFrom(
      tester.getRect(fields).topCenter + const Offset(0, 8),
      const Offset(0, -500),
    );
    await tester.runStory();
    await tester.tap(find.text("Configuration").hitTestable());
    await tester.runStory();
    final opener = find.byTooltip("Link something else").hitTestable();
    for (var pulls = 0; pulls < 25 && opener.evaluate().isEmpty; pulls++) {
      await tester.dragFrom(tester.getCenter(fields), const Offset(0, -120));
      await tester.runStory();
    }
    await tester.tap(opener);
    await tester.runStory(duration: const Duration(seconds: 2));

    final places = find.descendant(
      of: row("Arrival at the quay"),
      matching: find.textContaining("In The drowned lighthouse"),
    );
    expect(places, findsNWidgets(2));
    for (final place in places.evaluate()) {
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byWidget(place.widget),
          matching: find.byType(RichText),
        ),
      );
      expect(text.didExceedMaxLines, isFalse);
      expect(text.size.width, lessThan(390));
    }
  });

  testWidgets("a link that does not work where it stands says so", (
    tester,
  ) async {
    await tester.pumpStory(
      choosingALinkUseCase,
      knobs: {"Opens": "A link with nothing to choose"},
    );

    expect(find.text("Nothing to choose here"), findsOneWidget);
    expect(
      find.text("This link does not work inside Definition."),
      findsOneWidget,
    );
    expect(find.textContaining("failed"), findsNothing);
  });
}
