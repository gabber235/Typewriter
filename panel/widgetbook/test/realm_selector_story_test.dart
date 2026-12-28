import "package:flutter_test/flutter_test.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_selector.stories.dart";

import "support/stories.dart";

void main() {
  testWidgets("choosing another realm opens it", (tester) async {
    final panel = await tester.pumpStory(realmSelectorUseCase);
    await tester.runStory();
    final before = panel.path;

    await tester.tap(find.text("Realm Control").last);
    await tester.runStory();

    expect(tester.takeException(), isNull);
    expect(panel.path, isNot(before));
  });
}
