import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  group("the top of the window on a Mac", () {
    const channel = MethodChannel("typewriter/window_bar");
    final asked = <String>[];
    var pressed = 0;
    setUp(() {
      asked.clear();
      pressed = 0;
    });

    Future<void> show(WidgetTester tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        asked.add(call.method);
        return call.method == "controls" ? 78.0 : null;
      });
      addTearDown(WindowBar.prepare);
      await WindowBar.prepare();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: WindowBarRegion(
              child: Align(
                alignment: Alignment.topRight,
                child: SizedBox(
                  height: 48,
                  child: GestureDetector(
                    onTap: () => pressed++,
                    child: const Text("Search"),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      asked.clear();
    }

    Future<void> doubleClick(WidgetTester tester, Offset at) async {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(at);
      await tester.pump();
    }

    testWidgets("moves the window by its empty room", (tester) async {
      await show(tester);

      await tester.dragFrom(const Offset(200, 20), const Offset(40, 10));
      expect(asked, ["drag"]);

      asked.clear();
      await tester.dragFrom(const Offset(200, 90), const Offset(40, 10));
      expect(asked, isEmpty, reason: "the page is no title bar");
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("zooms the window with a double click beside the buttons", (
      tester,
    ) async {
      await show(tester);

      await doubleClick(tester, const Offset(200, 20));
      expect(asked, ["zoom"]);

      asked.clear();
      await doubleClick(tester, tester.getCenter(find.text("Search")));
      expect(pressed, 2);
      expect(asked, isEmpty);

      await tester.tapAt(const Offset(200, 20));
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(const Offset(200, 20));
      await tester.pump(const Duration(seconds: 1));
      expect(asked, isEmpty, reason: "two slow clicks are no double click");
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("is known before anything is drawn", (tester) async {
      await show(tester);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          child: const MaterialApp(home: Scaffold(body: PanelSample())),
        ),
      );
      final name = tester.getRect(find.text("Riverside"));
      expect(name.left, greaterThan(78));
      expect(name.center.dy, closeTo(WindowBar.height / 2, 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("gives its room back on a full screen", (tester) async {
      await show(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.text("Search")),
      );
      expect(container.read(windowBarProvider), 78);

      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall("controls")),
        null,
      );
      await tester.pump();
      expect(container.read(windowBarProvider), isNull);

      await tester.dragFrom(const Offset(200, 20), const Offset(40, 10));
      expect(asked, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("is an ordinary page elsewhere", (tester) async {
      await show(tester);

      await tester.dragFrom(const Offset(200, 20), const Offset(40, 10));
      await doubleClick(tester, const Offset(200, 20));
      expect(asked, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
