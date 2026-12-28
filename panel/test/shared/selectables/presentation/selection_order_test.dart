import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final groups = [
    for (final (group, count) in [("a", 3), ("b", 40)])
      [
        for (var index = 0; index < count; index++)
          TestSelectableIdentifier(id: "$group$index"),
      ],
  ];
  final all = groups.flattened.toList();

  Future<PanelDriver> show(WidgetTester tester) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      HookBuilder(
        builder: (context) {
          final scroll = useScrollController();
          return GlobalOperationShortcuts(
            child: SelectionOrder(
              groups: groups,
              child: ClearsSelection(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: 200,
                    height: 300,
                    child: DragToSelect(
                      scroll: scroll,
                      child: ListView.builder(
                        controller: scroll,
                        itemExtent: 50,
                        itemCount: all.length,
                        itemBuilder: (_, index) => _Row(all[index]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Finder row(String id) => find.byKey(Key(id));

  List<String> selected(PanelDriver panel) => [
    for (final item in panel.container.read(selectionProvider)) item.id,
  ];

  Future<void> holding(
    WidgetTester tester,
    LogicalKeyboardKey key,
    Future<void> Function() action,
  ) async {
    await tester.sendKeyDownEvent(key);
    await action();
    await tester.sendKeyUpEvent(key);
  }

  testWidgets("Shift and a click reach over groups and rows that are not "
      "built", (tester) async {
    final panel = await show(tester);
    await panel.tapOn(row("a1"));
    await tester.drag(
      find.byType(ListView),
      const Offset(0, -1200),
      kind: PointerDeviceKind.touch,
    );
    await panel.settle();
    expect(row("a1"), findsNothing);

    await holding(
      tester,
      LogicalKeyboardKey.shiftLeft,
      () => panel.tapOn(row("b24")),
    );

    expect(selected(panel), [
      "a1",
      "a2",
      for (var index = 0; index <= 24; index++) "b$index",
    ]);
  });

  testWidgets("Shift and the direction keys grow and shrink the range", (
    tester,
  ) async {
    final panel = await show(tester);
    await panel.tapOn(row("a1"));

    await panel.pressShifted(LogicalKeyboardKey.arrowDown);
    await panel.pressShifted(LogicalKeyboardKey.keyJ);
    expect(selected(panel), ["a1", "a2", "b0"]);
    expect(panel.container.read(selectionProvider).length, 3);

    await panel.pressShifted(LogicalKeyboardKey.keyK);
    expect(selected(panel), ["a1", "a2"]);

    await panel.pressShifted(LogicalKeyboardKey.arrowUp);
    await panel.pressShifted(LogicalKeyboardKey.arrowUp);
    await panel.pressShifted(LogicalKeyboardKey.arrowUp);
    expect(selected(panel), ["a1", "a0"], reason: "the list ends there");
    expect(
      SelectableScope.primaryFocusedId(),
      all.first,
      reason: "and the keyboard stays in it",
    );
  });

  testWidgets(
    "select all takes the group, then everything, and Escape clears",
    (tester) async {
      final panel = await show(tester);
      await panel.tapOn(row("a1"));

      Future<void> selectAll() => panel.pressPrimary(LogicalKeyboardKey.keyA);
      await selectAll();
      expect(selected(panel), ["a0", "a1", "a2"]);
      await selectAll();
      expect(selected(panel), hasLength(43));

      await panel.press(LogicalKeyboardKey.escape);
      expect(selected(panel), isEmpty);
    },
  );

  testWidgets("a click beside the items clears, but not with Shift", (
    tester,
  ) async {
    final panel = await show(tester);
    await panel.tapOn(row("a1"));
    final list = tester.getRect(find.byType(ListView));

    await holding(
      tester,
      LogicalKeyboardKey.shiftLeft,
      () => tester.tapAt(list.bottomCenter + const Offset(0, 40)),
    );
    await panel.settle();
    expect(selected(panel), ["a1"]);

    await tester.tapAt(list.bottomCenter + const Offset(0, 40));
    await panel.settle();
    expect(selected(panel), isEmpty);
  });

  testWidgets("dragging the mouse over rows selects them, and the list goes "
      "along at its edge", (tester) async {
    final panel = await show(tester);
    final mouse = await tester.startGesture(
      tester.getCenter(row("a0")),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(tester.getCenter(row("a1")));
    await tester.pump();
    await mouse.moveTo(tester.getCenter(row("b0")));
    await tester.pump();
    expect(selected(panel), ["a0", "a1", "a2", "b0"]);

    await mouse.moveTo(tester.getCenter(row("a1")));
    await tester.pump();
    expect(selected(panel), ["a0", "a1"]);

    await mouse.moveTo(
      tester.getRect(find.byType(ListView)).bottomCenter + const Offset(0, 30),
    );
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(selected(panel).length, greaterThan(8));
    await mouse.up();
    await panel.settle();
    expect(
      SelectableScope.primaryFocusedId()?.id,
      selected(panel).last,
      reason: "the keys go on from there",
    );
  });
}

class _Row extends HookWidget {
  const _Row(this.id);

  final SelectableIdentifier id;

  @override
  Widget build(BuildContext context) => Selector(
    selectableId: id,
    focusNode: useFocusNode(),
    builder: (selected, focused, hovered) => SizedBox.expand(
      child: ColoredBox(
        color: selected ? Colors.blue : Colors.black,
        child: Text(id.id),
      ),
    ),
  );
}
