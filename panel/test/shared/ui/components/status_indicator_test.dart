import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("an offline subject shows how long ago it was last seen, "
      "kept current as time passes", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ConnectionIndicator(
          isOnline: false,
          lastSeen: clock.now().subtract(
            const Duration(minutes: 5, seconds: 5),
          ),
        ),
      ),
    );
    expect(panel.shows("Last seen 5m ago"), isTrue);

    await tester.pump(const Duration(minutes: 1));
    await panel.settle();

    expect(panel.shows("Last seen 6m ago"), isTrue);
  });

  testWidgets("an online subject reads as online", (tester) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ConnectionIndicator(isOnline: true, lastSeen: clock.now()),
      ),
    );

    expect(panel.shows("Online"), isTrue);
  });

  testWidgets("how long something is gone shows in its mark", (tester) async {
    Future<StatusTone> markOf(Duration? ago) async {
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          ConnectionIndicator(
            isOnline: false,
            lastSeen: ago == null ? null : clock.now().subtract(ago),
          ),
        ),
      );
      return tester.widget<StatusMark>(find.byType(StatusMark)).tone;
    }

    expect(await markOf(const Duration(seconds: 20)), StatusTone.justLeft);
    expect(await markOf(const Duration(minutes: 42)), StatusTone.offline);
    expect(await markOf(const Duration(days: 3)), StatusTone.longGone);
    expect(await markOf(null), StatusTone.neverSeen);
  });

  testWidgets("every change of tone moves", (tester) async {
    final tone = ValueNotifier(StatusTone.offline);
    addTearDown(tone.dispose);
    await tester.showComponent(
      ValueListenableBuilder(
        valueListenable: tone,
        builder: (_, tone, _) => StatusIndicator(tone: tone, label: "Mark"),
      ),
      motion: true,
    );
    for (final next in [
      StatusTone.working,
      StatusTone.offline,
      StatusTone.working,
      StatusTone.active,
    ]) {
      tone.value = next;
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue, reason: next.name);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
  });

  testWidgets("a mark that works keeps turning", (tester) async {
    await tester.showComponent(const SizedBox.shrink(), motion: true);
    await tester.showComponent(
      const StatusIndicator(tone: StatusTone.working, label: "Starting"),
      settle: false,
    );
    await tester.pump(const Duration(seconds: 30));
    expect(tester.hasRunningAnimations, isTrue);
  });
}
