import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<(PanelDriver, List<String>)> show(WidgetTester tester) async {
    final pressed = <String>[];
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: RevealedActions(
            actions: [
              Button.icon(
                label: "Clear",
                onPressed: () => pressed.add("Clear"),
                icon: const Icon(Icons.close),
              ),
            ],
            child: Button(
              onPressed: () => pressed.add("Fill"),
              label: "Fill",
              strength: ButtonStrength.solid,
            ),
          ),
        ),
      ),
    );
    return (panel, pressed);
  }

  double shown(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byTooltip("Clear"),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  /// Connects a mouse that points at nothing.
  Future<TestGesture> mouse(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pumpAndSettle();
    return mouse;
  }

  testWidgets("the actions show while the mouse is over the control and keep "
      "their space", (tester) async {
    await show(tester);
    final pointer = await mouse(tester);
    final place = tester.getRect(find.widgetWithText(Button, "Fill"));
    expect(shown(tester), 0);

    await pointer.moveTo(tester.getCenter(find.text("Fill")));
    await tester.pumpAndSettle();
    expect(shown(tester), 1);
    expect(tester.getRect(find.widgetWithText(Button, "Fill")), place);

    await pointer.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(shown(tester), 0);
  });

  testWidgets("the keyboard reaches the actions from the control", (
    tester,
  ) async {
    final (_, pressed) = await show(tester);
    await mouse(tester);

    Focus.of(tester.element(find.text("Fill"))).requestFocus();
    await tester.pumpAndSettle();
    expect(shown(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(pressed, ["Clear"]);
    expect(shown(tester), 1);
  });

  testWidgets("without a mouse one touch runs an action", (tester) async {
    final (_, pressed) = await show(tester);

    expect(shown(tester), 1);
    await tester.tap(find.byTooltip("Clear"));
    expect(pressed, ["Clear"]);
  });

  testWidgets("beside a mouse the first touch shows the actions and the next "
      "runs one", (tester) async {
    final (_, pressed) = await show(tester);
    await mouse(tester);

    await tester.tap(find.byTooltip("Clear"), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pressed, isEmpty);
    expect(shown(tester), 1);

    await tester.tap(find.byTooltip("Clear"));
    expect(pressed, ["Clear"]);
  });
}
