import "package:fake_async/fake_async.dart";
import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  final event = skir.DataValue.wrapStringValue("wave");
  final done = skir.EmitEventResponse.wrapDelivered([
    skir.DestinationOutcome(
      engine: skir.EngineId(value: "paper-1"),
      sessions: const [],
      outcome: skir.EventOutcome.done,
    ),
  ]);
  const timeout = NatsClientException(
    kind: NatsFailureKind.timeout,
    message: "no answer",
  );

  test("a partial result names every destination, including who succeeded", () {
    final result = EngineEventResult.delivered([
      skir.DestinationOutcome(
        engine: skir.EngineId(value: "lobby"),
        sessions: const [],
        outcome: skir.EventOutcome.done,
      ),
      skir.DestinationOutcome(
        engine: skir.EngineId(value: "adventure"),
        sessions: const [],
        outcome: skir.EventOutcome.notHandled,
      ),
      skir.DestinationOutcome(
        engine: skir.EngineId(value: "survival"),
        sessions: const [],
        outcome: skir.EventOutcome.uncertain,
      ),
    ]);
    final feedback =
        result.toWriteResult() as PortablePresentationWriteRejected;
    final message = feedback.diagnostics.first.message;
    expect(message, contains("lobby"));
    expect(message, contains("adventure"));
    expect(message, contains("survival"));
    expect(message, contains("Done"));
    expect(message, contains("may have happened"));
  });
  const noResponders = NatsClientException(
    kind: NatsFailureKind.noResponders,
    message: "nobody",
  );

  /// Sends one event to a gateway that answers each emit with the next of
  /// [answers], and gives the result with every emit it received.
  (EngineEventResult?, List<skir.EmitEventRequest_Emit>) send(
    List<Object> answers, {
    Duration ahead = Duration.zero,
  }) {
    final emits = <skir.EmitEventRequest_Emit>[];
    final remaining = [...answers];
    var opened = 0;
    EngineEventResult? result;
    fakeAsync((async) {
      final events = EngineEvents(
        tab: "tab-1",
        lost: () => false,
        request: (request) async {
          if (request case skir.EmitEventRequest_emitWrapper(:final value)) {
            emits.add(value);
            final answer = remaining.removeAt(0);
            if (answer is skir.EmitEventResponse) return answer;
            throw answer as Exception;
          }
          return skir.EmitEventResponse.createOpened(
            gateway: "run-${++opened}",
            now: clock.now().add(ahead).toUtc(),
          );
        },
      );
      unawaited(events.send(event).then((value) => result = value));
      async.elapse(const Duration(minutes: 2));
    });
    return (result, emits);
  }

  test("an event returns its outcome to the tab that sent it", () {
    final (result, emits) = send([done]);

    expect(result, isA<EngineEventDelivered>());
    expect(emits.single.tab, skir.SessionId(value: "tab-1"));
    expect(emits.single.event, event);
    expect(emits.single.gateway, "run-1");
  });

  test("the deadline follows the clock of the gateway", () {
    final (_, near) = send([done]);
    final (_, far) = send([done], ahead: const Duration(hours: 3));

    expect(
      far.single.deadline.difference(near.single.deadline).inMinutes,
      closeTo(180, 1),
    );
  });

  test(
    "an event that still runs or lost its answer is asked for again unchanged",
    () {
      final (result, emits) = send([
        skir.EmitEventResponse.running,
        timeout,
        done,
      ]);

      expect(result, isA<EngineEventDelivered>());
      expect(emits, hasLength(3));
      expect(emits.toSet(), hasLength(1));
    },
  );

  test("a restarted panel engine is opened anew when nothing reached it", () {
    final (result, emits) = send([
      skir.EmitEventResponse.wrapRefusedError(skir.EmitRefusal.gatewayChanged),
      done,
    ]);

    expect(result, isA<EngineEventDelivered>());
    expect(emits.map((emit) => emit.gateway), ["run-1", "run-2"]);
  });

  test(
    "an event the old panel engine may have run is not sent to the new one",
    () {
      final (result, emits) = send([
        timeout,
        skir.EmitEventResponse.wrapRefusedError(
          skir.EmitRefusal.gatewayChanged,
        ),
      ]);

      expect(result, const EngineEventResult.unknown());
      expect(emits.map((emit) => emit.gateway).toSet(), {"run-1"});
    },
  );

  test("an event that never settles ends as unknown", () {
    final (result, _) = send([for (var i = 0; i < 200; i++) timeout]);

    expect(result, const EngineEventResult.unknown());
  });

  test("an event nobody received ends as unreachable", () {
    final (result, emits) = send([noResponders]);

    expect(result, const EngineEventResult.unreachable());
    expect(emits, hasLength(1));
  });

  test("a refusal and an absent subject are kept apart", () {
    final (refused, _) = send([
      skir.EmitEventResponse.wrapRefusedError(skir.EmitRefusal.notPermitted),
    ]);
    final (absent, _) = send([skir.EmitEventResponse.notHandled]);

    expect(refused, EngineEventResult.refused(skir.EmitRefusal.notPermitted));
    expect(absent, const EngineEventResult.notHandled());
  });

  test("an ask for a value keeps its bytes while its answer is out", () {
    final ask = skir.FieldEditAsk(
      key: "ask-1",
      basis: skir.FieldEditBasis.defaultInstance,
      event: event,
    );
    final edits = <skir.EmitEventRequest_Edit>[];
    final answers = <Object>[
      skir.EmitEventResponse.wrapRefusedError(skir.EmitRefusal.gatewayChanged),
      timeout,
      skir.EmitEventResponse.wrapEdited(skir.FieldEditOutcome.uncertain),
    ];
    EngineEventResult? result;
    var opened = 0;
    fakeAsync((async) {
      final events = EngineEvents(
        tab: "tab-1",
        lost: () => false,
        request: (request) async {
          if (request case skir.EmitEventRequest_editWrapper(:final value)) {
            edits.add(value);
            final answer = answers.removeAt(0);
            if (answer is skir.EmitEventResponse) return answer;
            throw answer as Exception;
          }
          return skir.EmitEventResponse.createOpened(
            gateway: "run-${++opened}",
            now: clock.now().toUtc(),
          );
        },
      );
      unawaited(events.edit(ask).then((value) => result = value));
      async.elapse(const Duration(minutes: 2));
      events.dispose();
    });

    expect(result, EngineEventResult.edited(skir.FieldEditOutcome.uncertain));
    expect(edits.map((edit) => edit.gateway), ["run-1", "run-2", "run-2"]);
    expect(edits.map((edit) => edit.ask).toSet(), {ask});
    expect(edits[1], edits[2]);
  });

  group("whether an event can be sent", () {
    const checking = ActionAvailability.checking();
    const available = ActionAvailability.available();
    skir.EmitEventResponse checked(skir.EventAvailability availability) =>
        skir.EmitEventResponse.wrapChecked(availability);

    /// Runs [body] with a gateway that answers each question with [answer].
    void asking(
      FutureOr<skir.EmitEventResponse> Function() answer,
      void Function(
        FakeAsync async,
        EngineEvents events,
        List<skir.EmitEventRequest> requests,
      )
      body,
    ) => fakeAsync((async) {
      final requests = <skir.EmitEventRequest>[];
      final events = EngineEvents(
        tab: "tab-1",
        lost: () => false,
        request: (request) async {
          requests.add(request);
          return answer();
        },
      );
      body(async, events, requests);
      events.dispose();
    });

    test("is asked for this tab and sends nothing", () {
      asking(() => checked(skir.EventAvailability.available), (
        async,
        events,
        requests,
      ) {
        final told = <ActionAvailability>[];
        final watching = events.watch(event).listen(told.add);
        async.flushMicrotasks();

        expect(told, [checking, available]);
        final check =
            (requests.single as skir.EmitEventRequest_checkWrapper).value;
        expect(check.tab, skir.SessionId(value: "tab-1"));
        expect(check.event, event);
        expect(check.target, skir.EventTarget.single);
        expect(check.publication, isNull);
        unawaited(watching.cancel());
      });
    });

    test("follows a condition that changes until nobody watches", () {
      Object answer = checked(
        skir.EventAvailability.wrapRefused(skir.EmitRefusal.notPermitted),
      );
      asking(
        () => answer is skir.EmitEventResponse
            ? answer as skir.EmitEventResponse
            : throw answer as Exception,
        (async, events, requests) {
          final told = <ActionAvailability>[];
          final watching = events.watch(event).listen(told.add);
          async.flushMicrotasks();
          answer = noResponders;
          async.elapse(const Duration(seconds: 6));
          answer = checked(skir.EventAvailability.available);
          async.elapse(const Duration(seconds: 6));

          expect(told, const [
            checking,
            ActionAvailability.unavailable(
              "You may not do this to that player",
            ),
            ActionAvailability.unavailable("No game server can be reached"),
            available,
          ]);
          unawaited(watching.cancel());
          final asked = requests.length;
          async.elapse(const Duration(minutes: 1));
          expect(requests, hasLength(asked));
          expect(async.pendingTimers, isEmpty);
        },
      );
    });

    test("is unknown again and asked at once when the connection changes", () {
      asking(() => checked(skir.EventAvailability.noRecipient), (
        async,
        events,
        requests,
      ) {
        final told = <ActionAvailability>[];
        final watching = events.watch(event).listen(told.add);
        async.flushMicrotasks();
        events.askAnew();
        async.flushMicrotasks();

        const absent = ActionAvailability.unavailable(
          "The player is not connected",
        );
        expect(told, [checking, absent, checking, absent]);
        unawaited(watching.cancel());
      });
    });

    test("is asked a few at a time and never for a control that is gone", () {
      final open = <Completer<skir.EmitEventResponse>>[];
      asking(
        () {
          final answer = Completer<skir.EmitEventResponse>();
          open.add(answer);
          return answer.future;
        },
        (async, events, requests) {
          final watching = [
            for (var i = 0; i < 20; i++)
              events.watch(skir.DataValue.wrapStringValue("$i")).listen((_) {}),
          ];
          async.flushMicrotasks();
          final atOnce = requests.length;
          expect(atOnce, lessThan(20));

          for (final watch in watching) {
            unawaited(watch.cancel());
          }
          for (final answer in open) {
            answer.complete(checked(skir.EventAvailability.available));
          }
          async.flushMicrotasks();
          expect(requests, hasLength(atOnce));
          expect(async.pendingTimers, isEmpty);
        },
      );
    });

    test("is refused when no answer comes, and then asked again", () {
      asking(() => Completer<skir.EmitEventResponse>().future, (
        async,
        events,
        requests,
      ) {
        final told = <ActionAvailability>[];
        final watching = events.watch(event).listen(told.add);
        async.elapse(const Duration(seconds: 20));

        expect(told, const [
          checking,
          ActionAvailability.unavailable("No game server can be reached"),
        ]);
        expect(requests, hasLength(2));
        unawaited(watching.cancel());
        async.elapse(const Duration(seconds: 20));
      });
    });
  });
}
