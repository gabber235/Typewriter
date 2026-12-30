import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  testWidgets("a slow frame delays an animation instead of skipping it", (
    tester,
  ) async {
    final motion = AnimationController(
      vsync: const SteadyTickers(TestVSync()),
      duration: const Duration(milliseconds: 340),
    );
    addTearDown(motion.dispose);
    unawaited(motion.forward());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    expect(motion.value, closeTo(0.1, 0.001));

    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(SteadyTickers.step);
    }
    expect(motion.isCompleted, isTrue);
  });
}
