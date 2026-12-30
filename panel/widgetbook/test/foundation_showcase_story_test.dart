import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/app/design_system/foundation_showcase.stories.dart";

import "support/stories.dart";

const _groups = [
  "Actions & outlines",
  "Surfaces",
  "Feedback & presence",
  "Text",
];

void main() {
  setUpAll(loadStoryFonts);

  for (final (:dark, :focus, :textRoles) in [
    (
      dark: false,
      focus: "#0067AC",
      textRoles: [
        "Action text\n#0067AC",
        "Info text\n#006DB5",
        "Success text\n#267B42",
        "Warning text\n#A15800",
        "Error text\n#BB2535",
      ],
    ),
    (
      dark: true,
      focus: "#70C6FF",
      textRoles: [
        "Action text\n#009FFF",
        "Info text\n#70C6FF",
        "Success text\n#78DA9B",
        "Warning text\n#FFBC63",
        "Error text\n#FF5252",
      ],
    ),
  ]) {
    testWidgets(
      "the ${dark ? "dark" : "light"} palette names each role with its value",
      (tester) async {
        await tester.pumpStory(foundationShowcaseUseCase, dark: dark);

        final [actions, surfaces, feedback, text] = [
          for (final group in _groups) tester.getTopLeft(find.text(group)),
        ];
        expect(surfaces.dy, actions.dy);
        expect(surfaces.dx, greaterThan(actions.dx));
        expect(feedback.dx, actions.dx);
        expect(feedback.dy, greaterThan(actions.dy));
        expect(text, Offset(surfaces.dx, feedback.dy));

        for (final role in [
          "Brand\n#009FFF",
          "Accent\n#00B8A0",
          "Warning\n#FF9800",
          "Disabled\nPrimary 38%",
          "Focus\n$focus",
          ...textRoles,
        ]) {
          expect(find.bySemanticsLabel(role), findsOneWidget, reason: role);
        }
      },
    );
  }

  testWidgets("the palette stacks in a narrow window with large text", (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpStory(foundationShowcaseUseCase);
    tester.view.physicalSize = const Size(320, 640);
    await tester.runStory();

    expect(tester.takeException(), isNull);
    final headings = [
      for (final group in _groups) tester.getTopLeft(find.text(group)),
    ];
    for (final (index, heading) in headings.skip(1).indexed) {
      expect(heading.dx, headings.first.dx);
      expect(heading.dy, greaterThan(headings[index].dy));
    }

    for (var page = 0; page < 20; page++) {
      await tester.pressInStory(LogicalKeyboardKey.pageDown);
    }
    expect(find.text("Error text").hitTestable(), findsOneWidget);
  });
}
