import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

SelectorFace _face(String? _) =>
    const SelectorFace(label: "Choose book", icon: Icon(Icons.book));

void main() {
  testWidgets("a selector says why its choices are missing", (tester) async {
    final panel = await tester.showComponent(
      SelectorPopup<String>(
        choices: AsyncError(
          "The Realm did not return its books",
          StackTrace.empty,
        ),
        name: "books",
        face: _face,
        contentBuilder: (_, _, _) => const SizedBox(),
      ),
    );

    expect(find.textContaining("did not return its books"), findsOneWidget);
    expect(panel.shows("Choose book"), isFalse);
  });

  testWidgets("a selector opens from the keyboard", (tester) async {
    final panel = await tester.showComponent(
      SelectorPopup<String>(
        choices: const AsyncData(["Atlas"]),
        name: "books",
        face: _face,
        contentBuilder: (items, _, _) => Text(items.single),
      ),
    );

    await panel.press(LogicalKeyboardKey.tab);
    await panel.press(LogicalKeyboardKey.enter);

    expect(panel.shows("Atlas"), isTrue);
  });

  for (final (name, selector) in [
    (
      "choices",
      SelectorPopup<String>(
        choices: const AsyncLoading(),
        name: "books",
        face: _face,
        contentBuilder: (items, selected, onSelect) => const SizedBox(),
      ),
    ),
    (
      "selection",
      SelectorPopup<String>(
        choices: const AsyncData(["Book"]),
        selected: const AsyncLoading(),
        name: "books",
        face: _face,
        contentBuilder: (items, selected, onSelect) => const SizedBox(),
      ),
    ),
  ]) {
    testWidgets("a selector announces what loads while its $name load", (
      tester,
    ) async {
      // Reduced motion keeps the shimmer still, so the panel settles.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(selector),
      );

      expect(panel.shows("Loading books"), isTrue);
      expect(panel.shows("Choose book"), isFalse);
    });
  }
}
