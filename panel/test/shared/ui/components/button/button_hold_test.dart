import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const hold = ButtonHold.light("The draft is gone for good.");
  final button = find.byType(Button);

  Future<void> wait(WidgetTester tester, int milliseconds) async {
    for (var spent = 0; spent < milliseconds; spent += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<List<String>> show(
    WidgetTester tester, {
    ButtonController? controller,
    VoidCallback? onRowTap,
    VoidCallback? onRowLongPress,
    bool still = false,
  }) async {
    final runs = <String>[];
    await tester.showComponent(
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Center(
            child: GestureDetector(
              onTap: onRowTap,
              onLongPress: onRowLongPress,
              child: Button(
                label: "Discard",
                hold: hold,
                controller: controller,
                onPressed: () => runs.add("discard"),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return runs;
  }

  for (final still in [false, true]) {
    testWidgets("a button acts once it was held long enough, "
        "${still ? "without" : "with"} motion", (tester) async {
      final runs = await show(tester, still: still);
      final finger = await tester.startGesture(tester.getCenter(button));
      await wait(tester, 1000);
      expect(runs, isEmpty);
      await wait(tester, 300);
      expect(runs, ["discard"]);
      await wait(tester, 2000);
      expect(runs, hasLength(1), reason: "one hold is one action");
      await finger.up();
      await wait(tester, 2500);
    });
  }

  testWidgets("a short press says to hold and what that does", (tester) async {
    var rowTaps = 0;
    final runs = await show(tester, onRowTap: () => rowTaps++);
    await tester.tap(button);
    await wait(tester, 300);
    expect(find.text("Hold to discard", findRichText: true), findsOneWidget);
    expect(find.text("The draft is gone for good."), findsOneWidget);
    await wait(tester, 2500);
    expect(runs, isEmpty);
    expect(rowTaps, 0, reason: "the row around it stays as it was");
  });

  testWidgets("holding again goes on from where a person let go", (
    tester,
  ) async {
    final runs = await show(tester);
    final center = tester.getCenter(button);
    final slip = await tester.startGesture(center);
    await wait(tester, 900);
    await slip.up();
    await wait(tester, 160);
    final again = await tester.startGesture(center);
    await wait(tester, 640);
    expect(runs, ["discard"]);
    await again.up();
    await wait(tester, 2500);
  });

  testWidgets("moving off the button is no", (tester) async {
    final runs = await show(tester);
    final finger = await tester.startGesture(tester.getCenter(button));
    await wait(tester, 600);
    await finger.moveBy(const Offset(0, 120));
    await wait(tester, 2000);
    expect(runs, isEmpty);
    await finger.up();
    await wait(tester, 2500);
  });

  testWidgets("a row that waits for a long press does not end the hold", (
    tester,
  ) async {
    var rowPresses = 0;
    final runs = await show(tester, onRowLongPress: () => rowPresses++);
    final finger = await tester.startGesture(tester.getCenter(button));
    await wait(tester, 1400);
    await finger.up();
    expect(runs, ["discard"]);
    expect(rowPresses, 0);
    await wait(tester, 2500);
  });

  for (final (name, key) in [
    ("Enter", LogicalKeyboardKey.enter),
    ("Space", LogicalKeyboardKey.space),
  ]) {
    testWidgets("$name has to be held too", (tester) async {
      final runs = await show(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(key);
      await wait(tester, 2500);
      expect(runs, isEmpty);

      await tester.sendKeyDownEvent(key);
      await wait(tester, 700);
      await tester.sendKeyRepeatEvent(key);
      await wait(tester, 600);
      expect(runs, hasLength(1));
      for (var repeat = 0; repeat < 20; repeat++) {
        await tester.sendKeyRepeatEvent(key);
        await wait(tester, 100);
      }
      expect(runs, hasLength(1), reason: "until the key was let go");
      await tester.sendKeyUpEvent(key);
      await wait(tester, 2500);
    });
  }

  testWidgets("a press from somewhere else lasts as long as its key", (
    tester,
  ) async {
    final controller = ButtonController();
    addTearDown(controller.dispose);
    final runs = await show(tester, controller: controller);
    controller.press();
    await wait(tester, 3000);
    expect(runs, isEmpty, reason: "no key holds it");

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
    controller.press();
    await wait(tester, 1300);
    expect(runs, ["discard"]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
    await wait(tester, 2500);
  });

  testWidgets("a screen reader hears what happens and then acts at once", (
    tester,
  ) async {
    final runs = await show(tester);
    final node = tester.getSemantics(find.bySemanticsLabel("Discard"));
    expect(node.hint, "Hold to discard. The draft is gone for good.");
    tester.semantics.tap(find.semantics.byLabel("Discard"));
    await wait(tester, 100);
    expect(runs, ["discard"]);
    await wait(tester, 2500);
  });
}
