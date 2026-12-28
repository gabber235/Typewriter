import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _frame = Duration(milliseconds: 16);
const _picture = ValueKey("picture");

/// Where the box of [_rising] stands.
const _top = 40;

void main() {
  /// A solid box that rises, 40 below the top of its place.
  const rising = Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: EdgeInsets.only(top: 40),
      child: Rises(
        child: SizedBox(
          width: 20,
          height: 20,
          child: ColoredBox(color: Colors.white),
        ),
      ),
    ),
  );

  /// Puts [child] on a page that already stands.
  Future<void> show(WidgetTester tester, Widget child) async {
    final there = ValueNotifier(false);
    addTearDown(there.dispose);
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        RepaintBoundary(
          key: _picture,
          child: SizedBox(
            width: 200,
            height: 100,
            child: ValueListenableBuilder(
              valueListenable: there,
              builder: (context, there, _) =>
                  there ? child : const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    there.value = true;
    await tester.pump();
  }

  testWidgets("a part comes up with the light and then rests", (tester) async {
    await show(tester, const FirstLight(child: rising));
    final place = tester.getRect(find.byType(Rises));
    var before = 1000;
    var moved = false;
    for (var passed = 0; passed < 30; passed++) {
      await tester.pump(_frame);
      expect(tester.getRect(find.byType(Rises)), place, reason: "its place");
      final now = await _topOf(tester);
      if (now == null) continue;
      expect(now, inInclusiveRange(_top, before));
      if (now > _top) moved = true;
      before = now;
    }
    expect(moved, isTrue);
    expect(before, _top);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets("what comes later stands at once", (tester) async {
    final more = ValueNotifier(false);
    addTearDown(more.dispose);
    await show(
      tester,
      FirstLight(
        child: ValueListenableBuilder(
          valueListenable: more,
          builder: (context, more, _) =>
              more ? rising : const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    more.value = true;
    await tester.pump();
    expect(await _topOf(tester), _top);
  });

  testWidgets("nothing arrives twice, however deep it is", (tester) async {
    await show(
      tester,
      const FirstLight(
        child: FirstLight(
          child: Rises(child: FirstLight(child: rising)),
        ),
      ),
    );
    await tester.pump(_frame);
    await tester.pump(_frame);
    expect(tester.layers.whereType<ShaderMaskLayer>(), hasLength(1));
    // The box it holds goes along with the outer part.
    expect(find.byType(Rises), findsNWidgets(2));
    final moving = tester.layers.whereType<TransformLayer>().where(
      (layer) => (layer.transform?.getTranslation().y ?? 0) > 0,
    );
    expect(moving.length, lessThanOrEqualTo(1));
  });

  testWidgets("content that grows out of its shapes keeps its place", (
    tester,
  ) async {
    final loaded = ValueNotifier(false);
    addTearDown(loaded.dispose);
    await show(
      tester,
      ValueListenableBuilder(
        valueListenable: loaded,
        builder: (context, loaded, _) => StateSwitch(
          content: loaded ? rising : null,
          cover: loaded
              ? null
              : const Shimmer(label: "a box", child: SizedBox.expand()),
        ),
      ),
    );
    for (var passed = 0; passed < 40; passed++) {
      await tester.pump(_frame);
    }
    loaded.value = true;
    await tester.pump();
    for (var passed = 0; passed < 40; passed++) {
      await tester.pump(_frame);
      expect(await _topOf(tester), anyOf(isNull, _top));
    }
  });

  testWidgets("with reduced motion nothing moves", (tester) async {
    await show(tester, const ReducedMotion(child: FirstLight(child: rising)));
    for (var passed = 0; passed < 12; passed++) {
      await tester.pump(_frame);
      expect(await _topOf(tester), anyOf(isNull, _top));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets("a part is painted once, however long it moves", (tester) async {
    var painted = 0;
    await show(
      tester,
      FirstLight(
        child: Rises(child: CustomPaint(painter: _Counting(() => painted++))),
      ),
    );
    // Nothing of it shows in the very first frames.
    await tester.pump(_frame);
    await tester.pump(_frame);
    final before = painted;
    expect(before, 1);
    await tester.pump(_frame);
    await tester.pump(_frame);
    await tester.pump(_frame);
    expect(painted, before);
  });
}

class _Counting extends CustomPainter {
  const _Counting(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_Counting oldDelegate) => false;
}

/// The first row of the picture with anything in it that is clearly there.
Future<int?> _topOf(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_picture),
  );
  return tester.runAsync<int?>(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final width = image.width;
    image.dispose();
    final pixels = bytes!.buffer.asUint8List();
    for (var y = 0; y < pixels.length ~/ (width * 4); y++) {
      if (pixels[(y * width + 2) * 4 + 3] > 24) return y;
    }
    return null;
  });
}
