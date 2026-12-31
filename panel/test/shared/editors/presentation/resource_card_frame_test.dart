import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final ticket = PresentationOutline(
    shape: skir.PresentationShape(
      top: skir.PresentationEdge(
        steps: [
          skir.PresentationEdgeStep.createRun(
            length: skir.PresentationEdgeLength.wrapPixels(43),
            depth: 0,
            smooth: false,
          ),
          skir.PresentationEdgeStep.createBite(radius: 7),
        ],
      ),
      bottom: null,
    ),
  );

  Future<void> show(
    WidgetTester tester, {
    PresentationInteraction interaction = const PresentationInteraction(),
    Widget child = const SizedBox.expand(),
  }) => tester.showComponent(
    PresentationInteractionScope(
      value: interaction,
      child: SizedBox(
        width: 200,
        height: 50,
        child: ResourceCardFrame(
          outline: ticket,
          ink: AccentGround.sign,
          child: child,
        ),
      ),
    ),
  );

  Future<void> pointAt(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(ResourceCardFrame)));
    await tester.pumpAndSettle();
  }

  final lit = paints
    ..clipPath(
      pathMatcher: isPathThat(
        includes: const [Offset(20, 3), Offset(100, 3), Offset(50, 10)],
        excludes: const [Offset(50, 4)],
      ),
    );

  testWidgets(
    "light falls on a card where the pointer is, inside its outline",
    (tester) async {
      await show(tester);
      expect(find.byType(ResourceCardFrame), isNot(lit));

      await pointAt(tester);
      expect(find.byType(ResourceCardFrame), lit);
    },
  );

  testWidgets("no light falls on a card nobody can click", (tester) async {
    await show(
      tester,
      interaction: const PresentationInteraction(disabled: true),
    );
    await pointAt(tester);
    expect(find.byType(ResourceCardFrame), isNot(lit));
  });

  testWidgets("a card tells a name only as long as that is cut", (
    tester,
  ) async {
    const name = "The keeper of the old lighthouse on the rocks";
    final width = ValueNotifier(60.0);
    addTearDown(width.dispose);
    await show(
      tester,
      child: ValueListenableBuilder(
        valueListenable: width,
        builder: (context, width, _) => width == 0
            ? const SizedBox.shrink()
            : OverflowBox(
                minWidth: width,
                maxWidth: width,
                child: const ResourceLabel(title: name),
              ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip(name), findsOne);

    width.value = 2000;
    await tester.pumpAndSettle();
    expect(find.byTooltip(name), findsNothing);

    width.value = 60;
    await tester.pumpAndSettle();
    expect(find.byTooltip(name), findsOne);

    width.value = 0;
    await tester.pumpAndSettle();
    expect(find.byTooltip(name), findsNothing);
  });
}
