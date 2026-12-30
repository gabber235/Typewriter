import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  // A drag hears its own pointer.
  TestWidgetsFlutterBinding.ensureInitialized();

  group("GraphInteractionController", () {
    test("disposal during notification defers final cleanup until listeners return", () async {
      final payload = GraphDragPayload(
        value: const TestGraphDragData(GraphIdentifier("same")),
      );
      final retired = Completer<void>();
      final phases = <GraphDragPhase>[];
      void observe() {
        phases.add(payload.phase);
        if (payload.isDragging) {
          payload.dispose();
        } else if (payload.phase == GraphDragPhase.retired) {
          retired.complete();
        }
      }

      payload
        ..addListener(observe)
        ..start(finger: 1);
      await retired.future;
      expect(phases, [GraphDragPhase.dragging, GraphDragPhase.retired]);
      expect(payload.canHover, isFalse);
      expect(payload.value.graphId, const GraphIdentifier("same"));
      payload
        ..removeListener(observe)
        ..addListener(() => fail("A retired avatar cannot subscribe again"))
        ..retire()
        ..dispose();
      expect(payload.start(finger: 1), isFalse);
      expect(payload.claim(), isFalse);
    });

    test("same ID replacement ignores old movement and completion", () {
      final controller = GraphInteractionController();
      addTearDown(controller.dispose);
      final old = GraphDragPayload<GraphDragData>(
        value: const TestGraphDragData(GraphIdentifier("same")),
      )..start(finger: 1);
      final replacement = GraphDragPayload<GraphDragData>(
        value: const TestGraphDragData(GraphIdentifier("same")),
      )..start(finger: 1);
      controller
        ..beginDrag(old, Offset.zero, inside: true)
        ..beginDrag(replacement, const Offset(40, 50), inside: true);
      final data = GraphData(
        cellSize: 50,
        elements: [graphElement("same", x: 1, y: 1, width: 2, height: 2)],
        edges: const [],
      );
      controller
        ..beginMove(
          data: data,
          origin: replacement.value.graphId,
          selectedIds: const {},
        )
        ..updateMove(const Offset(50, 0));
      expect(old.claim(), isFalse);
      controller
        ..updateDrag(old, Offset.zero, inside: false)
        ..endDrag(old);
      expect(controller.value?.payload, same(replacement));
      expect(controller.value?.globalPosition, const Offset(40, 50));
      expect(controller.moveDelta(50), (1, 0));
      expect(controller.ownsDrag(replacement), isTrue);
    });

    test("movement cancellation preserves physical containment", () {
      final controller = GraphInteractionController();
      addTearDown(controller.dispose);
      final payload = GraphDragPayload(
        value: const TestGraphDragData(GraphIdentifier("same")),
      )..start(finger: 1);
      controller
        ..beginDrag(payload, const Offset(20, 30), inside: true)
        ..cancelMove();
      expect(controller.value?.inside, isTrue);
      controller.refreshDragContainment((position) => position.dx < 10);
      expect(controller.value?.globalPosition, const Offset(20, 30));
      expect(controller.value?.inside, isFalse);
    });

    test("closure lets a drag go on and blocks late writes", () {
      final controller = GraphInteractionController();
      final payload = GraphDragPayload(
        value: const TestGraphDragData(GraphIdentifier("same")),
      )..start(finger: 1);
      controller
        ..beginDrag(payload, Offset.zero, inside: true)
        ..close();
      final replacement = GraphDragPayload(value: payload.value)
        ..start(finger: 1);
      addTearDown(replacement.retire);
      addTearDown(payload.retire);
      expect(payload.canHover, isTrue);
      expect(payload.onGraph, isFalse);
      expect(controller.value, isNull);
      expect(
        controller.beginDrag(replacement, Offset.zero, inside: true),
        isFalse,
      );
      controller
        ..dispose()
        ..updateDrag(payload, const Offset(4, 5), inside: false)
        ..endDrag(payload)
        ..beginResize(const GraphIdentifier("same"), 4, 5);
      expect(controller.resize, isNull);
    });

    test(
      "retirement notifies surviving targets after synchronous disposal",
      () async {
        final payload = GraphDragPayload(
          value: const TestGraphDragData(GraphIdentifier("same")),
        );
        final observations = <GraphDragPhase>[];
        payload.addListener(() => observations.add(payload.phase));
        expect(payload.canHover, isTrue);
        expect(payload.claim(), isFalse);
        expect(payload.start(finger: 1), isTrue);
        expect(payload.claim(), isTrue);
        expect(payload.claim(), isFalse);
        final accepted = payload.value;
        payload.retire();
        expect(payload.canHover, isFalse);
        expect(observations, isEmpty);
        await Future<void>.value();
        expect(observations, [GraphDragPhase.retired]);
        expect(accepted.graphId, const GraphIdentifier("same"));
        payload
          ..addListener(() => fail("A retired payload cannot notify again"))
          ..dispose();
        expect(payload.start(finger: 1), isFalse);
      },
    );

    test("moves a carrier and what lies on it with grid snapping", () {
      final controller = GraphInteractionController();
      final data = GraphData(
        cellSize: 50,
        elements: [
          graphElement("group", x: 1, y: 1, width: 4, height: 4, carries: true),
          graphElement("child", x: 2, y: 2, width: 1, height: 1),
          graphElement("outside", x: 8, y: 8, width: 1, height: 1),
        ],
        edges: const [],
      );

      controller
        ..beginMove(
          data: data,
          origin: const GraphIdentifier("group"),
          selectedIds: const {},
        )
        ..updateMove(const Offset(75, 24));

      expect(controller.moveDelta(data.cellSize), (2, 0));
      expect(controller.finishMove(data), const [
        GraphMoveCommitPayload(id: GraphIdentifier("group"), x: 3, y: 1),
        GraphMoveCommitPayload(id: GraphIdentifier("child"), x: 4, y: 2),
      ]);
      expect(controller.movingIds, isEmpty);
      controller.dispose();
    });

    test("the keyboard moves a carrier with what lay on it when it began", () {
      final controller = GraphInteractionController();
      GraphData graph(int moved) => GraphData(
        cellSize: 50,
        elements: [
          graphElement("area", x: moved, width: 4, height: 4, carries: true),
          graphElement("on", x: 1 + moved, y: 1),
          graphElement("beside", x: 4, y: 1),
        ],
        edges: const [],
      );
      List<(String, int)> step(GraphData data) => [
        for (final change in controller.moveSelection(
          data: data,
          ids: {const GraphIdentifier("area")},
          dx: 1,
          dy: 0,
        ))
          (change.id.id, change.x),
      ];

      expect(step(graph(0)), [("area", 1), ("on", 2)]);
      // Now it lies over the other card, which stays where it is.
      expect(step(graph(1)), [("area", 2), ("on", 3)]);
      controller.dispose();
    });

    test("a card lands on a carrier but beside another card", () {
      final controller = GraphInteractionController();
      final data = GraphData(
        cellSize: 50,
        elements: [
          graphElement("area", width: 8, height: 8, carries: true),
          graphElement("resident", x: 2, y: 2, width: 2),
          graphElement("card", x: 20, y: 2, width: 2),
        ],
        edges: const [],
      );
      void hold(Offset by) => controller
        ..beginMove(
          data: data,
          origin: const GraphIdentifier("card"),
          selectedIds: const {},
        )
        ..updateMove(by);

      hold(const Offset(-15 * 50, 0));
      expect(controller.landing(data), (-15, 0));
      hold(const Offset(-18 * 50, 0));
      expect(controller.landing(data), isNot((-18, 0)));
      controller.dispose();
    });

    test("cancels move and resize sessions without payloads", () {
      final controller = GraphInteractionController();
      final data = GraphData(
        cellSize: 50,
        elements: [graphElement("a", x: 0, y: 0, width: 2, height: 2)],
        edges: const [],
      );

      controller
        ..beginMove(
          data: data,
          origin: const GraphIdentifier("a"),
          selectedIds: const {},
        )
        ..updateMove(const Offset(100, 100))
        ..cancelMove();

      expect(controller.finishMove(data), isEmpty);

      controller
        ..beginResize(const GraphIdentifier("a"), 2, 2)
        ..updateResize(const GraphIdentifier("a"), 4, 3)
        ..cancelResize();

      expect(controller.finishResize(), isNull);
      controller.dispose();
    });

    test("returns typed resize payloads and enforces keyboard minimums", () {
      final controller = GraphInteractionController();
      final data = GraphData(
        cellSize: 50,
        elements: [graphElement("a", x: 0, y: 0, width: 1, height: 1)],
        edges: const [],
      );

      controller
        ..beginResize(const GraphIdentifier("a"), 1, 1)
        ..updateResize(const GraphIdentifier("a"), 3, 2);

      expect(
        controller.finishResize(),
        const GraphResizeCommitPayload(
          id: GraphIdentifier("a"),
          width: 3,
          height: 2,
        ),
      );
      expect(
        controller.resizeSelection(
          data: data,
          ids: {const GraphIdentifier("a")},
          dw: -1,
          dh: -1,
        ),
        const [
          GraphResizeCommitPayload(
            id: GraphIdentifier("a"),
            width: 1,
            height: 1,
          ),
        ],
      );
      controller.dispose();
    });
  });
}
