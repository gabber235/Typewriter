import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/organizations/search/presentation/app_bar_palette.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("choosing another organization from the app bar breadcrumbs "
      "opens it", (tester) async {
    tester.reduceMotion();
    final panel = await tester.pumpStory(
      appBarPaletteUseCase,
      knobs: {"Open": "false"},
    );

    await panel.tapOn(find.text("Acme").first);
    await panel.tapOn(find.text("Globex").last);

    await panel.eventually(
      () => expect(panel.path, startsWith("/organization/globex")),
    );
    expect(find.text("Globex"), findsWidgets);
  });
}
