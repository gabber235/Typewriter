import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/stories/features/services/presentation/route.stories.dart";
import "package:widgetbook_workspace/stories/shared/ui/components/action_row.stories.dart";

import "support/stories.dart";

void main() {
  const longerThanAHostMayBeSilent = Duration(minutes: 5);
  const frame = Duration(seconds: 10);

  testWidgets("a Realm stays connected however long its story is open", (
    tester,
  ) async {
    await tester.pumpStory(actionRowUseCase);
    await tester.runStory(duration: longerThanAHostMayBeSilent, frame: frame);

    expect(find.text("Realm connection lost"), findsNothing);
  });

  testWidgets("services stay as they were however long their story is open", (
    tester,
  ) async {
    final panel = await tester.pumpStory(servicesPageUseCase);
    Map<Object, bool> connections() =>
        panel.world.container.read(serviceConnectionsProvider);
    final opened = connections();
    expect(opened.values, containsAll([true, false]));

    await tester.runStory(duration: longerThanAHostMayBeSilent, frame: frame);

    expect(connections(), opened);
  });
}
