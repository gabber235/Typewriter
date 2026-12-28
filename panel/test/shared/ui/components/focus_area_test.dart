import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  /// A town with a street, a street with a house, and a house with two rooms.
  Widget town() => Column(
    children: [
      Button(label: "Before", autofocus: true, onPressed: () {}),
      FocusArea(
        child: Column(
          children: [
            Button(label: "Square", onPressed: () {}),
            FocusArea(
              child: Column(
                children: [
                  Button(label: "Lantern", onPressed: () {}),
                  FocusArea(
                    child: Column(
                      children: [
                        Button(label: "Kitchen", onPressed: () {}),
                        Button(label: "Attic", onPressed: () {}),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      Button(label: "After", onPressed: () {}),
    ],
  );

  /// The button the keyboard is on, or how many areas deep it stands on one.
  String at(WidgetTester tester) {
    final context = primaryFocus!.context!;
    final button = context.findAncestorWidgetOfExactType<Button>();
    if (button != null) return button.label;
    var depth = 0;
    context.visitAncestorElements((element) {
      if (element.widget is FocusArea) depth++;
      return true;
    });
    return "area $depth";
  }

  for (final (name, down) in [
    ("arrows", LogicalKeyboardKey.arrowDown),
    ("letters", LogicalKeyboardKey.keyJ),
  ]) {
    testWidgets(
      "the $name go through areas inside areas, one level at a time",
      (tester) async {
        final panel = await tester.showComponent(town());
        Future<void> go(LogicalKeyboardKey key, String to) async {
          await panel.press(key);
          expect(at(tester), to);
        }

        await go(down, "area 1");
        await go(down, "After");
        await go(LogicalKeyboardKey.arrowUp, "area 1");

        await go(LogicalKeyboardKey.enter, "Square");
        await go(down, "area 2");
        await go(LogicalKeyboardKey.enter, "Lantern");
        await go(down, "area 3");
        await go(LogicalKeyboardKey.enter, "Kitchen");
        await go(down, "Attic");

        await go(LogicalKeyboardKey.escape, "area 3");
        await go(LogicalKeyboardKey.enter, "Attic");
        await go(LogicalKeyboardKey.escape, "area 3");
        await go(LogicalKeyboardKey.escape, "area 2");
        await go(LogicalKeyboardKey.escape, "area 1");
        await go(down, "After");
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  }

  testWidgets("moving past the last thing inside goes on to what is outside", (
    tester,
  ) async {
    final panel = await tester.showComponent(town());
    Future<void> go(LogicalKeyboardKey key, String to) async {
      await panel.press(key);
      expect(at(tester), to);
    }

    Focus.of(tester.element(find.text("Attic"))).requestFocus();
    await panel.settle();
    await go(LogicalKeyboardKey.arrowRight, "Attic");
    await go(LogicalKeyboardKey.arrowDown, "After");
    await go(LogicalKeyboardKey.arrowUp, "area 1");

    Focus.of(tester.element(find.text("Kitchen"))).requestFocus();
    await panel.settle();
    await go(LogicalKeyboardKey.arrowUp, "Lantern");
    await go(LogicalKeyboardKey.arrowUp, "Square");
    await go(LogicalKeyboardKey.arrowUp, "Before");
    await go(LogicalKeyboardKey.arrowUp, "Before");
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets("the keyboard can land deep at once, and Tab stays there", (
    tester,
  ) async {
    final panel = await tester.showComponent(town());
    FocusNode room(String name) => Focus.of(tester.element(find.text(name)));
    room("Kitchen").requestFocus();
    await panel.settle();
    expect(at(tester), "Kitchen");
    await panel.press(LogicalKeyboardKey.tab);
    expect(at(tester), "Attic");
    await panel.press(LogicalKeyboardKey.tab);
    expect(at(tester), "Kitchen");
    await panel.press(LogicalKeyboardKey.escape);
    expect(at(tester), "area 3");
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
