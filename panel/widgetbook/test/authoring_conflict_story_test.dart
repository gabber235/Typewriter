import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/authoring_conflict.stories.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/realm_editing_review.stories.dart";
import "package:widgetbook_workspace/stories/authoring/presentation/retained_rename.dart";

import "support/stories.dart";

void main() {
  final choices = {"Keep mine": "Main quest", "Use saved": "Side quest"};
  for (final MapEntry(key: choice, value: name) in choices.entries) {
    testWidgets("$choice from the keyboard leaves the quest named $name", (
      tester,
    ) async {
      final panel = await tester.pumpStory(
        realmEditingReviewUseCase,
        knobs: {"Saved Realm": "Renamed elsewhere"},
        run: const Duration(seconds: 2),
      );
      expect(panel.shows("Main quest"), isTrue);
      expect(panel.shows("Side quest"), isTrue);

      Focus.of(tester.element(find.text(choice))).requestFocus();
      await panel.settle();
      await panel.press(LogicalKeyboardKey.enter);

      expect(panel.shows(choice), isFalse);
      expect(
        panel.working.resource(questTag.tagId)?.authoredField("name"),
        skir.DataValue.wrapStringValue(name),
      );
    });
  }

  testWidgets("a second save elsewhere refuses a stale Keep mine", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      realmEditingReviewUseCase,
      knobs: {"Saved Realm": "Renamed twice elsewhere"},
      run: const Duration(seconds: 2),
    );

    await panel.tapOn(find.text("Keep mine"));

    expect(
      panel.shows("This was saved elsewhere again. Compare the new values"),
      isTrue,
    );
    expect(
      panel.working.resource(questTag.tagId)?.authoredField("name"),
      skir.DataValue.wrapStringValue("Main quest"),
    );
    expect(panel.world.requireRealm.saves, isEmpty);
  });

  testWidgets("a quest removed elsewhere can only take the saved state", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      realmEditingReviewUseCase,
      knobs: {"Saved Realm": "Removed elsewhere"},
      run: const Duration(seconds: 2),
    );
    expect(
      find.semantics.byLabel("Keep mine").evaluate().single.isEnabled,
      isFalse,
    );

    await panel.tapOn(find.text("Use saved"));

    expect(panel.shows("Use saved"), isFalse);
    expect(panel.working.resource(questTag.tagId), isNull);
  });

  testWidgets("a name cleared elsewhere compares as not filled in", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      realmEditingReviewUseCase,
      knobs: {"Saved Realm": "Name cleared elsewhere"},
      run: const Duration(seconds: 2),
    );

    expect(panel.shows("Not filled in"), isTrue);
    expect(panel.shows("Main quest"), isTrue);
  });

  testWidgets("unreadable saved values keep the retained edits", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      authoringConflictNoticeUseCase,
      run: const Duration(seconds: 2),
      knobs: {"Saved Realm": "Renamed elsewhere", "Saved values": "Unreadable"},
    );

    await panel.tapOn(find.text("Review changes"));

    expect(
      panel.shows(
        "The saved values could not be loaded. Your changes are still here.",
      ),
      isTrue,
    );
    expect(panel.shows("Keep mine"), isFalse);
  });
}
