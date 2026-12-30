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
import "package:widgetbook_workspace/support/story.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  testWidgets("walking through the list with the arrows or with j and k shows "
      "each part in the panel and keeps the keyboard in the list", (
    tester,
  ) async {
    await tester.openExplorer();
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

  testWidgets("a part that starts new is made by the panel in the same owner, "
      "and only once", (tester) async {
    await tester.openExplorer();
    final example = tester.exampleOf(tester.chosen).resource;
    final before = tester.working.entries.keys.toSet();

    await tester.tapInStory(find.text("New"));
    await tester.runStory(duration: const Duration(seconds: 2));

    final made = tester.working.entries.keys.toSet().difference(before).single;
    final relations = tester.working.relations;
    expect(tester.routed, made);
    expect(relations.ownerOf(made), relations.ownerOf(example));
    expect(
      tester.working.resource(made)!.configuration,
      tester.working.resource(example)!.configuration,
    );

    await tester.tapInStory(find.text("Example"));
    expect(tester.routed, example);
    await tester.tapInStory(find.text("New"));
    expect(tester.routed, made);
    expect(tester.working.entries, hasLength(before.length + 1));
  });

  testWidgets("a part of your own comes from the search of the panel", (
    tester,
  ) async {
    await tester.openExplorer();
    final before = tester.working.entries.keys.toSet();
    final type = tester.chosen.type!;

    await tester.tapInStory(find.text("Your own"));
    await tester.runStory(duration: const Duration(seconds: 2));
    await tester.pressInStory(LogicalKeyboardKey.enter);
    await tester.runStory(duration: const Duration(seconds: 2));

    final made = tester.working.entries.keys.toSet().difference(before).single;
    expect(
      tester.working.resource(made)!.configuration.definition,
      type.definition.id,
    );
    expect(tester.routed, made);
  });

  testWidgets(
    "a part no content has is made to show it, and the next part shows "
    "its example again",
    (tester) async {
      // Its content holds only the types of the conformance extension.
      final published = PublishedCatalog.of(ExampleRealm.conformance);
      await tester.openExplorer(
        story: (_) => Story(
          [
            signedIn(ada, organization: acme),
            exampleRealm(
              content: published.document,
              definitions: ExampleRealm.conformance,
            ),
          ],
          at: PanelLocation.route(
            const RealmRouteTree().surface(
              showcaseScope,
              const SurfaceTarget.home(),
            ),
          ),
          around: (run) => CatalogExplorer(
            run: run,
            published: published,
            scope: showcaseScope,
          ),
        ),
      );
      final example = tester.chosen;
      final before = tester.working.entries.keys.toSet();
      final missing = published.parts.whereType<PublishedTypePart>().firstWhere(
        (it) => switch (it.example) {
          MadePart(:final type) => type.definition == it.type!.definition.id,
          _ => false,
        },
      );

      await tester.choose(missing);
      final made = tester.working.entries.keys
          .toSet()
          .difference(before)
          .single;
      expect(
        tester.working.resource(made)!.configuration,
        (missing.example as MadePart).type,
      );

      await tester.choose(example);
      expect(tester.routed, tester.exampleOf(example).resource);
      expect(tester.working.entries, hasLength(before.length + 1));
    },
  );

  testWidgets("a part nothing shows says why, and can be found as such", (
    tester,
  ) async {
    await tester.openExplorer();

    await tester.tapInStory(find.textContaining("cannot be shown"));
    await tester.tapInStory(
      find.descendant(
        of: find.byType(CatalogBrowser),
        matching: find.byType(EditableText),
      ),
    );
    tester.testTextInput.enterText("a");
    await tester.runStory();
    await tester.pressInStory(LogicalKeyboardKey.arrowDown);

    final reason = (tester.chosen.example as UnseenPart).reason;
    expect(find.text(reason), findsOneWidget);
  });

  testWidgets("a phone shows the list and the panel one at a time", (
    tester,
  ) async {
    await tester.openExplorer(window: const Size(390, 844), viewport: true);
    final name = tester.chosen.name;
    expect(find.byType(CatalogBrowser).hitTestable(), findsOneWidget);

    await tester.tapInStory(find.text("Open"));
    expect(find.byType(CatalogBrowser), findsNothing);
    expect(find.text(name), findsWidgets);

    await tester.tapInStory(find.text("Catalog"));
    expect(find.byType(CatalogBrowser).hitTestable(), findsOneWidget);
  });
}

extension on WidgetTester {
  Future<void> openExplorer({
    Size window = desktopWindow,
    bool viewport = false,
    WidgetBuilder story = catalogExplorerUseCase,
  }) async {
    await pumpStory(story, window: window, viewport: viewport);
    await runStory(duration: const Duration(seconds: 2));
  }

  /// Chooses [part] in the list, wherever it stands.
  Future<void> choose(PublishedPart part) async {
    widget<CatalogBrowser>(find.byType(CatalogBrowser)).onChosen(part);
    await runStory(duration: const Duration(seconds: 2));
  }

  CatalogExplorer get _explorer =>
      widget(find.byType(CatalogExplorer, skipOffstage: false));

  PublishedPart get chosen =>
      widget<CatalogBrowser>(find.byType(CatalogBrowser, skipOffstage: false))
          .chosen;

  skir.ValueLocation exampleOf(PublishedPart part) =>
      (part.example as ShownPart).location;

  /// The resource the panel beside the list has open.
  skir.ResourceId? get routed =>
      _explorer.run.world.container.read(routedResourceProvider(showcaseScope));

  AuthoringDocument get working => _explorer.run.world.container
      .read(workingAuthoringDocumentProvider(showcaseScope))
      .requireValue;
}
