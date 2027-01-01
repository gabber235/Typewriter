import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);

void main() {
  final scroll = ScrollController();
  tearDownAll(scroll.dispose);

  Finder row(int index) => find.byKey(ValueKey(index));

  /// 30 rows of 50 in a list of 300, of which [over] can cover a part.
  Future<PanelDriver> show(
    WidgetTester tester, {
    Widget? over,
    bool motion = false,
  }) => tester.pumpPanel(
    const [],
    at: PanelLocation.component(
      Center(
        child: SizedBox(
          width: 200,
          height: 300,
          child: Stack(
            children: [
              ListView.builder(
                controller: scroll,
                itemExtent: 50,
                itemCount: 30,
                itemBuilder: (context, index) =>
                    _Row(key: ValueKey(index), label: "$index"),
              ),
              ?over,
            ],
          ),
        ),
      ),
    ),
    motion: motion,
  );

  double middleOf(WidgetTester tester, int index) =>
      tester.getCenter(row(index)).dy -
      tester.getCenter(find.byType(ListView)).dy;

  Future<void> down(PanelDriver panel, int times) async {
    for (var time = 0; time < times; time++) {
      await panel.press(LogicalKeyboardKey.arrowDown);
    }
  }

  testWidgets("what gets the keyboard glides to the middle, as far as the list "
      "goes", (tester) async {
    final panel = await show(tester);
    await panel.tapOn(row(0));
    await down(panel, 1);
    expect(scroll.offset, 0, reason: "the start of the list");

    await down(panel, 9);
    expect(panel.focused, "10");
    expect(middleOf(tester, 10), closeTo(0, 1));

    await down(panel, 19);
    expect(scroll.offset, scroll.position.maxScrollExtent);
  });

  testWidgets("it stays clear of what floats over the list", (tester) async {
    const button = ValueKey("button");
    final panel = await show(
      tester,
      over: const Positioned(
        bottom: 0,
        right: 0,
        child: FloatsOver(child: SizedBox(key: button, width: 80, height: 100)),
      ),
    );
    await panel.tapOn(row(0));
    await down(panel, 10);

    // The middle of the 192 that are free above it.
    expect(middleOf(tester, 10), closeTo(-54, 1));
    expect(
      tester.getRect(row(10)).bottom,
      lessThan(tester.getRect(find.byKey(button)).top),
    );
  });

  testWidgets("a heading that never moves does not move the list below it", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: SizedBox(
            width: 200,
            height: 300,
            child: CustomScrollView(
              controller: scroll,
              slivers: [
                const PinnedHeaderSliver(
                  child: Column(
                    children: [
                      SizedBox(height: 200),
                      SizedBox(
                        height: 50,
                        child: _Row(key: ValueKey(0), label: "0"),
                      ),
                    ],
                  ),
                ),
                SliverFixedExtentList.builder(
                  itemExtent: 50,
                  itemCount: 30,
                  itemBuilder: (context, index) =>
                      _Row(key: ValueKey(index + 1), label: "${index + 1}"),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    glideToMiddle(tester.element(row(0)));
    await panel.settle();
    expect(scroll.offset, 0);

    glideToMiddle(
      tester.element(find.byKey(const ValueKey(4), skipOffstage: false)),
    );
    await panel.settle();
    expect(
      scroll.offset,
      greaterThan(0),
      reason: "what does move still glides",
    );
  });

  testWidgets("a click does not move the list under the pointer", (
    tester,
  ) async {
    final panel = await show(tester);
    await panel.tapOn(row(5));

    expect(panel.focused, "5");
    expect(scroll.offset, 0);
  });

  testWidgets("fast keys make one smooth way without a jump or a stop", (
    tester,
  ) async {
    final panel = await show(tester, motion: true);
    await panel.tapOn(row(4));

    final steps = <double>[];
    var before = scroll.offset;
    for (var frame = 0; frame < 60; frame++) {
      if (frame < 24 && frame.isEven) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      }
      await tester.pump(_frame);
      steps.add(scroll.offset - before);
      before = scroll.offset;
    }

    expect(panel.focused, "16");
    expect(middleOf(tester, 16), closeTo(0, 1));
    expect(steps, everyElement(greaterThanOrEqualTo(-0.01)), reason: "back");
    final moving = steps.sublist(6, 26);
    expect(moving, everyElement(greaterThan(1)), reason: "a stop on the way");
    for (var frame = 1; frame < steps.length; frame++) {
      expect((steps[frame] - steps[frame - 1]).abs(), lessThan(12));
    }
  });

  testWidgets("with reduced motion it is there at once", (tester) async {
    tester.reduceMotion();
    final panel = await show(tester);
    await panel.tapOn(row(4));
    for (var time = 0; time < 6; time++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.pump();

    expect(middleOf(tester, 10), closeTo(0, 1));
  });
}

class _Row extends HookWidget {
  const _Row({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final focus = useFocusNode();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: focus.requestFocus,
      child: Focus(
        focusNode: focus,
        child: Semantics(label: label, child: const SizedBox.expand()),
      ),
    );
  }
}
