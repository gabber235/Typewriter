import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);
const _picture = ValueKey("picture");

void main() {
  /// Content of 200 by 100 beside a list, for what the returned value says.
  Future<ValueNotifier<int>> show(
    WidgetTester tester, {
    Widget content = const ColoredBox(color: Colors.white),
    bool reduced = false,
  }) async {
    final chosen = ValueNotifier(0);
    addTearDown(chosen.dispose);
    final place = ValueListenableBuilder(
      valueListenable: chosen,
      child: content,
      builder: (context, chosen, content) =>
          ChosenArrival(chosen: chosen, child: content!),
    );
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: RepaintBoundary(
            key: _picture,
            child: SizedBox(
              width: 200,
              height: 100,
              child: reduced ? ReducedMotion(child: place) : place,
            ),
          ),
        ),
      ),
      motion: !reduced,
    );
    return chosen;
  }

  for (final reduced in [false, true]) {
    testWidgets("a choice brings its content in, readable from the start"
        "${reduced ? " with reduced motion" : ""}", (tester) async {
      final chosen = await show(tester, reduced: reduced);
      expect(await _weakest(tester), 255, reason: "it starts in its place");

      chosen.value = 1;
      await tester.pump();
      final start = await _weakest(tester);
      expect(start, inInclusiveRange(100, 200));

      await _settle(tester);
      expect(await _weakest(tester), 255);
    });
  }

  testWidgets("choosing the same things again changes nothing", (tester) async {
    final chosen = ValueNotifier(["a", "b"]);
    addTearDown(chosen.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        RepaintBoundary(
          key: _picture,
          child: ValueListenableBuilder(
            valueListenable: chosen,
            builder: (context, chosen, _) => ChosenArrival(
              chosen: chosen,
              child: const SizedBox.square(
                dimension: 100,
                child: ColoredBox(color: Colors.white),
              ),
            ),
          ),
        ),
      ),
      motion: true,
    );

    chosen.value = ["a", "b"];
    await tester.pump();
    expect(await _weakest(tester), 255);
  });

  testWidgets("stepping through choices never dims them again", (tester) async {
    final chosen = await show(tester);
    var before = 0;
    for (var step = 1; step <= 10; step++) {
      chosen.value = step;
      await tester.pump();
      for (var frame = 0; frame < 5; frame++) {
        await tester.pump(_frame);
        final now = await _weakest(tester);
        expect(now, greaterThanOrEqualTo(before), reason: "step $step");
        before = now;
      }
    }
    expect(before, 255);
  });

  testWidgets("a choice leaves the keyboard where it is", (tester) async {
    final chosen = await show(
      tester,
      content: const Material(child: TextField()),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus;

    chosen.value = 1;
    await _settle(tester);
    expect(FocusManager.instance.primaryFocus, same(focus));
  });
}

/// Long enough for the light to have passed.
Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 25; frame++) {
    await tester.pump(_frame);
  }
}

/// How opaque the most transparent part of the picture is, from 0 to 255.
Future<int> _weakest(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_picture),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    final pixels = bytes!.buffer.asUint8List();
    var weakest = 255;
    for (var alpha = 3; alpha < pixels.length; alpha += 4) {
      weakest = min(weakest, pixels[alpha]);
    }
    return weakest;
  }))!;
}
