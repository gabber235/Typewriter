import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  late PanelDriver panel;
  late Teller notices;

  Future<void> open(WidgetTester tester) async {
    panel = await tester.showComponent(
      Builder(
        builder: (context) {
          notices = Teller.of(context);
          return const SizedBox.shrink();
        },
      ),
    );
  }

  testWidgets("only the last thing done can be undone", (tester) async {
    await open(tester);
    final undone = <String>[];
    void offer(String name) =>
        notices.done("Filled $name", undo: () => undone.add(name));

    offer("spot");
    await panel.settle();
    notices.problem("The player left");
    offer("item");
    offer("title");
    await panel.settle();

    expect(find.text("The player left"), findsOneWidget);
    expect(find.text("Filled spot"), findsNothing);
    expect(find.text("Filled item"), findsNothing);
    await tester.tap(find.text("Undo"));
    await panel.settle();
    expect(undone, ["title"]);
    expect(find.text("Filled title"), findsNothing);
    expect(find.text("The player left"), findsOneWidget);
  });

  testWidgets("the corner starts at the top, or below an app bar", (
    tester,
  ) async {
    Future<double> topOf(Widget page) async {
      late BuildContext here;
      final panel = await tester.showComponent(
        Builder(
          builder: (context) {
            here = context;
            return page;
          },
        ),
      );
      Teller.of(here).problem("The player left");
      await panel.settle();
      return tester.getTopLeft(find.text("The player left")).dy;
    }

    const bar = SizedBox(width: 1200, height: 700);
    final alone = await topOf(bar);
    expect(alone, lessThan(40));
    expect(
      await topOf(const NoticesBelow(child: bar)),
      greaterThan(tester.getRect(find.byWidget(bar)).bottom),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("the corner leaves the buttons of the window free", (
    tester,
  ) async {
    late BuildContext here;
    final panel = await tester.pumpPanel(
      [windowBar(const WindowControls(right: WindowButton.values))],
      at: PanelLocation.component(
        Builder(
          builder: (context) {
            here = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    Teller.of(here).problem("The player left");
    await panel.settle();
    expect(
      tester.getTopLeft(find.text("The player left")).dy,
      greaterThan(WindowBar.height),
    );
  });

  testWidgets("telling the same again shows it once, and the oldest makes "
      "room for a fourth", (tester) async {
    await open(tester);
    notices
      ..problem("One")
      ..problem("Two")
      ..problem("Two")
      ..problem("Three");
    await panel.settle();
    expect(find.text("One"), findsOneWidget);
    expect(find.text("Two"), findsOneWidget);

    notices.problem("Four");
    await panel.settle();
    expect(find.text("One"), findsNothing);
    for (final left in ["Two", "Three", "Four"]) {
      expect(find.text(left), findsOneWidget);
    }
  });

  testWidgets("a notice leaves by itself, but never while a person points at "
      "it", (tester) async {
    await open(tester);
    notices.done("Join code copied");
    await panel.settle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: tester.getCenter(find.text("Join code copied")),
    );
    await panel.settle();
    await tester.pump(const Duration(seconds: 30));
    await panel.settle();
    expect(find.text("Join code copied"), findsOneWidget);

    await mouse.moveTo(Offset.zero);
    await panel.settle();
    await tester.pump(const Duration(seconds: 10));
    await panel.settle();
    expect(find.text("Join code copied"), findsNothing);
  });

  testWidgets("a notice goes away when dismissed or swiped up", (tester) async {
    await open(tester);
    notices.problem("The Realm is away");
    await panel.settle();
    await tester.tap(find.bySemanticsLabel("Dismiss"));
    await panel.settle();
    expect(find.text("The Realm is away"), findsNothing);

    notices.problem("The player left");
    await panel.settle();
    await tester.drag(find.text("The player left"), const Offset(0, -60));
    await panel.settle();
    expect(find.text("The player left"), findsNothing);
  });

  group("at the thing it is about", () {
    late BuildContext thing;
    final undone = <String>[];

    Future<void> openThing(WidgetTester tester) async {
      undone.clear();
      panel = await tester.showComponent(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Builder(
              builder: (context) {
                thing = context;
                return const SizedBox(width: 80, height: 32);
              },
            ),
            const SizedBox(height: 300),
            const Text("Elsewhere"),
          ],
        ),
      );
    }

    bool pointsAtThing(WidgetTester tester, String message) {
      final box = thing.findRenderObject()! as RenderBox;
      final target = box.localToGlobal(Offset.zero) & box.size;
      final card = tester.getRect(find.text(message));
      return (card.center - target.center).distance < 160;
    }

    testWidgets("what was only good to know leaves once a person goes on", (
      tester,
    ) async {
      await openThing(tester);
      Teller.of(thing).done("Copied");
      await panel.settle();
      expect(pointsAtThing(tester, "Copied"), isTrue);
      await tester.tap(find.text("Elsewhere"), warnIfMissed: false);
      await panel.settle();
      expect(find.text("Copied"), findsNothing);
    });

    testWidgets("what can be undone waits in the corner once a person goes "
        "on", (tester) async {
      await openThing(tester);
      Teller.of(thing).done("Filled", undo: () => undone.add("Filled"));
      await panel.settle();
      expect(pointsAtThing(tester, "Filled"), isTrue);
      await tester.tap(find.text("Elsewhere"), warnIfMissed: false);
      await panel.settle();
      expect(find.text("Filled"), findsOneWidget);
      expect(pointsAtThing(tester, "Filled"), isFalse);
      await tester.tap(find.text("Undo"));
      expect(undone, ["Filled"]);
    });

    testWidgets("the undo keys take it back until a person does anything "
        "else", (tester) async {
      Future<void> undoKeys() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await panel.settle();
      }

      await openThing(tester);
      Teller.of(thing).done("Filled", undo: () => undone.add("first"));
      await panel.settle();
      await undoKeys();
      expect(undone, ["first"]);

      Teller.of(thing).done("Filled", undo: () => undone.add("second"));
      await panel.settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await panel.settle();
      await undoKeys();
      expect(undone, ["first"]);
    });
  });
}
