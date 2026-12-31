import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("an icon button shows the keys of its command in its tooltip", (
    tester,
  ) async {
    await tester.showComponent(
      Button.icon(
        label: "Open picker",
        command: FieldCommands.togglePicker,
        icon: const Icon(Icons.palette),
        onPressed: () {},
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.tooltip("Open picker")));
    await tester.pump(cardAfter);
    await tester.pumpAndSettle();

    final keys = tester.widget<CommandKeysDisplay>(
      find.byType(CommandKeysDisplay),
    );
    expect(keys.command, FieldCommands.togglePicker);
    expect(find.text("P"), findsOne);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
