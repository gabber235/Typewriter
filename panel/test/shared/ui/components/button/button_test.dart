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

  Future<PanelDriver> show(
    WidgetTester tester,
    Widget button, {
    bool motion = false,
  }) => tester.showComponent(Center(child: button), motion: motion);

  testWidgets("a press goes down once and stays down while the action runs", (
    tester,
  ) async {
    final answer = Completer<void>();
    await show(
      tester,
      Button(label: "Publish", onPressed: () => answer.future),
      motion: true,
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
      Button.icon(
        label: "Refresh",
        icon: const Icon(Icons.refresh),
        onPressed: () {},
      ),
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

  testWidgets("a button waits quietly for the dialog it opened", (
    tester,
  ) async {
    final work = Completer<void>();
    await show(
      tester,
      Builder(
        builder: (context) => Button(
          label: "Remove",
          busyLabel: "Removing",
          onPressed: () async {
            await showAdvancedDialog<void>(
              context: context,
              builder: (context) => Button(
                label: "Sure",
                onPressed: () => Navigator.of(context).pop(),
              ),
            );
            await work.future;
          },
        ),
      ),
    );

    await tester.tap(find.text("Remove"));
    await wait(tester, const Duration(milliseconds: 600));
    expect(find.text("Remove"), findsOneWidget);

    await tester.tap(find.text("Sure"));
    await wait(tester, const Duration(milliseconds: 900));
    expect(find.bySemanticsLabel("Removing, in progress"), findsOneWidget);
    work.complete();
    await wait(tester, const Duration(seconds: 1));
  });

  testWidgets("a controller presses the button from somewhere else", (
    tester,
  ) async {
    var runs = 0;
    final answer = Completer<void>();
    final controller = ButtonController();
    addTearDown(controller.dispose);
    await show(
      tester,
      Button(
        label: "Connect",
        controller: controller,
        onPressed: () {
          runs++;
          return answer.future;
        },
      ),
    );

    controller
      ..press()
      ..press();
    await wait(tester, const Duration(milliseconds: 300));
    expect(runs, 1);
    expect(controller.running, isTrue);
    answer.complete();
    await wait(tester, const Duration(milliseconds: 300));
    expect(controller.running, isFalse);
  });

  testWidgets("work that began elsewhere keeps a button busy", (tester) async {
    var runs = 0;
    final working = ValueNotifier(false);
    addTearDown(working.dispose);
    await show(
      tester,
      ValueListenableBuilder(
        valueListenable: working,
        builder: (_, working, _) =>
            Button(label: "Retry", working: working, onPressed: () => runs++),
      ),
    );
    working.value = true;
    await wait(tester, const Duration(milliseconds: 300));

    expect(find.bySemanticsLabel("Retry, in progress"), findsOneWidget);
    await tester.tap(find.byType(Button));
    await wait(tester, const Duration(milliseconds: 300));
    expect(runs, 0);
  });

  testWidgets("a button that is switched on says so", (tester) async {
    await show(
      tester,
      Button.icon(
        label: "Follow",
        icon: const Icon(Icons.link),
        selected: true,
        onPressed: () {},
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel("Follow")),
      isSemantics(isButton: true, isSelected: true),
    );
  });

  testWidgets("a button grows with the text a person enlarges", (tester) async {
    Future<(double, double)> at(double scale) async {
      await show(
        tester,
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Button(
            label: "Publish",
            icon: const Icon(Icons.add),
            onPressed: () {},
          ),
        ),
      );
      return (
        tester.getSize(find.byType(Button)).height,
        tester.getSize(find.byType(Icon)).height,
      );
    }

    final (height, icon) = await at(1);
    final (largeHeight, largeIcon) = await at(2);

    expect(largeHeight, greaterThan(height * 1.3));
    expect(largeIcon, greaterThan(icon * 1.3));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("a button short of room cuts its label and keeps its key", (
    tester,
  ) async {
    final panel = await show(
      tester,
      SizedBox(
        width: 150,
        child: Button(
          label: "Create this with a long label",
          icon: const Icon(Icons.add),
          command: ItemCommands.create,
          onPressed: () {},
        ),
      ),
    );

    expect(panel.shows("N"), isTrue);
    expect(
      tester.getRect(find.text("N")).right,
      lessThan(tester.getRect(find.byType(Button)).right),
    );
  });

  testWidgets("a value that is too long goes on below, and one that fits "
      "leaves the button as high as any", (tester) async {
    Future<Size> sizeOf(String label, {Widget? trailing}) async {
      await show(
        tester,
        SizedBox(
          width: 180,
          child: Button(label: label, trailing: trailing, onPressed: () {}),
        ),
      );
      return tester.getSize(find.byType(ButtonLabel));
    }

    double button() => tester.getSize(find.byType(Button)).height;
    const arrow = Icon(Icons.arrow_drop_down);
    const long = "A list of numbers by the name of a player";

    final plain = await sizeOf("Number");
    final high = button();
    expect((await sizeOf("Number", trailing: arrow)).height, plain.height);
    expect(button(), high);

    expect((await sizeOf(long)).height, plain.height);
    expect(button(), high);
    expect(
      (await sizeOf(long, trailing: arrow)).height,
      greaterThan(plain.height * 1.5),
    );
    expect(button(), greaterThan(high));
  });

  testWidgets("a button on a phone shows no key", (tester) async {
    final panel = await tester.pumpPanel(
      [window(const Size(390, 844))],
      at: PanelLocation.component(
        Center(
          child: Button(
            label: "Create",
            command: ItemCommands.create,
            onPressed: () {},
          ),
        ),
      ),
    );

    expect(panel.shows("Create"), isTrue);
    expect(panel.shows("N"), isFalse);
  });
}
