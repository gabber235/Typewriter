import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("nothing behind the app shines through while it opens", (
    tester,
  ) async {
    keepOffline();
    await tester.pumpWidget(PanelStage([signedIn(ada, organization: acme)]));
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byKey(TypewriterPanel.screenshotKey).evaluate().isEmpty) {
        continue;
      }
      expect(await _mostTransparent(tester), 255, reason: "frame $frame");
    }
    expect(find.byKey(TypewriterPanel.screenshotKey), findsOneWidget);
  });

  testWidgets("a page can be used while it still arrives", (tester) async {
    keepOffline();
    await tester.pumpWidget(PanelStage([signedIn(ada, organization: acme)]));
    final link = find.widgetWithText(NavigationRow, "Join codes");
    for (var frame = 0; link.evaluate().isEmpty; frame++) {
      expect(frame, lessThan(40), reason: "the sidebar never came");
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(JoinCodesPage), findsNothing);

    await tester.tap(link);
    // The route guards answer first, well before the light is through.
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(JoinCodesPage), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}

/// The lowest opacity of what the window shows, on a coarse grid.
Future<int> _mostTransparent(WidgetTester tester) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final lowest = await tester.runAsync<int?>(() async {
    final image = await layer.toImage(Offset.zero & size, pixelRatio: 0.1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    final alphas = [
      for (var at = 3; at < bytes!.lengthInBytes; at += 4) bytes.getUint8(at),
    ];
    return alphas.reduce(min);
  });
  return lowest!;
}
