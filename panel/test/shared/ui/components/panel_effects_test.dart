import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// Notes how far it is each time it paints.
class _Noted extends PanelEffect {
  const _Noted(this.name, this.painted);

  final String name;
  final List<(String, Rect, double)> painted;

  @override
  Duration get takes => const Duration(milliseconds: 400);

  @override
  void paint(Canvas canvas, Size size, ui.Image page, Rect from, double way) =>
      painted.add((name, from, way));

  @override
  bool operator ==(Object other) => other is _Noted && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

void main() {
  final painted = <(String, Rect, double)>[];
  setUp(painted.clear);

  Future<void> pump(WidgetTester tester, {VoidCallback? onTap}) =>
      tester.pumpWidget(
        MediaQuery.fromView(
          view: tester.view,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: PanelEffects(
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Builder(
                  key: const ValueKey("place"),
                  builder: (context) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap,
                    child: const SizedBox(width: 100, height: 40),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  void play(WidgetTester tester, String name) => PanelEffects.play(
    tester.element(find.byKey(const ValueKey("place"))),
    _Noted(name, painted),
  );

  PanelEffect? playing(WidgetTester tester) =>
      (tester.widget<SnapshotWidget>(find.byType(SnapshotWidget)).painter
              as PlayingEffect)
          .effect;

  testWidgets("an effect starts at its place, plays once and is gone", (
    tester,
  ) async {
    await pump(tester);
    play(tester, "on");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final (name, from, way) = painted.last;
    expect(name, "on");
    expect(from, const Rect.fromLTWH(0, 560, 100, 40));
    expect(way, closeTo(0.5, 0.01));

    await tester.pumpAndSettle();
    expect(playing(tester), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);

    play(tester, "off");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(painted.last.$1, "off");
    await tester.pumpAndSettle();
  });

  testWidgets("the page below an effect is still clicked", (tester) async {
    var taps = 0;
    await pump(tester, onTap: () => taps++);
    play(tester, "on");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey("place")));
    expect(taps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets("another effect turns the one that plays around, and back", (
    tester,
  ) async {
    await pump(tester);
    play(tester, "on");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    play(tester, "off");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(painted.last.$1, "on");
    expect(painted.last.$3, closeTo(0.4, 0.01));

    play(tester, "on");
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(painted.last.$3, closeTo(0.6, 0.01));

    play(tester, "off");
    await tester.pumpAndSettle();
    expect(playing(tester), isNull);
  });

  testWidgets("a person who wants less motion sees no effect", (tester) async {
    tester.reduceMotion();
    await pump(tester);
    play(tester, "on");
    await tester.pumpAndSettle();
    expect(painted, isEmpty);
  });
}
