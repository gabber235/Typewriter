import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/stories/shared/selectables/operations/selection_operations.stories.dart";

import "support/stories.dart";

void main() {
  for (final label in ["Open", "Unlink"]) {
    testWidgets("the inspector offers $label for the selected resources", (
      tester,
    ) async {
      final panel = await tester.pumpStory(
        selectionOperationsUseCase,
        knobs: {"Operation": label},
      );

      // A button with a shortcut reads its key after its name.
      expect(panel.inspector.operations, contains(startsWith(label)));
    });
  }

  testWidgets("an unbind that one resource refuses says which and why", (
    tester,
  ) async {
    await tester.pumpStory(
      selectionOperationsUseCase,
      knobs: {
        "Operation": "Unlink",
        "Selected resources": "2",
        "Outcome": "Partly Fails",
      },
    );

    await tester.hold(find.text("Unlink (2)"));
    await tester.runStory();

    expect(
      find.textContaining("Village Market is still used by another page"),
      findsWidgets,
    );
  });
}
