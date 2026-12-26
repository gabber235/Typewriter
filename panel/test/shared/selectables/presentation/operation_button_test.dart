import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final variants = {
    "filled": OperationButton.filledIcon,
    "outlined": OperationButton.outlinedIcon,
  };
  for (final MapEntry(key: variant, value: button) in variants.entries) {
    testWidgets("$variant button shows the key of its operation", (
      tester,
    ) async {
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          button(
            operation: const ShortcutTestOperation(),
            icon: const Icon(Icons.bolt),
            label: const Text("Run"),
            onPressed: () {},
          ),
        ),
      );

      expect(panel.shows("Run"), isTrue);
      expect(panel.shows("E"), isTrue);
    });
  }

  testWidgets("narrow button keeps its shortcut without overflowing", (
    tester,
  ) async {
    const label = "Run this operation with a long label";
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 150,
          child: OperationButton.filledIcon(
            operation: const ShortcutTestOperation(),
            icon: const Icon(Icons.bolt),
            label: const Text(label),
            onPressed: () {},
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(panel.shows("E"), isTrue);
    expect(find.bySemanticsLabel(RegExp("^$label")), findsOneWidget);
  });
}
