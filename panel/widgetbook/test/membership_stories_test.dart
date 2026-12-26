import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/members/join_codes/presentation/route.stories.dart";
import "package:widgetbook_workspace/stories/features/members/join_requests/presentation/route.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("the compact join code copy action uses the theme color", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      joinCodesPageUseCase,
      knobs: {"Window": "Compact"},
    );
    await panel.tapOn(find.byIcon(Icons.expand_less_rounded).first);
    final label = tester.element(find.text("Copy Join Code"));
    expect(DefaultTextStyle.of(label).style.color, label.colors.contentBrand);
  });

  testWidgets("generating a join code in the story adds it to the page", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      joinCodesPageUseCase,
      knobs: {"Join codes": "None"},
    );
    expect(panel.shows("No active join codes"), isTrue);

    await tester.tap(find.text("Generate Join Code"));

    await tester.eventually(
      () => expect(panel.shows("No active join codes"), isFalse),
    );
    await tester.runStory();
  });

  testWidgets("a failing membership service shows the join codes failure", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      joinCodesPageUseCase,
      knobs: {"Join codes": "Failing"},
    );

    expect(panel.shows("No active join codes"), isFalse);
    expect(
      panel.shows(
        "Something went wrong, please report this to the Typewriter discord.",
      ),
      isTrue,
    );
  });

  testWidgets("declining a join request in the story removes it", (
    tester,
  ) async {
    const name = "Bartholomew Montgomery Fitzgerald Worthington the Third";
    final panel = await tester.pumpStory(
      joinRequestsPageUseCase,
      knobs: {"Join requests": "Few"},
    );
    expect(panel.shows(name), isTrue);

    final requests = find.text("Decline").evaluate().length;
    await tester.tap(find.text("Decline").first);
    await tester.runStory();
    final dialog = find.semantics
        .byPredicate((node) => node.spoken.contains("request?"))
        .evaluate()
        .last
        .route!;
    await tester.tapAt(dialog.button("Decline").screenRect.center);

    await tester.eventually(
      () => expect(find.text("Decline"), findsNWidgets(requests - 1)),
    );
    await tester.runStory();
  });
}
