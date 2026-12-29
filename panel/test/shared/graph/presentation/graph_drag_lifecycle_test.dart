import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  testWidgets("stationary pointer follows viewport resize and layout shift", (
    tester,
  ) async {
    final width = ValueNotifier(500.0);
    final left = ValueNotifier(0.0);
    addTearDown(width.dispose);
    addTearDown(left.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        HookBuilder(
          builder: (context) {
            useListenable(width);
            useListenable(left);
            return Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: EdgeInsets.only(left: left.value),
                child: SizedBox(
                  width: width.value,
                  height: 300,
                  child: Graph(
                    data: GraphData(
                      cellSize: 50,
                      elements: [
                        graphNode(
                          "same",
                          body: const DraggableGraphNode("Source", id: "same"),
                        ),
                      ],
                      edges: const [],
                    ),
                    onElementsMoved: (_) {},
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    final gesture = await panel.graph.grab("Source");
    await gesture.moveBy(const Offset(25, 0));
    await tester.pump();
    final controller = tester
        .widget<GraphDrag>(find.byType(GraphDrag))
        .controller;
    final position = controller.value!.globalPosition;
    expect(controller.value?.inside, isTrue);
    expect(panel.labeled("Dragging Source"), findsNothing);

    width.value = 100;
    await tester.pump();
    await tester.pump();
    expect(controller.value?.globalPosition, position);
    expect(controller.value?.inside, isFalse);
    expect(panel.labeled("Dragging Source"), findsOneWidget);

    width.value = 500;
    await tester.pump();
    await tester.pump();
    expect(controller.value?.inside, isTrue);
    left.value = position.dx + 20;
    await tester.pump();
    await tester.pump();
    expect(controller.value?.inside, isFalse);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final cancelled in [false, true]) {
    testWidgets(
      "a drag goes on when its element is built anew and is let go with cancel "
      "$cancelled",
      (tester) async {
        final generation = ValueNotifier(0);
        addTearDown(generation.dispose);
        final moves = <List<GraphMoveCommitPayload>>[];
        final panel = await tester.pumpPanel(
          const [],
          at: PanelLocation.component(
            SizedBox(
              width: 600,
              height: 400,
              child: Graph(
                data: GraphData(
                  cellSize: 50,
                  elements: [
                    graphNode(
                      "same",
                      body: ValueListenableBuilder<int>(
                        valueListenable: generation,
                        builder: (_, value, _) => DraggableGraphNode(
                          "Source",
                          id: "same",
                          key: ValueKey(value),
                        ),
                      ),
                    ),
                  ],
                  edges: const [],
                ),
                onElementsMoved: moves.add,
              ),
            ),
          ),
        );
        final gesture = await panel.graph.grab("Source");
        await gesture.moveBy(const Offset(25, 0));
        await tester.pump();
        final controller = tester
            .widget<GraphDrag>(find.byType(GraphDrag))
            .controller;
        final held = controller.value!.payload;
        generation.value++;
        await tester.pump();
        await tester.pump();
        expect(controller.value!.payload, same(held));
        await gesture.moveBy(const Offset(75, 0));
        await tester.pump();
        expect(controller.moveDelta(50), (2, 0));
        cancelled ? await gesture.cancel() : await gesture.up();
        await tester.pumpAndSettle();
        expect(held.phase, GraphDragPhase.retired);
        expect(moves.expand((it) => it), [
          if (!cancelled)
            const GraphMoveCommitPayload(
              id: GraphIdentifier("same"),
              x: 2,
              y: 0,
            ),
        ]);
        expect(controller.value, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    "source rebuild preserves the avatar snapshot until its next gesture",
    (tester) async {
      final revision = ValueNotifier(0);
      addTearDown(revision.dispose);
      final payloads = <GraphDragPayload<TestGraphDragData>>[];
      final panel = await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          SizedBox(
            width: 150,
            height: 100,
            child: ValueListenableBuilder<int>(
              valueListenable: revision,
              builder: (_, value, _) => DraggableGraphNode(
                "Source",
                id: "same",
                revision: value,
                onOffered: payloads.add,
              ),
            ),
          ),
        ),
      );
      final first = await panel.graph.grab("Source");
      await first.moveBy(const Offset(25, 0));
      await tester.pump();
      final active = payloads.last;
      revision.value = 1;
      await tester.pump();
      expect(payloads.last, same(active));
      expect(active.value.revision, 0);
      await first.up();
      await tester.pumpAndSettle();
      expect(payloads.last, isNot(same(active)));
      expect(payloads.last.value.revision, 1);
      expect(active.phase, GraphDragPhase.retired);
    },
  );
}
