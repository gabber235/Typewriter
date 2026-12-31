import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  const hold = ButtonHold.heavy("The draft is gone for good.");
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
      motion: !still,
    );
    await tester.pump();
    return runs;
  }

  for (final still in [false, true]) {
    testWidgets("a button acts once it was held long enough, "
        "${still ? "without" : "with"} motion", (tester) async {
      final runs = await show(tester, still: still);
      final finger = await tester.startGesture(tester.getCenter(button));
      await wait(tester, 1200);
      expect(runs, isEmpty);
      await wait(tester, 300);
      expect(runs, ["discard"]);
      await wait(tester, 2000);
      expect(runs, hasLength(1), reason: "one hold is one action");
      await finger.up();
      await wait(tester, 2500);
    });
  }

  test("the more is lost, the longer and the harder it is", () {
    const weights = HoldWeight.values;
    expect(
      weights.map((weight) => weight.time),
      weights.map((weight) => weight.time).sorted((a, b) => a.compareTo(b)),
    );
    double hardest(HoldWeight weight) => [
      for (var step = 0; step <= 1000; step++) weight.shake(step / 1000).abs(),
    ].max;
    expect(hardest(HoldWeight.light), 0);
    expect(
      hardest(HoldWeight.permanent),
      greaterThan(hardest(HoldWeight.heavy)),
    );
    for (final weight in weights) {
      var last = 0.0;
      for (var step = 0; step <= 1000; step++) {
        final filled = weight.filled(step / 1000);
        expect(filled, greaterThanOrEqualTo(last - 1e-9));
        last = filled;
      }
      expect(weight.filled(0), 0);
      expect(last, closeTo(1, 1e-9));
    }
  });

  testWidgets("the words leave with the pointer, and the next button says its "
      "own at once", (tester) async {
    await tester.showComponent(
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 60,
        children: [
          for (final name in ["Ada", "Bram"])
            Button(
              label: name,
              hold: ButtonHold.heavy("$name is gone."),
              onPressed: () {},
            ),
        ],
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(button.first));
    await wait(tester, 600);
    expect(find.text("Ada is gone."), findsOne);

    await mouse.down(tester.getCenter(button.first));
    await wait(tester, 100);
    await mouse.up();
    await mouse.moveTo(tester.getCenter(button.last));
    await wait(tester, 200);
    expect(find.text("Ada is gone."), findsNothing);
    expect(find.text("Bram is gone."), findsOne);
    await mouse.removePointer();
    await wait(tester, 2500);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("the words keep still while the button shakes", (tester) async {
    await tester.showComponent(
      Center(
        child: Button(
          label: "Delete realm",
          hold: const ButtonHold.permanent("All 12 books are gone."),
          onPressed: () {},
        ),
      ),
      motion: true,
    );
    final finger = await tester.startGesture(tester.getCenter(button));
    await wait(tester, 400);
    final words = [
      find.text("Hold to delete realm"),
      find.text("All 12 books are gone."),
    ];
    List<Rect> places() => [for (final word in words) tester.getRect(word)];
    final before = places();
    final button0 = tester.getTopLeft(find.text("Delete realm"));
    var shook = 0.0;
    for (var frame = 0; frame < 170; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(places(), before);
      shook = max(
        shook,
        (tester.getTopLeft(find.text("Delete realm")) - button0).dx.abs(),
      );
    }
    expect(shook, greaterThan(1));
    await finger.up();
    await wait(tester, 4000);
  });

  testWidgets("a short press says to hold and what that does", (tester) async {
    var rowTaps = 0;
    final runs = await show(tester, onRowTap: () => rowTaps++);
    await tester.tap(button);
    await wait(tester, 300);
    expect(find.text("Keep holding to discard"), findsOneWidget);
    expect(find.text("The draft is gone for good."), findsOneWidget);
    await wait(tester, 2500);
    expect(find.text("Keep holding to discard"), findsNothing);
    expect(runs, isEmpty);
    expect(rowTaps, 0, reason: "the row around it stays as it was");
  });

  test("a hold away from its button names what it is about", () {
    const hold = ButtonHold.light("You can undo this.", about: "HELLO");
    expect(hold.ask("Delete"), "Hold to delete HELLO");
    expect(hold.ask("Delete", slipped: true), "Keep holding to delete HELLO");
    expect(hold.spoken("Delete"), "Hold to delete HELLO. You can undo this.");
    expect(const ButtonHold.light("").spoken("Delete"), "Hold to delete");
  });

  testWidgets("what takes time gets ready as a hold begins", (tester) async {
    final happened = <String>[];
    await tester.showComponent(
      Center(
        child: Button(
          label: "Discard",
          hold: ButtonHold.light("", onStart: () => happened.add("ready")),
          onPressed: () => happened.add("discard"),
        ),
      ),
    );

    await tester.hold(button, weight: HoldWeight.light);
    await wait(tester, 2500);

    expect(happened, ["ready", "discard"]);
  });

  testWidgets("holding again goes on from where a person let go", (
    tester,
  ) async {
    final runs = await show(tester);
    final center = tester.getCenter(button);
    final slip = await tester.startGesture(center);
    await wait(tester, 1000);
    await slip.up();
    await wait(tester, 160);
    final again = await tester.startGesture(center);
    await wait(tester, 800);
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
    await wait(tester, 1600);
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
      await wait(tester, 850);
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
    await wait(tester, 1550);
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
