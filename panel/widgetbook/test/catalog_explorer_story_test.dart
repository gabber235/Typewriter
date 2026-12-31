import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/catalog_explorer.stories.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/explorer/catalog_browser.dart";
import "package:widgetbook_workspace/support/explorer/catalog_explorer.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  testWidgets("walking through the list with the arrows or with j and k shows "
      "each part in the panel and keeps the keyboard in the list", (
    tester,
  ) async {
    tester.reduceMotion();
    await tester.pumpStory(catalogExplorerUseCase);
    await tester.runStory();
    final first = tester.chosen;
    expect(tester.routed, tester.exampleOf(first).resource);

    await tester.pressInStory(LogicalKeyboardKey.arrowDown);
    final second = tester.chosen;
    await tester.pressInStory(LogicalKeyboardKey.keyJ);
    final third = tester.chosen;

    expect({first.key, second.key, third.key}, hasLength(3));
    expect(tester.routed, tester.exampleOf(third).resource);

    await tester.pressInStory(LogicalKeyboardKey.keyK);
    expect(tester.chosen.key, second.key);
    expect(tester.routed, tester.exampleOf(second).resource);
  });
}

extension on WidgetTester {
  CatalogExplorer get _explorer =>
      widget(find.byType(CatalogExplorer, skipOffstage: false));

  PublishedPart get chosen =>
      widget<CatalogBrowser>(find.byType(CatalogBrowser, skipOffstage: false))
          .chosen;

  skir.ValueLocation exampleOf(PublishedPart part) =>
      (part.example as ShownPart).location;

  skir.ResourceId? get routed =>
      _explorer.run.world.container.read(routedResourceProvider(showcaseScope));
}
