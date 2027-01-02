import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/main.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  /// Opens the story at [path] in the catalog a person uses.
  Future<void> openStory(
    WidgetTester tester,
    String path, {
    Map<String, String> knobs = const {},
  }) async {
    keepOffline();
    tester.view
      ..physicalSize = const Size(1800, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const TypewriterWidgetbook());
    await tester.runStory();
    await tester.binding.handlePushRoute(
      Uri(
        path: "/",
        queryParameters: {
          "path": path,
          if (knobs.isNotEmpty) "knobs": FieldCodec.encodeQueryGroup(knobs),
        },
      ).toString(),
    );
    await tester.runStory();
  }

  Finder textKnob(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(EditableText),
  );

  /// Types [text] a letter at a time into the field that has the keyboard,
  /// without ever clicking the field again.
  Future<void> type(WidgetTester tester, String text) async {
    for (var length = 1; length <= text.length; length++) {
      tester.testTextInput.enterText(text.substring(0, length));
      await tester.runStory(duration: const Duration(milliseconds: 500));
    }
  }

  for (final (story, knob, knobs) in const [
    ("building-blocks/tooltips-and-menus/tooltip", "Words", <String, String>{}),
    // Opens a window that takes the keyboard.
    ("search/search-window/search-window", "Initial query", <String, String>{}),
    // Clicks in that window as well.
    (
      "search/search-window/search-window",
      "Initial query",
      {"In use": "Choosing another filter"},
    ),
  ]) {
    testWidgets("the $knob knob of $story $knobs keeps the keyboard", (
      tester,
    ) async {
      await openStory(tester, story, knobs: knobs);
      final field = textKnob(knob);
      await tester.tap(field);
      await tester.runStory();
      EditableTextState input() => tester.state(field);
      expect(input().widget.focusNode.hasPrimaryFocus, isTrue);

      await type(tester, "Alex");

      expect(input().widget.focusNode.hasPrimaryFocus, isTrue);
      expect(input().textEditingValue.text, "Alex");
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  testWidgets("a story takes the keyboard again when someone clicks it", (
    tester,
  ) async {
    await openStory(tester, "search/search-window/search-window");
    final knob = textKnob("Initial query");
    await tester.tap(knob);
    await tester.runStory();
    await type(tester, "A");
    final search = find.descendant(
      of: find.byType(PanelStage),
      matching: find.byType(EditableText),
    );

    await tester.tap(search);
    await tester.runStory();

    expect(
      tester.widget<EditableText>(search).focusNode.hasPrimaryFocus,
      isTrue,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
