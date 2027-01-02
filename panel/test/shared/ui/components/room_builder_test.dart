import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  late int builds;
  setUp(() => builds = 0);

  Widget page({
    required Size size,
    String says = "Height",
    TextDirection direction = TextDirection.ltr,
  }) => Directionality(
    textDirection: direction,
    child: Center(
      child: SizedBox.fromSize(
        size: size,
        child: _Steady(says: says, onBuild: () => builds++),
      ),
    ),
  );

  testWidgets("another width alone builds nothing again", (tester) async {
    final width = ValueNotifier(300.0);
    addTearDown(width.dispose);
    final height = ValueNotifier(100.0);
    addTearDown(height.dispose);
    final child = _Steady(says: "Height", onBuild: () => builds++);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ListenableBuilder(
            listenable: Listenable.merge([width, height]),
            builder: (context, _) => SizedBox(
              width: width.value,
              height: height.value,
              child: child,
            ),
          ),
        ),
      ),
    );
    expect(find.text("Height 100.0"), findsOneWidget);

    for (width.value = 290; width.value > 200; width.value -= 10) {
      await tester.pump();
    }
    expect(builds, 1);
    expect(tester.getSize(find.byType(_Steady)).width, 210);

    height.value = 80;
    await tester.pump();
    expect(find.text("Height 80.0"), findsOneWidget);
    expect(builds, 2);
  });

  testWidgets("it follows its owner and what it reads from its context", (
    tester,
  ) async {
    const size = Size(300, 100);
    await tester.pumpWidget(page(size: size));
    await tester.pumpWidget(page(size: size, says: "Room"));
    expect(find.text("Room 100.0"), findsOneWidget);

    await tester.pumpWidget(
      page(size: size, says: "Room", direction: TextDirection.rtl),
    );
    expect(find.text("Room 100.0 to the left"), findsOneWidget);
  });
}

class _Steady extends StatelessWidget {
  const _Steady({required this.says, required this.onBuild});

  final String says;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) => RoomBuilder(
    of: (constraints) => constraints.maxHeight,
    builder: (context, height) {
      onBuild();
      final left = Directionality.of(context) == TextDirection.rtl;
      return Text("$says $height${left ? " to the left" : ""}");
    },
  );
}
