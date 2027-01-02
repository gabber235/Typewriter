import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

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
        return call.method == "controls" ? {"taken": 78.0} : null;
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

    testWidgets("leaves two fingers on a trackpad to the page", (tester) async {
      await show(tester);
      var moved = Offset.zero;
      await tester.pumpWidget(
        ProviderScope(
          child: WindowBarRegion(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleUpdate: (details) => moved += details.focalPointDelta,
            ),
          ),
        ),
      );

      const at = Offset(200, 300);
      final fingers = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await fingers.panZoomStart(at);
      await fingers.panZoomUpdate(at, pan: const Offset(0, 4));
      await fingers.panZoomUpdate(at, pan: const Offset(0, 8));
      expect(moved.dy, greaterThan(0), reason: "from the first step on");

      for (final pan in const [Offset(0, -20), Offset(0, 20), Offset(0, -20)]) {
        await fingers.panZoomUpdate(at, pan: pan);
      }
      await fingers.panZoomEnd();
      expect(moved.dy, closeTo(-20, 4));
      expect(asked, isEmpty, reason: "nothing is held to move the window by");
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets("is known before anything is drawn", (tester) async {
      await show(tester);

      await tester.pumpPanel(
        const [],
        at: const PanelLocation.component(PanelSample()),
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
      expect(container.read(windowBarProvider)?.leftRoom, 78);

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

    testWidgets("is an ordinary page in a system without one", (tester) async {
      await show(tester);

      await tester.dragFrom(const Offset(200, 20), const Offset(40, 10));
      await doubleClick(tester, const Offset(200, 20));
      expect(asked, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  for (final (system, look, width) in [
    (TargetPlatform.linux, "round", 34.0),
    (TargetPlatform.windows, "square", 46.0),
  ]) {
    group("the buttons the panel draws on ${system.name}", () {
      const channel = MethodChannel("typewriter/window_bar");
      final asked = <String>[];
      Map<String, Object?> controls({
        List<String> left = const [],
        List<String> right = const ["minimize", "maximize", "close"],
        bool maximized = false,
        bool active = true,
      }) => {
        "look": look,
        "left": left,
        "right": right,
        "maximized": maximized,
        "active": active,
      };

      Future<void> show(
        WidgetTester tester,
        Map<String, Object?>? controls,
      ) async {
        asked.clear();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            asked.add(call.method);
            return call.method == "controls" ? controls : null;
          },
        );
        addTearDown(WindowBar.prepare);
        await WindowBar.prepare();
        await tester.pumpPanel(
          const [],
          at: const PanelLocation.component(SizedBox.expand()),
        );
        asked.clear();
      }

      Future<void> tell(WidgetTester tester, Object? controls) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall("controls", controls)),
          null,
        );
        await tester.pump();
      }

      Finder button(String name) => find.bySemanticsLabel(name);

      testWidgets("do what they say, in their order, in the bar", (
        tester,
      ) async {
        await show(tester, controls());

        final places = [
          for (final name in ["Minimize", "Maximize", "Close"])
            tester.getRect(button(name)),
        ];
        expect(places.map((it) => it.width), everyElement(width));
        expect(places[0].right, places[1].left);
        expect(places[1].right, places[2].left);
        expect(
          places.map((it) => it.center.dy),
          everyElement(WindowBar.height / 2),
        );

        for (final name in ["Minimize", "Maximize", "Close"]) {
          await tester.tap(button(name), kind: PointerDeviceKind.mouse);
          await tester.pump();
        }
        expect(asked, ["minimize", "maximize", "close"]);
      }, variant: TargetPlatformVariant.only(system));

      testWidgets("stand on the side the person chose", (tester) async {
        await show(tester, controls(left: ["close"], right: []));
        expect(tester.getRect(button("Close")).left, lessThan(10));
        expect(button("Minimize"), findsNothing);

        await tell(tester, controls(right: ["close"]));
        expect(tester.getRect(button("Close")).right, greaterThan(790));

        await tell(tester, controls(right: []));
        expect(button("Close"), findsNothing);
        await tester.dragFrom(const Offset(780, 20), const Offset(-40, 10));
        expect(asked, ["drag"], reason: "the bar still moves the window");
      }, variant: TargetPlatformVariant.only(system));

      testWidgets("offer to restore a maximized window, and go on a full "
          "screen", (tester) async {
        await show(tester, controls());
        await tell(tester, controls(maximized: true));
        expect(button("Maximize"), findsNothing);
        await tester.tap(button("Restore"), kind: PointerDeviceKind.mouse);
        expect(asked, ["maximize"]);

        await tell(tester, null);
        expect(button("Restore"), findsNothing);
        expect(button("Close"), findsNothing);
      }, variant: TargetPlatformVariant.only(system));

      testWidgets("keep the window where it is when a press slides off them", (
        tester,
      ) async {
        await show(tester, controls());
        await tester.dragFrom(
          tester.getCenter(button("Close")),
          const Offset(-300, 200),
          kind: PointerDeviceKind.mouse,
        );
        expect(asked, isEmpty);
      }, variant: TargetPlatformVariant.only(system));

      testWidgets("leave the menu of the window to its empty room", (
        tester,
      ) async {
        await show(tester, controls());
        await tester.tapAt(
          const Offset(300, 20),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        expect(asked, ["menu"]);

        asked.clear();
        await tester.tapAt(
          const Offset(300, 200),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        expect(asked, isEmpty);
      }, variant: TargetPlatformVariant.only(system));
    });
  }
}
