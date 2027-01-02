import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("the highlight stays on its row while the list scrolls", (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final list = GlobalKey();
    await tester.showComponent(
      RepaintBoundary(
        key: list,
        child: SizedBox(
          width: 200,
          height: 300,
          child: GlidingSelection(
            child: ListView.builder(
              controller: scroll,
              itemExtent: 50,
              itemBuilder: (_, index) =>
                  SelectionMark(on: index == 4, child: const SizedBox.expand()),
            ),
          ),
        ),
      ),
    );

    Future<bool> lit(double y) async {
      final boundary =
          list.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final pixel = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData())!;
        image.dispose();
        return bytes.getUint32((y.toInt() * 200 + 100) * 4);
      });
      return pixel != 0;
    }

    expect(await lit(225), isTrue);
    expect(await lit(125), isFalse);

    scroll.jumpTo(100);
    await tester.pump();
    expect(await lit(125), isTrue);
    expect(await lit(225), isFalse);
  });
}
