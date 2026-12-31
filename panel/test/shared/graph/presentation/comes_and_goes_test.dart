import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("what comes back while it still goes is there once in the end", (
    tester,
  ) async {
    final shown = ValueNotifier<String?>("post");
    addTearDown(shown.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, shown, _) => ComesAndGoes(
            child: shown == null ? null : Text(shown, key: ValueKey(shown)),
          ),
        ),
      ),
      motion: true,
    );

    for (final next in [null, "post", "other", "post", null, "post"]) {
      shown.value = next;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull, reason: "at $next");
    }
    await tester.pumpAndSettle();

    expect(find.text("post"), findsOneWidget);
    expect(find.text("other"), findsNothing);
  });
}
