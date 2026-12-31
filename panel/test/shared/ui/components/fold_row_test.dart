import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Widget box(String name, double width) => Container(
    key: ValueKey(name),
    width: width,
    height: 20,
    color: Colors.red,
  );

  /// A text of 200 with three things of 50 behind it, in [room].
  Future<void> show(WidgetTester tester, double room) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Center(
        child: SizedBox(
          width: room,
          child: TextFirst(
            gap: 10,
            text: box("text", 200),
            details: FoldRow(
              spacing: 5,
              children: [box("a", 50), box("b", 50), box("c", 50)],
              folded: (count) => box("+$count", 30),
            ),
          ),
        ),
      ),
    ),
  );

  /// What a person sees, since the others are there without being painted.
  List<String> shown(WidgetTester tester) => [
    for (final name in ["a", "b", "c", "+1", "+2", "+3"])
      if (find.byKey(ValueKey(name)).hitTestable().evaluate().isNotEmpty) name,
  ];

  double wide(WidgetTester tester, String name) =>
      tester.getSize(find.byKey(ValueKey(name))).width;

  testWidgets("the text keeps its room and the things behind it fold", (
    tester,
  ) async {
    for (final (room, names) in [
      (400.0, ["a", "b", "c"]),
      (350.0, ["a", "b", "+1"]),
      (300.0, ["a", "+2"]),
      (240.0, ["+3"]),
    ]) {
      await show(tester, room);
      expect(shown(tester), names, reason: "in a room of $room");
      expect(wide(tester, "text"), 200, reason: "in a room of $room");
    }
  });

  testWidgets("the number of all things always stays", (tester) async {
    await show(tester, 200);

    expect(shown(tester), ["+3"]);
    expect(wide(tester, "text"), 160);
  });

  testWidgets("lines fold what has no line left", (tester) async {
    for (final (height, names) in [
      (100.0, ["a", "b", "c"]),
      (45.0, ["a", "b", "c"]),
      (20.0, ["a", "+2"]),
    ]) {
      await tester.showComponent(
        Center(
          child: SizedBox(
            width: 110,
            height: height,
            child: FoldWrap(
              spacing: 5,
              lineSpacing: 5,
              folded: (count) => box("+$count", 50),
              children: [box("a", 50), box("b", 50), box("c", 50)],
            ),
          ),
        ),
      );
      expect(shown(tester), names, reason: "in a height of $height");
    }
  });

  testWidgets("an action without room is only in what stands for it", (
    tester,
  ) async {
    final focus = {
      for (final name in ["a", "b", "c"]) name: FocusNode(debugLabel: name),
    };
    for (final node in focus.values) {
      addTearDown(node.dispose);
    }
    for (final (always, room, names) in [
      (false, 160.0, ["a", "b", "c"]),
      (true, 160.0, ["a", "b", "+1"]),
      (true, 200.0, ["a", "b", "c", "+0"]),
      (false, 100.0, ["a", "+2"]),
      (false, 40.0, ["+3"]),
    ]) {
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Center(
            child: SizedBox(
              width: room,
              child: FoldActions(
                spacing: 5,
                alwaysMore: always,
                more: (count) => box("+$count", 30),
                children: [
                  for (final MapEntry(key: name, value: node) in focus.entries)
                    Focus(focusNode: node, child: box(name, 50)),
                ],
              ),
            ),
          ),
        ),
      );
      await panel.settle();
      expect(
        [
          for (final name in ["a", "b", "c", "+0", "+1", "+2", "+3"])
            if (find.byKey(ValueKey(name)).hitTestable().evaluate().isNotEmpty)
              name,
        ],
        names,
        reason: "in a room of $room",
      );
      for (final MapEntry(key: name, value: node) in focus.entries) {
        expect(node.canRequestFocus, names.contains(name), reason: name);
      }
      expect(tester.getSize(find.byType(FoldActions)).height, 20);
    }
  });
}
