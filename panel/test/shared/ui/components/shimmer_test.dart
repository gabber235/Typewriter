import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  List<BoneShape> bonesOf(WidgetTester tester) => collectBones(
    tester.renderObject(find.byKey(const ValueKey("root"))),
    surface: Colors.black,
  );

  testWidgets("text, icons and buttons each have their shape", (tester) async {
    await tester.showComponent(
      RepaintBoundary(
        key: const ValueKey("root"),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Some words"),
            const Icon(Icons.check, size: 20),
            Button(label: "Save", onPressed: () {}),
          ],
        ),
      ),
    );

    final bones = bonesOf(tester);

    expect(bones, hasLength(3));
    expect(bones[1].shape.width, bones[1].shape.height);
    expect(bones[2].shape.width, tester.getSize(find.byType(Button)).width);
    expect(bones.map((bone) => bone.ground), everyElement(isFalse));
  });

  testWidgets("a card lies below its content", (tester) async {
    await tester.showComponent(
      const SizedBox.square(
        key: ValueKey("root"),
        dimension: 200,
        child: ColoredBox(
          color: Colors.black,
          child: DecoratedBox(
            decoration: BoxDecoration(color: Colors.white),
            child: Text("Name"),
          ),
        ),
      ),
    );

    expect(bonesOf(tester).map((bone) => bone.ground), [true, false]);
  });

  testWidgets("a screen reader hears what loads and not the made up content", (
    tester,
  ) async {
    await tester.showComponent(const SizedBox.shrink());
    await tester.showComponent(
      const Shimmer(label: "members", child: Text("Somebody")),
      settle: false,
    );

    expect(find.bySemanticsLabel("Loading members"), findsOneWidget);
    expect(find.bySemanticsLabel("Somebody"), findsNothing);
  });

  testWidgets("the light crosses a phone and a desktop completely", (
    tester,
  ) async {
    late ShimmerLight light;
    await tester.showComponent(const SizedBox.shrink(), motion: true);
    await tester.showComponent(
      HookBuilder(
        builder: (context) {
          light = useShimmer();
          return const SizedBox.shrink();
        },
      ),
      settle: false,
    );
    for (final width in [390.0, 1400.0]) {
      final region = Offset.zero & Size(width, 700);
      final reached = <double>[];
      for (var frame = 0; frame < 140; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        reached.add(light.middleOver(region));
      }
      expect(reached.reduce(min), lessThan(0));
      expect(reached.reduce(max), greaterThan(light.lengthOf(region)));
    }
  });

  testWidgets("the shapes of what is missing light up under the pointer", (
    tester,
  ) async {
    await tester.showComponent(
      const SizedBox(
        width: 300,
        height: 200,
        child: Ghost(child: Center(child: Text("Some words"))),
      ),
    );
    final ghost = tester.renderObject(
      find.byWidgetPredicate((widget) => "${widget.runtimeType}" == "_Bones"),
    );
    final lit = paints
      ..rrect()
      ..rrect();
    expect(ghost, isNot(lit));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(Ghost)));
    await tester.pumpAndSettle();
    expect(ghost, lit);

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(ghost, isNot(lit));
  });
}
