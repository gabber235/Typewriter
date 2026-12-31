import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("light falls on a surface only while it can be clicked", (
    tester,
  ) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final panel = await tester.showComponent(
      Center(
        child: ValueListenableBuilder(
          valueListenable: active,
          builder: (_, active, _) => Shine(
            active: active,
            child: const SizedBox(width: 200, height: 40),
          ),
        ),
      ),
    );
    final light = paints..rect();
    final surface = find.byType(Shine);
    expect(surface, isNot(light));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(surface));
    await panel.settle();
    expect(surface, light);

    active.value = false;
    await panel.settle();
    expect(surface, isNot(light));

    active.value = true;
    await panel.settle();
    await mouse.moveTo(Offset.zero);
    await panel.settle();
    expect(surface, isNot(light));
  });
}
