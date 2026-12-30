import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/members/people_page.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("whoever is let in in the story becomes a member", (
    tester,
  ) async {
    final panel = await tester.pumpStory(peoplePageUseCase);
    await tester.tapInStory(find.text("Everyone who wants to join"));
    await tester.eventually(
      () => expect(panel.shows("3 people want to join"), isTrue),
    );

    await tester.tap(find.text("Let in (3)"));

    await tester.eventually(
      () => expect(panel.headings, isNot(contains("Want to join"))),
    );
    await tester.runStory();
  });

  testWidgets("inviting in the story adds a link to the page", (tester) async {
    final clipboard = tester.recordClipboard();
    await tester.pumpStory(peoplePageUseCase);
    await tester.tapInStory(find.text("Inviting someone"));
    await tester.eventually(
      () => expect(find.text("Copy invite link"), findsOneWidget),
    );
    await tester.runStory();

    await tester.tap(find.text("Copy invite link"));

    await tester.eventually(() => expect(clipboard, hasLength(1)));
    await tester.runStory();
  });
}
