import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("a tick that goes away never comes back a little", (
    tester,
  ) async {
    final ticked = ValueNotifier(true);
    addTearDown(ticked.dispose);
    await tester._showMarks(ticked, count: 1);

    ticked.value = false;
    final seen = <int>[];
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
      seen.add((await tester._tilePixels()).single);
    }

    expect(seen.first, greaterThan(0));
    expect(seen.last, 0);
    for (var frame = 1; frame < seen.length; frame++) {
      expect(seen[frame], lessThanOrEqualTo(seen[frame - 1]), reason: "$seen");
    }
  });

  testWidgets("ticks that change together follow each other down", (
    tester,
  ) async {
    final ticked = ValueNotifier(false);
    addTearDown(ticked.dispose);
    await tester._showMarks(ticked, count: 3);

    ticked.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final [first, second, third] = await tester._tilePixels();
    expect(first, greaterThan(second));
    expect(second, greaterThan(third));

    await tester.pumpAndSettle();
    expect((await tester._tilePixels()).toSet(), hasLength(1));
  });

  testWidgets("without motion they all change at once", (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final ticked = ValueNotifier(false);
    addTearDown(ticked.dispose);
    await tester._showMarks(ticked, count: 3);

    ticked.value = true;
    await tester.pump();
    await tester.pump();
    final pixels = await tester._tilePixels();
    expect(pixels.first, greaterThan(0));
    expect(pixels.toSet(), hasLength(1));
  });
}

extension on WidgetTester {
  Future<void> _showMarks(ValueNotifier<bool> ticked, {required int count}) =>
      showComponent(
        ValueListenableBuilder(
          valueListenable: ticked,
          builder: (context, on, _) => Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              for (var index = 0; index < count; index++)
                RepaintBoundary(
                  key: ValueKey("mark $index"),
                  child: CheckMark(value: on, color: const Color(0xFF0080FF)),
                ),
            ],
          ),
        ),
      );

  /// How many pixels of each mark show the color of its tile.
  Future<List<int>> _tilePixels() async {
    final boundaries = renderObjectList<RenderRepaintBoundary>(
      find.byWidgetPredicate(
        (widget) =>
            widget is RepaintBoundary &&
            widget.key.toString().contains("mark "),
      ),
    ).toList();
    final counts = await runAsync(() async {
      final counts = <int>[];
      for (final boundary in boundaries) {
        final image = await boundary.toImage(pixelRatio: 4);
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        image.dispose();
        var count = 0;
        for (var at = 0; at < bytes.lengthInBytes; at += 4) {
          if (bytes.getUint8(at + 2) - bytes.getUint8(at) > 60) count++;
        }
        counts.add(count);
      }
      return counts;
    });
    return counts!;
  }
}
