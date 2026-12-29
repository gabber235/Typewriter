import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// What each key means for a click. How a selection changes is proved in
/// picked_items_test.dart.
void main() {
  final order = [
    for (final name in ["a", "b", "c", "d"]) TestSelectableIdentifier(id: name),
  ];

  Future<void> check(
    WidgetTester tester, {
    required List<LogicalKeyboardKey> held,
    required List<int> selects,
    List<SelectableIdentifier>? among,
  }) async {
    final container = (await tester.pumpPanel(
      const [],
      at: const PanelLocation.component(SizedBox()),
    )).container;
    final selection = container.read(selectionProvider.notifier)
      ..press(order[0], order: among ?? order);
    for (final key in held) {
      await tester.sendKeyDownEvent(key);
    }
    selection.press(order[2], order: among ?? order);
    for (final key in held) {
      await tester.sendKeyUpEvent(key);
    }
    expect(container.read(selectionProvider), [
      for (final index in selects) order[index],
    ]);
  }

  testWidgets("a click selects one", (tester) async {
    await check(tester, held: const [], selects: [2]);
  });

  testWidgets("a click on the only one selected lets it go", (tester) async {
    final selection =
        (await tester.pumpPanel(
            const [],
            at: const PanelLocation.component(SizedBox()),
          )).container.read(selectionProvider.notifier)
          ..press(order[1])
          ..press(order[1]);
    expect(selection.state, isEmpty);

    selection
      ..selectAll(order)
      ..press(order[1]);
    expect(selection.state, [order[1]], reason: "of several only it stays");
  });

  testWidgets("Shift selects the range", (tester) async {
    await check(
      tester,
      held: const [LogicalKeyboardKey.shiftLeft],
      selects: [0, 1, 2],
    );
  });

  testWidgets("Shift adds one where items have no order", (tester) async {
    await check(
      tester,
      held: const [LogicalKeyboardKey.shiftLeft],
      among: const [],
      selects: [0, 2],
    );
  });

  for (final key in [
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.controlLeft,
  ]) {
    testWidgets("${key.keyLabel} adds one", (tester) async {
      await check(tester, held: [key], selects: [0, 2]);
    });
  }
}
