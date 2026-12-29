import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/resource_route.stories.dart";

import "support/stories.dart";

Finder _inTrail(String step) =>
    find.descendant(of: find.byType(PlaceTrail), matching: find.text(step));

void main() {
  for (final (routed, resource, title) in [
    ("Page", "page:arrival", "Arrival"),
    ("Book", "book:the_lost_village", "The Lost Village"),
    ("Library", "library:library", "Library"),
    ("Tags", "library:taxonomy", "Tags"),
  ]) {
    testWidgets("the routed $routed opens at its own route under its title", (
      tester,
    ) async {
      final panel = await tester.pumpStory(
        resourceSurfaceUseCase,
        knobs: {"Shows": routed},
      );

      expect(panel.path, endsWith("/resource/$resource"));
      expect(panel.shows(title), isTrue);
      await tester.runStory();
    });
  }

  testWidgets("a resource removed elsewhere says it is gone", (tester) async {
    final panel = await tester.pumpStory(
      resourceSurfaceUseCase,
      knobs: {"Shows": "Removed elsewhere"},
    );

    expect(panel.shows("This resource is no longer available"), isTrue);
    await tester.runStory();
  });

  testWidgets("the breadcrumbs follow the owner chain of the page", (
    tester,
  ) async {
    await tester.pumpStory(resourceSurfaceUseCase);

    final crumbs = [
      "Library",
      "The Lost Village",
      // The page after the chapter that is called the same.
      "Arrival",
    ].map((crumb) => tester.getTopLeft(_inTrail(crumb).last).dx).toList();
    expect(crumbs, orderedEquals([...crumbs]..sort()));
    await tester.runStory();
  });

  testWidgets("choosing a section in the navigator opens it", (tester) async {
    final panel = await tester.pumpStory(
      resourceSurfaceUseCase,
      knobs: {"Shows": "Library"},
    );

    await tester.tap(find.text("Tags"));

    await tester.eventually(
      () => expect(panel.path, endsWith("/resource/library:taxonomy")),
    );
    await tester.runStory();
  });

  testWidgets("choosing a page of the book opens it", (tester) async {
    final panel = await tester.pumpStory(resourceSurfaceUseCase);

    await tester.tap(find.text("Market"));

    await tester.eventually(
      () => expect(panel.path, endsWith("/resource/page:market")),
    );
    await tester.runStory();
  });
}
