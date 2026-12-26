import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const handle = "Resize dimension";

void main() {
  testWidgets("dragging right grows the pane by the default resolver", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      ResizablePane(initialSize: 300, minSize: 150, maxSize: 700),
    );
    expect(panel.boundsOf("Pane").width, 300);

    await panel.dragBy(panel.labeled(handle), const Offset(80, 0));

    expect(panel.boundsOf("Pane").width, 380);
  });

  testWidgets("a custom resolver inverts the drag", (tester) async {
    final panel = await tester.showComponent(
      ResizablePane(
        initialSize: 300,
        minSize: 150,
        maxSize: 700,
        resolver: (size, delta) => size - delta,
      ),
    );

    await panel.dragBy(panel.labeled(handle), const Offset(80, 0));

    expect(panel.boundsOf("Pane").width, 220);
  });

  testWidgets("dragging stops at the minimum and maximum size", (tester) async {
    final panel = await tester.showComponent(
      ResizablePane(initialSize: 300, minSize: 200, maxSize: 400),
    );

    await panel.dragBy(panel.labeled(handle), const Offset(500, 0));
    expect(panel.boundsOf("Pane").width, 400);

    await panel.dragBy(panel.labeled(handle), const Offset(-1000, 0));
    expect(panel.boundsOf("Pane").width, 200);
  });

  testWidgets("dragging down grows a vertical pane", (tester) async {
    final panel = await tester.showComponent(
      ResizablePane(
        axis: Axis.vertical,
        initialSize: 200,
        minSize: 100,
        maxSize: 500,
      ),
    );
    expect(panel.boundsOf("Pane").height, 200);

    await panel.dragBy(panel.labeled(handle), const Offset(0, 60));

    expect(panel.boundsOf("Pane").height, 260);
  });

  testWidgets("keyboard and semantic resizing share the bounded operation", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      ResizablePane(initialSize: 300, minSize: 280, maxSize: 312),
    );

    await panel.tapOn(panel.labeled(handle));
    await panel.press(LogicalKeyboardKey.enter);
    await panel.press(LogicalKeyboardKey.arrowRight);
    expect(panel.boundsOf("Pane").width, 308);
    await panel.press(LogicalKeyboardKey.arrowRight);
    expect(panel.boundsOf("Pane").width, 312);
    await panel.press(LogicalKeyboardKey.home);
    expect(panel.boundsOf("Pane").width, 280);

    tester.semantics.increase(find.semantics.byLabel(handle));
    await panel.settle();
    expect(panel.boundsOf("Pane").width, 288);
  });

  testWidgets(
    "arrows resize only between Enter and Escape, as the user hears",
    (tester) async {
      final panel = await tester.showComponent(
        ResizablePane(initialSize: 300, minSize: 150, maxSize: 700),
      );
      await panel.tapOn(panel.labeled(handle));

      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.boundsOf("Pane").width, 300);
      expect(
        tester.getSemantics(panel.labeled(handle)).getSemanticsData().hint,
        "Press Enter to resize",
      );

      await panel.press(LogicalKeyboardKey.enter);
      expect(
        tester.getSemantics(panel.labeled(handle)).getSemanticsData().hint,
        startsWith("Resizing"),
      );
      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.boundsOf("Pane").width, 308);

      await panel.press(LogicalKeyboardKey.escape);
      await panel.press(LogicalKeyboardKey.arrowRight);
      expect(panel.boundsOf("Pane").width, 308);
      expect(
        tester.getSemantics(panel.labeled(handle)).getSemanticsData().hint,
        "Press Enter to resize",
      );
    },
  );

  testWidgets("the action row teaches how to resize by keyboard", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ResizablePane(initialSize: 300, minSize: 150, maxSize: 700),
          SizedBox(width: 1000, child: ActionRow()),
        ],
      ),
    );
    expect(find.text("Resize"), findsNothing);

    await panel.tapOn(panel.labeled(handle));
    expect(find.text("Resize"), findsOneWidget);
    expect(find.text("Change size"), findsNothing);

    await panel.press(LogicalKeyboardKey.enter);
    expect(find.text("Resize"), findsNothing);
    expect(find.text("Change size"), findsOneWidget);
    expect(find.text("Done"), findsOneWidget);

    await panel.press(LogicalKeyboardKey.escape);
    expect(find.text("Resize"), findsOneWidget);
  });

  testWidgets("a double click or a key brings the normal size back", (
    tester,
  ) async {
    final panel = await tester.showComponent(
      ResizablePane(initialSize: 300, minSize: 150, maxSize: 700),
    );
    await panel.dragBy(panel.labeled(handle), const Offset(80, 0));
    expect(panel.boundsOf("Pane").width, 380);

    await tester.tap(panel.labeled(handle));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(panel.labeled(handle));
    await panel.settle();
    expect(panel.boundsOf("Pane").width, 300);

    await panel.press(LogicalKeyboardKey.enter);
    await panel.press(LogicalKeyboardKey.arrowRight);
    expect(panel.boundsOf("Pane").width, 308);
    await panel.press(LogicalKeyboardKey.slash);
    expect(panel.boundsOf("Pane").width, 300);
  });

  testWidgets("two slow clicks on the handle keep the size", (tester) async {
    final panel = await tester.showComponent(
      ResizablePane(initialSize: 300, minSize: 150, maxSize: 700),
    );
    await panel.dragBy(panel.labeled(handle), const Offset(80, 0));

    await tester.tap(panel.labeled(handle));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(panel.labeled(handle));
    await panel.settle();

    expect(panel.boundsOf("Pane").width, 380);
  });

  testWidgets("a disabled handle does not resize the pane", (tester) async {
    final panel = await tester.showComponent(
      ResizablePane(
        initialSize: 320,
        minSize: 200,
        maxSize: 600,
        enabled: false,
      ),
    );
    final edge = panel.boundsOf("Pane").centerLeft;

    await tester.dragFrom(edge - const Offset(2, 0), const Offset(80, 0));
    await panel.settle();

    expect(panel.boundsOf("Pane").width, 320);
  });
}
