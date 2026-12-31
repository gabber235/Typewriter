import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/graph/presentation/page_canvas.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("the canvas runs on to the edge of the page, and what floats on "
      "it stays clear of that", (tester) async {
    await tester.pumpStory(pageOfEntriesUseCase);

    final page = tester.getRect(find.byType(PagePane));
    final canvas = tester.getRect(find.byType(Graph));
    expect(canvas.left, page.left);
    expect(canvas.right, page.right);
    expect(canvas.bottom, page.bottom);
    for (final (floats, right) in [
      (find.byTooltip("Zoom in"), false),
      (find.widgetWithText(Button, "New element"), true),
    ]) {
      final at = tester.getRect(floats);
      expect(page.bottom - at.bottom, greaterThanOrEqualTo(24));
      expect(
        right ? page.right - at.right : at.left - page.left,
        greaterThanOrEqualTo(24),
      );
    }
  });

  testWidgets("an entry with a problem tells it to who points at it", (
    tester,
  ) async {
    await tester.pumpStory(entriesWithProblemsUseCase);

    final cards = tester.widgetList<ResourceNode>(find.byType(ResourceNode));
    final wrong = cards.where((card) => card.problems.isNotEmpty);
    expect(wrong, isNotEmpty);
    expect(find.byType(ProblemSign), findsNWidgets(wrong.length));
    expect(wrong.length, lessThan(cards.length));
    for (final card in wrong) {
      expect(
        find.descendant(
          of: find.byWidget(card),
          matching: find.byWidgetPredicate(
            (it) =>
                it is Tooltip &&
                it.message.contains(problemWords([card.problems.first])!),
          ),
        ),
        findsOne,
      );
    }
  });

  testWidgets("a scene stands in its book", (tester) async {
    final panel = await tester.pumpStory(sceneUseCase);

    for (final name in ["Library", "The drowned lighthouse", "The harbour"]) {
      expect(panel.shows(name), isTrue, reason: name);
    }
    expect(panel.shows("Tags"), isFalse);
  });

  testWidgets("the X-ray follows the player that is chosen", (tester) async {
    final panel = await tester.pumpStory(xRayOnCanvasUseCase);

    expect(panel.shows("Choose a player"), isFalse);
    expect(panel.shows("Nobody is online"), isFalse);
  });

  testWidgets("a scene is lit where it plays, and only while it does", (
    tester,
  ) async {
    await tester.pumpStory(playingSceneUseCase);
    expect(find.bySemanticsLabel("Plays for Steve now"), findsOne);

    await tester.tap(find.text("Waits for the player").last);
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp("Waits for Steve at frame")), findsOne);

    await tester.tap(find.text("Is over").last);
    await tester.pump();
    expect(find.byType(TimelinePlayheadLight), findsNothing);
  });

  testWidgets("opening a card shows its fields in the inspector", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      pageOfEntriesUseCase,
      knobs: {"Entries": "5"},
    );

    await tester.tapAt(panel.graph.rectOf("Welcome").center);
    await tester.runStory();

    expect(visibleFieldValues(), contains("welcome"));
  });

  testWidgets("opening a cue shows its fields in the inspector", (
    tester,
  ) async {
    await tester.pumpStory(sceneUseCase);

    // The cue's label lets taps through to the cue beneath it.
    await tester.tap(find.text("Up the stairs").first, warnIfMissed: false);
    await tester.runStory();

    expect(visibleFieldValues(), contains("Up the stairs"));
  });

  for (final (kind, name) in const [
    ("track", "The player's eyes"),
    ("block", "Up the stairs"),
  ]) {
    testWidgets("a right click on a $kind deletes it", (tester) async {
      final panel = await tester.pumpStory(sceneUseCase);

      final menu = await panel.item(name).contextMenu();
      await tester.runStory();
      expect(menu.entries, ["Open", "Delete"]);
      await tester.holdAt(
        menu.rectOf("Delete").center,
        weight: HoldWeight.light,
      );
      // Real frames: the timeline still moves, and its spring overshoots
      // without end in the long ones of a story.
      await tester.watchFor(const Duration(seconds: 1));

      expect(panel.shows(name), isFalse);
      expect(panel.shows("Climbs the stairs"), isTrue);
    });
  }
}
