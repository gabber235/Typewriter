import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/graph/presentation/page_canvas.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("opening a card shows its fields in the inspector", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      pageOfEntriesUseCase,
      knobs: {"Entries": "5"},
    );

    await tester.tapAt(panel.graph.rectOf("welcome").center);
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

  testWidgets("a track offers to come off the timeline or to be deleted", (
    tester,
  ) async {
    final panel = await tester.pumpStory(sceneUseCase);

    await tester.tap(find.byTooltip("More for Camera").first);
    await tester.runStory();

    expect(panel.shows("Take off this timeline"), isTrue);
    expect(panel.shows("Delete"), isTrue);
  });
}
