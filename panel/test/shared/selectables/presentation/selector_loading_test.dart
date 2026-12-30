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

  testWidgets("a selector tells the cause of a failure and not where it was "
      "passed on", (tester) async {
    final cause = FutureProvider<List<String>>(
      retry: (_, _) => null,
      (_) => throw const FormatException("Books are unreadable"),
    );
    final passedOn = Provider((ref) => ref.watch(cause).requireValue);
    final panel = await tester.showComponent(
      Consumer(
        builder: (context, ref, _) {
          AsyncValue<List<String>> choices;
          try {
            choices = AsyncData(ref.watch(passedOn));
          } on Object catch (error, trace) {
            choices = AsyncError(error, trace);
          }
          return SelectorPopup<String>(
            choices: choices,
            name: "books",
            face: _face,
            contentBuilder: (_, _, _) => const SizedBox(),
          );
        },
      ),
    );

    expect(panel.shows("FormatException: Books are unreadable"), isTrue);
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
      tester.reduceMotion();
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(selector),
      );

      expect(panel.shows("Loading books"), isTrue);
      expect(panel.shows("Choose book"), isFalse);
    });
  }
}
