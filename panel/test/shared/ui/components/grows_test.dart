import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  for (final size in const [Size(160, 120), Size(760, 560)]) {
    testWidgets("something of ${size.width} wide grows from its opener and no "
        "further than a menu does", (tester) async {
      final presence = AnimationController(vsync: tester);
      addTearDown(presence.dispose);
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          Align(
            alignment: Alignment.topLeft,
            child: Grows(
              presence: presence,
              from: () => Rect.zero,
              child: SizedBox.fromSize(size: size),
            ),
          ),
        ),
        motion: true,
      );
      presence.value = 0.01;
      await tester.pump();

      final motion = tester.layers.whereType<TransformLayer>().last.transform!;
      final box = Offset.zero & size;
      final shown = MatrixUtils.transformRect(motion, box);
      expect(shown.topLeft, Offset.zero, reason: "it hangs on its opener");
      final far = box.bottomRight - shown.bottomRight;
      expect(far.dx, inInclusiveRange(8, 32));
      expect(far.dy, inInclusiveRange(8, 32));
    });
  }

  testWidgets("a popup that closes only leaves its picture for a moment", (
    tester,
  ) async {
    final controller = AnchoredPopupController();
    addTearDown(controller.dispose);
    var pressed = 0;
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: AnchoredPopup(
            controller: controller,
            builder: (context, show) => Button(label: "Open", onPressed: show),
            popupBuilder: (context, close) =>
                Button(label: "Inside", onPressed: () => pressed++),
          ),
        ),
      ),
      motion: true,
    );
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    final inside = tester.getCenter(find.text("Inside"));

    controller.close();
    await tester.pump(_frame);
    await tester.pump(_frame);
    expect(find.text("Inside"), findsOneWidget);
    await tester.tapAt(inside);
    await tester.pumpAndSettle();
    expect(pressed, 0);
    expect(find.text("Inside"), findsNothing);

    // Opening again on the way out turns it around.
    controller.openFocused();
    await tester.pumpAndSettle();
    controller.close();
    await tester.pump(_frame);
    controller.openFocused();
    await tester.pumpAndSettle();
    await tester.tap(find.text("Inside"));
    expect(pressed, 1);
  });
}
