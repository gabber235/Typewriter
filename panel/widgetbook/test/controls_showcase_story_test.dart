import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/app/design_system/controls_showcase.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("the input keeps its title and hint in place while empty", (
    tester,
  ) async {
    await tester.pumpStory(controlsShowcaseUseCase);

    final title = tester.getRect(find.text("Label"));
    final field = find.byType(EditorTextField);
    expect(tester.getRect(field).top - title.bottom, 6);
    expect(
      tester.getSemantics(find.byType(EditableText)).label,
      startsWith("Label"),
    );
    expect(find.text("Input hint"), findsOneWidget);

    await tester.enterText(field, "Village");
    await tester.runStory();
    expect(tester.getRect(find.text("Label")), title);
  });
}
