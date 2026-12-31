import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// A marker that walks inside a block, between two buttons.
class _Walk extends HookWidget {
  const _Walk({required this.moves, this.finely});

  final List<TraversalDirection> moves;
  final List<TraversalDirection>? finely;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Button(label: "Before", autofocus: true, onPressed: () {}),
      FocusBlock(
        onMove: moves.add,
        onMoveFinely: finely?.add,
        builder: (context, focus, enter) => GestureDetector(
          onTap: enter,
          child: SizedBox(
            width: 200,
            height: 80,
            child: Text("Block ${focus.name}"),
          ),
        ),
      ),
      Button(label: "After", onPressed: () {}),
    ],
  );
}

void main() {
  for (final (name, down) in [
    ("arrows", LogicalKeyboardKey.arrowDown),
    ("letters", LogicalKeyboardKey.keyJ),
  ]) {
    testWidgets("the $name pass a block a person only stands on, and move what "
        "is inside after Enter", (tester) async {
      final moves = <TraversalDirection>[];
      final panel = await tester.showComponent(_Walk(moves: moves));

      await panel.press(down);
      expect(find.text("Block standing"), findsOne);
      await panel.press(down);
      expect(find.text("Block away"), findsOne);
      expect(moves, isEmpty);

      await panel.press(LogicalKeyboardKey.arrowUp);
      await panel.press(LogicalKeyboardKey.enter);
      expect(find.text("Block inside"), findsOne);
      await panel.press(down);
      expect(moves, [TraversalDirection.down]);

      await panel.press(LogicalKeyboardKey.escape);
      expect(find.text("Block standing"), findsOne);
      await panel.press(down);
      expect(find.text("Block away"), findsOne);
      expect(moves, hasLength(1));
    });
  }

  testWidgets("a click goes in, and a held key keeps moving", (tester) async {
    final moves = <TraversalDirection>[];
    final panel = await tester.showComponent(_Walk(moves: moves));

    await panel.tapOn(find.text("Block away"));
    expect(find.text("Block inside"), findsOne);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyL);
    expect(moves, List.filled(3, TraversalDirection.right));
  });

  testWidgets("Control moves by the smallest step", (tester) async {
    final moves = <TraversalDirection>[];
    final finely = <TraversalDirection>[];
    final panel = await tester.showComponent(
      _Walk(moves: moves, finely: finely),
    );
    await panel.tapOn(find.text("Block away"));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await panel.settle();

    expect(finely, [TraversalDirection.right, TraversalDirection.up]);
    expect(moves, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
