import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/shared/ui/components/loading_button/loading_button.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("the buttons of a story follow the text size of the catalog", (
    tester,
  ) async {
    await tester.pumpStory(
      (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2)),
        child: const Builder(builder: loadingButtonUseCase),
      ),
    );

    for (final icon in [Icons.add, Icons.copy, Icons.refresh]) {
      expect(tester.getSize(find.byIcon(icon)), const Size.square(28));
    }
  });
}
