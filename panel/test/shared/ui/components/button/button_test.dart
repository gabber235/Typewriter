import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<void> wait(WidgetTester tester, Duration time) async {
    const frame = Duration(milliseconds: 16);
    for (var spent = Duration.zero; spent < time; spent += frame) {
      await tester.pump(frame);
    }
  }

  Future<PanelDriver> show(WidgetTester tester, Widget button) =>
      tester.showComponent(Center(child: button));

  testWidgets("a press goes down once and stays down while the action runs", (
    tester,
  ) async {
    final answer = Completer<void>();
    await show(
      tester,
      Button(label: "Publish", onPressed: () => answer.future),
    );
    double height() => tester.getRect(find.byType(ButtonLabel)).height;
    final rest = height();

    await tester.tap(find.text("Publish"));
    var lowest = rest;
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(height(), lessThan(lowest + 0.02), reason: "frame $frame");
      lowest = min(lowest, height());
    }
    expect(lowest, lessThan(rest));

    answer.complete();
    await wait(tester, const Duration(seconds: 1));
    expect(height(), closeTo(rest, 0.05));
  });

  testWidgets("trying again at once clears the red of the failure", (
    tester,
  ) async {
    var fails = true;
    await show(
      tester,
      Button(
        label: "Publish",
        onPressed: () {
          if (fails) throw const ApiException(code: 500, message: "No");
        },
      ),
    );
    Color? ink() =>
        tester.widget<ButtonLabel>(find.byType(ButtonLabel)).style.color;
    final normal = ink();

    await tester.tap(find.text("Publish"));
    await wait(tester, const Duration(milliseconds: 500));
    expect(ink(), isNot(normal));

    fails = false;
    await tester.tap(find.text("Publish"));
    await wait(tester, const Duration(seconds: 1));
    expect(ink(), normal);
  });

  testWidgets("an action runs once at a time and says how it goes", (
    tester,
  ) async {
    var runs = 0;
    final answer = Completer<void>();
    await show(
      tester,
      Button(
        label: "Publish",
        busyLabel: "Publishing",
        doneLabel: "Published",
        onPressed: () {
          runs++;
          return answer.future;
        },
      ),
    );

    await tester.tap(find.byType(Button));
    await wait(tester, const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel("Publishing, in progress"), findsOneWidget);
    await tester.tap(find.byType(Button));
    await wait(tester, const Duration(milliseconds: 100));
    expect(runs, 1);

    answer.complete();
    await wait(tester, const Duration(milliseconds: 500));
    expect(find.text("Published"), findsOneWidget);
    await wait(tester, const Duration(seconds: 2));
    expect(find.text("Publish"), findsOneWidget);
  });

  for (final (name, key) in [
    ("Enter", LogicalKeyboardKey.enter),
    ("Space", LogicalKeyboardKey.space),
  ]) {
    testWidgets("$name presses the button that has the focus", (tester) async {
      var runs = 0;
      final panel = await show(
        tester,
        Button(label: "Publish", onPressed: () => runs++),
      );

      await panel.press(LogicalKeyboardKey.tab);
      await panel.press(key);
      await wait(tester, const Duration(milliseconds: 500));

      expect(runs, 1);
    });
  }

  testWidgets("a button without an action cannot be pressed or focused", (
    tester,
  ) async {
    await show(tester, const Button(label: "Publish", onPressed: null));

    await tester.tap(find.text("Publish"));
    await wait(tester, const Duration(milliseconds: 300));

    expect(
      tester.getSemantics(find.bySemanticsLabel("Publish")),
      isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
    );
  });

  testWidgets("a button with only an icon says its label", (tester) async {
    await show(
      tester,
      Button.icon(label: "Refresh", icon: Icons.refresh, onPressed: () {}),
    );

    expect(find.text("Refresh"), findsNothing);
    expect(find.bySemanticsLabel("Refresh"), findsOneWidget);
    expect(find.byTooltip("Refresh"), findsOneWidget);
  });

  testWidgets("only a button that can be pressed lights up at the pointer", (
    tester,
  ) async {
    final answer = Completer<void>();
    final action = ValueNotifier<Future<void> Function()?>(() => answer.future);
    addTearDown(action.dispose);
    await show(
      tester,
      ValueListenableBuilder(
        valueListenable: action,
        builder: (_, onPressed, _) =>
            Button(label: "Publish", onPressed: onPressed),
      ),
    );
    // The light is the only rectangle a button draws.
    final glows = paints..rect();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final button = tester.getCenter(find.byType(Button));

    await mouse.moveTo(button);
    await wait(tester, const Duration(milliseconds: 500));
    expect(find.byType(Button), glows);

    await mouse.down(button);
    await mouse.up();
    await wait(tester, const Duration(milliseconds: 500));
    expect(find.byType(Button), isNot(glows));

    answer.complete();
    await wait(tester, const Duration(seconds: 1));
    expect(find.byType(Button), glows);

    action.value = null;
    await wait(tester, const Duration(milliseconds: 500));
    expect(find.byType(Button), isNot(glows));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("a ring shows which button the keyboard is on", (tester) async {
    final panel = await show(
      tester,
      Button(label: "Publish", onPressed: () {}),
    );
    final ring = paints
      ..something(
        (method, arguments) =>
            method == #drawRRect &&
            (arguments[1] as Paint).style == PaintingStyle.stroke,
      );
    expect(find.byType(Button), isNot(ring));

    await panel.press(LogicalKeyboardKey.tab);

    expect(find.byType(Button), ring);
  });
}
