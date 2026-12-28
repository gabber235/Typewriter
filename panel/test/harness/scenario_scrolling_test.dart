import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

import "../../integration_test/support/panel.dart";
import "../../integration_test/support/scrolling.dart";

/// How far the list holding [text] is scrolled.
double _offsetOf(WidgetTester tester, String text) =>
    Scrollable.of(tester.element(find.text(text).first)).position.pixels;

void main() {
  testWidgets("a scenario finds what is at the end of a long list of changes", (
    tester,
  ) async {
    final scenario = await _longChanges(tester);
    expect(find.text("Draft 29").hitTestable(), findsNothing);

    await scenario.expectVisible("Draft 29");

    // Its name stands in the overview and above what changed in it.
    expect(find.text("Draft 29").hitTestable(), findsWidgets);
  });

  testWidgets(
    "a scenario at the end of a long list of changes returns to its start",
    (tester) async {
      final scenario = await _longChanges(tester);
      await _scrollToEnd(tester, from: "Draft 0");
      // Its name stands in the overview and above what changed in it.
      expect(find.text("Draft 29").hitTestable(), findsWidgets);
      expect(find.text("Draft 0").hitTestable(), findsNothing);

      await scenario.expectVisible("Draft 0");

      expect(find.text("Draft 0").hitTestable(), findsWidgets);
      expect(find.text("Draft 29").hitTestable(), findsNothing);
    },
  );

  testWidgets("a scenario presses what is before and after what a list shows, "
      "and scrolls no other list", (tester) async {
    final pressed = <String>[];
    Widget list(String name) => Expanded(
      child: ListView.builder(
        itemCount: 80,
        itemBuilder: (context, index) => Button(
          label: "$name $index",
          strength: ButtonStrength.plain,
          onPressed: () => pressed.add("$name $index"),
        ),
      ),
    );
    await tester.pumpPanel(
      [signedIn(ada, organization: acme)],
      at: PanelLocation.component(
        Material(child: Row(children: [list("Left"), list("Right")])),
      ),
    );
    final scenario = Panel.over(tester);

    await scenario.press("Right 40");
    final right = _offsetOf(tester, "Right 40");
    for (final target in ["Left 79", "Left 0", "Left 40", "Left 25"]) {
      await scenario.press(target);
    }

    expect(pressed, ["Right 40", "Left 79", "Left 0", "Left 40", "Left 25"]);
    expect(_offsetOf(tester, "Right 40"), right);
  });

  testWidgets("a look that finds nothing leaves the lists where they were", (
    tester,
  ) async {
    await tester.pumpPanel(
      [signedIn(ada, organization: acme)],
      at: PanelLocation.component(
        Material(
          child: ListView.builder(
            itemCount: 80,
            itemBuilder: (context, index) => Text("Row $index"),
          ),
        ),
      ),
    );
    await Panel.over(tester).expectVisible("Row 40");
    final offset = _offsetOf(tester, "Row 40");
    final looked = <double>[];

    final found = await Scrolling(tester).seek(() {
      looked.add(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
      );
      return false;
    });

    expect(found, isFalse);
    expect(looked.first, 0);
    expect(looked.last, greaterThan(offset));
    expect(_offsetOf(tester, "Row 40"), offset);
  });
}

/// A scenario with the realm's changes open: an issue at its start, then more
/// changes than fit the screen, then what blocks publishing.
Future<Panel> _longChanges(WidgetTester tester) async {
  final original = book("Original");
  final drafts = [
    for (var index = 0; index < 30; index++) book("Draft $index"),
  ];
  final panel = await tester.pumpPanel([
    signedIn(ada, organization: acme),
    realm(books: [original, ...drafts]),
    publication(
      PublicationObservation.available(
        skir.PublicationView(
          id: skir.PublicationViewId(value: "blocked"),
          status: blockedPublication(
            [
              publicationProblem(
                message: "Text must not be blank",
                resource: original.bookId.value,
              ),
            ],
            added: [for (final draft in drafts) draft.bookId.value],
          ),
        ),
      ),
    ),
  ]);
  await panel.openSurface(original.bookId);
  final scenario = Panel.over(tester);
  await scenario.press("1 problem");
  await scenario.expectVisible("Text must not be blank");
  return scenario;
}

/// Scrolls the list holding [from] to its end, which a lazy list moves further
/// away while it builds.
Future<void> _scrollToEnd(WidgetTester tester, {required String from}) async {
  final position = Scrollable.of(tester.element(find.text(from).first))
      .position;
  while (position.extentAfter > 0) {
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
  }
}
