import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/organizations/presentation/organization_selector.stories.dart";
import "package:widgetbook_workspace/stories/features/organizations/presentation/route.stories.dart";
import "package:widgetbook_workspace/stories/features/organizations/search/presentation/app_bar_palette.stories.dart";

import "support/stories.dart";

const _guild = "The Very Long Named Interactive Storytelling Guild Of Westeros";

void main() {
  testWidgets("choosing an organization on the index page opens it", (
    tester,
  ) async {
    tester.reduceMotion();
    final panel = await tester.pumpStory(indexPageUseCase);

    await tester.tap(find.text("Riverside"));

    await tester.eventually(
      () => expect(panel.path, startsWith("/organization/riverside")),
    );
    await tester.runStory();
  });

  testWidgets("the organization selector switches to another organization", (
    tester,
  ) async {
    final panel = await tester.pumpStory(organizationSelectorUseCase);

    await tester.tap(find.text(_guild).last);

    await tester.eventually(
      () => expect(
        panel.path,
        startsWith(
          "/organization/the_very_long_named_interactive_storytelling_guild_of_westeros",
        ),
      ),
    );
    await tester.runStory();
  });

  testWidgets("the primary search finds organizations and the create command", (
    tester,
  ) async {
    final panel = await tester.pumpStory(
      appBarPaletteUseCase,
      knobs: {"Open in": "Organization page", "Open": "false"},
    );

    await tester.tap(panel.labeled("Search").first);
    await tester.runStory();

    await tester.enterText(find.byType(EditableText).last, "westeros");
    await tester.runStory();
    expect(panel.shows(_guild), isTrue);

    await tester.enterText(find.byType(EditableText).last, "create");
    await tester.runStory();
    expect(panel.shows("Create Organization"), isTrue);
  });
}
