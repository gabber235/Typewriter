import "package:flutter_test/flutter_test.dart";
import "package:widgetbook_workspace/stories/shared/ui/input/editor_text_field.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("a checked number takes a valid draft and explains another", (
    tester,
  ) async {
    final panel = await tester.pumpStory(textFieldUseCase);
    final delay = panel.fieldAt(1);
    expect(delay.value, "30");

    await delay.type("soon");
    await tester.pump(const Duration(seconds: 2));
    expect(panel.shows("Enter whole seconds"), isTrue);

    await delay.type("45");
    await tester.pumpAndSettle();
    expect(panel.shows("Enter whole seconds"), isFalse);
    expect(delay.value, "45");
  });
}
