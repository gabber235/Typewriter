import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/authored_type_argument_editor.stories.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_editing_review.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("a type argument change is reviewed before it is staged", (
    tester,
  ) async {
    final panel = await tester.pumpStory(authoredTypeArgumentEditorUseCase);

    await panel.tapOn(find.text("Choose"));
    await panel.field("Search reward").enter("Coins");
    await panel.tapOn(find.text("Coins").last);
    await panel.tapOn(find.text("See what changes"));
    expect(
      panel.shows("These no longer fit and become empty: Amount."),
      isTrue,
    );
    await panel.tapOn(find.text("Change it"));

    expect(panel.shows("Kind changed"), isTrue);
  });

  testWidgets("a preview the Realm rejects names the problem and stages "
      "nothing", (tester) async {
    final panel = await tester.pumpStory(
      authoredTypeArgumentEditorUseCase,
      knobs: {
        "Second argument": "true",
        "First argument chosen": "true",
        "Realm preview": "Rejected",
      },
    );

    await panel.tapOn(find.tooltip("Empty Reward"));
    await panel.tapOn(find.text("See what changes"));

    expect(panel.shows("reward_amount_in_use"), isTrue);
    expect(panel.shows("Nothing changed"), isTrue);
  });

  testWidgets("without the Realm the editor explains why it is disabled", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      authoredTypeArgumentEditorUseCase,
      knobs: {"Realm connected": "false"},
    );

    expect(panel.shows("Connect to the Realm to choose another kind"), isTrue);
    expect(
      find.semantics.byLabel("Reward: choose").evaluate().single.isEnabled,
      isFalse,
    );
  });

  testWidgets("a retained rename compares before, working and saved values", (
    tester,
  ) async {
    final panel = await tester.pumpStory(realmEditingReviewUseCase);

    expect(panel.shows("Main quest"), isTrue);
    expect(panel.shows("Quest"), isTrue);
  });
}
