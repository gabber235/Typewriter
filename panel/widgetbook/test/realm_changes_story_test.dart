import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_changes.stories.dart";

import "support/stories.dart";

/// The button in the open card; the shortcut bar names the same action.
final _publish = find.descendant(
  of: find.byType(RealmChangesContent),
  matching: find.bySemanticsLabel("Publish"),
);

void main() {
  for (final (review, publishes) in [
    ("Ready", true),
    ("Warnings", true),
    ("Blocked", false),
    ("Everything published", false),
    ("Unavailable", false),
  ]) {
    testWidgets(
      "a $review review ${publishes ? "offers" : "withholds"} Publish",
      (tester) async {
        await tester.pumpStory(
          realmChangesButtonUseCase,
          knobs: {"Review": review},
        );

        expect(_publish, publishes ? findsOne : findsNothing);
        await tester.runStory();
      },
    );
  }

  testWidgets("a large review offers Publish below its changes", (
    tester,
  ) async {
    await tester.pumpStory(
      realmChangesButtonUseCase,
      knobs: {"Review": "Large review"},
    );

    await tester.scrollUntilVisible(
      _publish,
      300,
      scrollable: find
          .descendant(
            of: find.byType(RealmChangesContent),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.runStory();

    expect(_publish, findsOne);
  });

  testWidgets("a blocked review names the blocker", (tester) async {
    final panel = await tester.pumpStory(
      realmChangesButtonUseCase,
      knobs: {"Review": "Blocked"},
    );

    expect(panel.shows("Fix one problem to publish"), isTrue);
    expect(panel.shows("Dialogue points to a missing page"), isTrue);
    await tester.runStory();
  });

  testWidgets("publishing a ready review publishes everything", (tester) async {
    final panel = await tester.pumpStory(realmChangesButtonUseCase);

    await tester.tap(_publish);

    await tester.eventually(
      () => expect(panel.shows("Everything is published"), isTrue),
    );
    await tester.runStory();
  });

  testWidgets("the changes open by keyboard and publishes nothing "
      "once dismissed", (tester) async {
    final panel = await tester.pumpStory(realmChangesButtonUseCase);

    await tester.pressInStory(LogicalKeyboardKey.keyP, shift: true);
    // The open card offers Publish twice: in its review and as its chip in
    // the action row.
    expect(semanticsButtons("Publish"), hasLength(2));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.runStory();
    expect(semanticsButtons("Publish"), isEmpty);

    await tester.pressInStory(LogicalKeyboardKey.enter, primary: true);
    await tester.pressInStory(LogicalKeyboardKey.keyP, shift: true);
    expect(panel.shows("Everything is published"), isFalse);
    expect(semanticsButtons("Publish"), hasLength(2));
  });

  testWidgets("outside a Realm the app bar has no changes", (tester) async {
    await tester.pumpStory(
      realmChangesButtonUseCase,
      knobs: {"Review": "No realm open"},
    );

    await tester.pressInStory(LogicalKeyboardKey.keyP, shift: true);

    expect(find.byType(ReviewCard), findsNothing);
    expect(_publish, findsNothing);
  });
}
