import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<void> showButtons(WidgetTester tester) => tester.showComponent(
    Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final name in ["First", "Second"])
            Button(
              label: name,
              onPressed: () =>
                  throw ApiException(code: 500, message: "$name went wrong"),
            ),
        ],
      ),
    ),
  );

  Future<void> wait(WidgetTester tester, Duration time) async {
    const frame = Duration(milliseconds: 50);
    for (var spent = Duration.zero; spent < time; spent += frame) {
      await tester.pump(frame);
    }
  }

  const moment = Duration(milliseconds: 600);
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);

  testWidgets("a failure is told in plain words, without its code", (
    tester,
  ) async {
    await showButtons(tester);
    await tester.tap(find.text("First"));
    await wait(tester, moment);

    expect(find.text("First went wrong"), findsOneWidget);
    await wait(tester, const Duration(seconds: 12));
  });

  testWidgets("a later failure takes the place of the one before", (
    tester,
  ) async {
    await showButtons(tester);
    await tester.tap(find.text("First"));
    await wait(tester, moment);
    await tester.tap(find.text("Second"));
    await wait(tester, moment);

    expect(find.text("First went wrong"), findsNothing);
    expect(find.text("Second went wrong"), findsOneWidget);
    await wait(tester, const Duration(seconds: 12));
  });

  testWidgets("a failure leaves by itself, and returns when pointed at", (
    tester,
  ) async {
    await showButtons(tester);
    await tester.tap(find.text("First"));
    await wait(tester, const Duration(seconds: 12));
    expect(find.text("First went wrong"), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("First")));
    await wait(tester, moment);
    expect(find.text("First went wrong"), findsOneWidget);

    await mouse.moveTo(Offset.zero);
    await wait(tester, moment);
    expect(find.text("First went wrong"), findsNothing);
  }, variant: mac);

  testWidgets("a failure waits while the pointer rests on it", (tester) async {
    await showButtons(tester);
    await tester.tap(find.text("First"));
    await wait(tester, moment);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("First went wrong")));
    await wait(tester, const Duration(seconds: 12));
    expect(find.text("First went wrong"), findsOneWidget);

    await mouse.moveTo(Offset.zero);
    await wait(tester, const Duration(seconds: 12));
    expect(find.text("First went wrong"), findsNothing);
  }, variant: mac);

  for (final (place, at) in [
    ("beside it", (WidgetTester tester) => const Offset(5, 5)),
    (
      "on it",
      (WidgetTester tester) => tester.getCenter(find.text("First went wrong")),
    ),
  ]) {
    testWidgets("a click $place closes a failure", (tester) async {
      await showButtons(tester);
      await tester.tap(find.text("First"));
      await wait(tester, moment);
      await tester.tapAt(at(tester));
      await wait(tester, moment);

      expect(find.text("First went wrong"), findsNothing);
      await wait(tester, const Duration(seconds: 3));
    });
  }

  testWidgets("a failure that was clicked away stays away", (tester) async {
    await showButtons(tester);
    await tester.tap(find.text("First"));
    await wait(tester, moment);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text("First went wrong")));
    await tester.pump();
    await mouse.down(tester.getCenter(find.text("First went wrong")));
    await mouse.up();
    await wait(tester, moment);
    expect(find.text("First went wrong"), findsNothing);

    await mouse.moveTo(tester.getCenter(find.text("First")));
    await wait(tester, moment);
    expect(find.text("First went wrong"), findsNothing);
  }, variant: mac);
}
