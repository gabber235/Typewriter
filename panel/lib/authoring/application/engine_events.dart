import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "engine_events.freezed.dart";
part "engine_events.g.dart";

/// What is known about an event this tab sent.
@freezed
sealed class EngineEventResult with _$EngineEventResult {
  /// Every destination that was tried, with how it handled the event.
  const factory EngineEventResult.delivered(
    List<skir.DestinationOutcome> destinations,
  ) = EngineEventDelivered;

  /// What became of the one field the event asked a server to fill.
  const factory EngineEventResult.edited(skir.FieldEditOutcome outcome) =
      EngineEventEdited;

  /// Nobody holds the subject of the event, so nothing ran.
  const factory EngineEventResult.notHandled() = EngineEventNotHandled;

  /// No destination was tried.
  const factory EngineEventResult.refused(skir.EmitRefusal refusal) =
      EngineEventRefused;

  /// No panel engine received the event.
  const factory EngineEventResult.unreachable() = EngineEventUnreachable;

  /// The event may have run. Nothing sends it again.
  const factory EngineEventResult.unknown() = EngineEventUnknown;
}

/// Sends the events a user acts with to the panel engine of one Realm.
///
/// Each [send] is one occurrence. While its result is out, only the same bytes
/// are sent again, which joins the first at the gateway. A changed gateway is
/// opened anew only when no earlier attempt can have reached the old one,
/// because the event may have run there.
class EngineEvents {
  EngineEvents({required this.request, required this.tab, required this.lost});

  final Future<skir.EmitEventResponse> Function(skir.EmitEventRequest request)
  request;

  /// The presence session of this tab, which the result returns to.
  final String tab;

  /// Whether the connection is gone, so that asking can only fail.
  final bool Function() lost;

  _Gateway? _gateway;
  final _questions = _Turns(_questionsAtOnce);
  final _anew = StreamController<void>.broadcast();

  /// Whether [event] would be sent and handled now, asked again after a while
  /// until the listener cancels.
  ///
  /// Asking does nothing on any engine, and [send] never relies on the answer.
  /// Who may do something can change without notice, so this asks rather than
  /// waits to hear. However many controls ask, only a few questions are out at
  /// a time.
  Stream<ActionAvailability> watch(
    skir.DataValue event, {
    skir.EventTarget target = skir.EventTarget.single,
  }) {
    late final StreamController<ActionAvailability> answers;
    StreamSubscription<void>? starting;
    Timer? again;
    var asked = 0;
    Future<void> ask() async {
      again?.cancel();
      final question = ++asked;
      final answer = await _questions.take(
        () => _check(event, target),
        wanted: () => question == asked,
      );
      if (answer == null || question != asked) return;
      answers.add(answer);
      again = Timer(_askAgainAfter, ask);
    }

    void start() {
      answers.add(const ActionAvailability.checking());
      unawaited(ask());
    }

    return (answers = StreamController(
      onListen: () {
        starting = _anew.stream.listen((_) => start());
        start();
      },
      onCancel: () {
        asked++;
        again?.cancel();
        return starting?.cancel();
      },
    )).stream;
  }

  /// Forgets what every [watch] knows and asks now, as after the connection was
  /// lost or came back.
  void askAnew() => _anew.add(null);

  void dispose() => unawaited(_anew.close());

  Future<ActionAvailability> _check(
    skir.DataValue event,
    skir.EventTarget target,
  ) async {
    if (lost()) return const ActionAvailability.unavailable(_unreachable);
    try {
      final response = await request(
        skir.EmitEventRequest.createCheck(
          tab: skir.SessionId(value: tab),
          event: event,
          target: target,
          publication: null,
        ),
      ).timeout(_answerWithin);
      return switch (response) {
        skir.EmitEventResponse_checkedWrapper(:final value) => value.read(),
        _ => const ActionAvailability.unavailable(_unchecked),
      };
    } on NatsClientException {
      return const ActionAvailability.unavailable(_unreachable);
    } on TimeoutException {
      return const ActionAvailability.unavailable(_unreachable);
    } on Object {
      return const ActionAvailability.unavailable(_unchecked);
    }
  }

  static const _unreachable = "No game server can be reached";
  static const _unchecked = "This could not be checked. It is tried again soon";
  static const _questionsAtOnce = 4;
  static const _askAgainAfter = Duration(seconds: 5);

  /// Longer than a request takes to give up, for one that waits for a
  /// connection and would keep its turn.
  static const _answerWithin = Duration(seconds: 12);

  Future<EngineEventResult> send(
    skir.DataValue event, {
    skir.EventTarget target = skir.EventTarget.single,
    String? publication,
  }) {
    final occurrence = const Uuid().v4();
    return _act(
      (gateway) => skir.EmitEventRequest.createEmit(
        gateway: gateway.id,
        occurrence: occurrence,
        tab: skir.SessionId(value: tab),
        event: event,
        target: target,
        publication: publication,
        deadline: gateway.now().add(_deadline),
      ),
    );
  }

  /// Asks one server for the value of the field [ask] names, which the panel
  /// engine then saves for this user.
  ///
  /// As with [send], only the same request is sent again while its result is
  /// out, and a changed gateway gets the ask only when no earlier attempt can
  /// have arrived. After an [EngineEventUnknown] or an uncertain outcome a
  /// value may have been saved or may still be. Read what became of the ask,
  /// and never send it again, since that could ask the server for a second
  /// value.
  Future<EngineEventResult> edit(
    skir.FieldEditAsk ask, {
    skir.EventTarget target = skir.EventTarget.single,
    String? publication,
  }) => _act(
    (gateway) => skir.EmitEventRequest.createEdit(
      gateway: gateway.id,
      tab: skir.SessionId(value: tab),
      target: target,
      publication: publication,
      deadline: gateway.now().add(_deadline),
      ask: ask,
    ),
  );

  Future<EngineEventResult> _act(
    skir.EmitEventRequest Function(_Gateway gateway) click,
  ) async {
    // A gateway that changed before anything was sent to it is opened once
    // more. One that keeps changing is not up.
    for (var opening = 0; opening < 2; opening++) {
      final gateway = _gateway ??= await _open();
      if (gateway == null) return const EngineEventResult.unreachable();
      final result = await _emit(gateway, click(gateway));
      if (result != null) return result;
      if (identical(_gateway, gateway)) _gateway = null;
    }
    return const EngineEventResult.unreachable();
  }

  /// Null when no panel engine answers.
  Future<_Gateway?> _open() async {
    final asked = clock.now();
    try {
      return switch (await request(skir.EmitEventRequest.open)) {
        skir.EmitEventResponse_openedWrapper(:final value) => _Gateway(
          value.gateway,
          value.now.difference(asked.add(clock.now().difference(asked) ~/ 2)),
        ),
        _ => null,
      };
    } on NatsClientException {
      return null;
    }
  }

  /// The result of [emit], or null when [gateway] no longer runs and never
  /// received it.
  Future<EngineEventResult?> _emit(
    _Gateway gateway,
    skir.EmitEventRequest emit,
  ) async {
    final giveUp = clock.now().add(_deadline);
    var mayHaveArrived = false;
    while (clock.now().isBefore(giveUp)) {
      skir.EmitEventResponse response;
      try {
        response = await request(emit);
      } on NatsClientException catch (failure) {
        if (failure.kind == NatsFailureKind.noResponders) {
          if (!mayHaveArrived) return const EngineEventResult.unreachable();
        } else {
          mayHaveArrived = true;
        }
        await Future<void>.delayed(_retryAfter);
        continue;
      }
      switch (response) {
        case skir.EmitEventResponse_deliveredWrapper(:final value):
          return EngineEventResult.delivered(value.toList());
        case skir.EmitEventResponse_editedWrapper(:final value):
          return EngineEventResult.edited(value);
        case skir.EmitEventResponse_refusedErrorWrapper(:final value):
          final forgotten =
              value.kind == skir.EmitRefusal_kind.gatewayChangedConst ||
              value.kind == skir.EmitRefusal_kind.expiredConst;
          // After an attempt without an answer these no longer say what it did.
          if (mayHaveArrived && forgotten) {
            if (identical(_gateway, gateway)) _gateway = null;
            return const EngineEventResult.unknown();
          }
          if (value.kind == skir.EmitRefusal_kind.gatewayChangedConst) {
            return null;
          }
          return EngineEventResult.refused(value);
        default:
          if (response == skir.EmitEventResponse.notHandled) {
            return const EngineEventResult.notHandled();
          }
          if (response != skir.EmitEventResponse.running) {
            return const EngineEventResult.unknown();
          }
          mayHaveArrived = true;
      }
    }
    return const EngineEventResult.unknown();
  }

  static const _deadline = Duration(seconds: 30);
  static const _retryAfter = Duration(milliseconds: 500);
}

/// Lets at most a number of tasks run at once, the others in order after them.
class _Turns {
  _Turns(this._free);

  int _free;
  final _waiting = Queue<Completer<void>>();

  /// Runs [task] once it has a turn, or gives null when it is no longer
  /// [wanted] by then.
  Future<T?> take<T>(
    Future<T> Function() task, {
    required bool Function() wanted,
  }) async {
    if (_free > 0) {
      _free--;
    } else {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    try {
      return wanted() ? await task() : null;
    } finally {
      if (_waiting.isEmpty) {
        _free++;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}

/// One run of the panel engine, with how far its clock is ahead of this one.
class _Gateway {
  const _Gateway(this.id, this.ahead);

  final String id;
  final Duration ahead;

  DateTime now() => clock.now().add(ahead).toUtc();
}

extension on skir.EventAvailability {
  ActionAvailability read() => switch (this) {
    skir.EventAvailability_refusedWrapper(:final value) =>
      ActionAvailability.unavailable(value.message),
    _ when this == skir.EventAvailability.available =>
      const ActionAvailability.available(),
    _ when this == skir.EventAvailability.noRecipient =>
      const ActionAvailability.unavailable("The player is not connected"),
    _ => const ActionAvailability.unavailable(EngineEvents._unchecked),
  };
}

extension on skir.EmitRefusal {
  String get message => switch (this) {
    skir.EmitRefusal_ambiguousWrapper() =>
      "The player is connected more than once. Choose one connection",
    skir.EmitRefusal_failedWrapper(:final value) => value.message,
    _ => switch (kind) {
      skir.EmitRefusal_kind.unknownTabConst =>
        "This tab is not connected yet. Try again in a moment",
      skir.EmitRefusal_kind.notExposedConst =>
        "This server does not offer the action",
      skir.EmitRefusal_kind.notPermittedConst =>
        "You may not do this to that player",
      skir.EmitRefusal_kind.saturatedConst =>
        "The server is busy. Try again in a moment",
      _ => "The action was not sent. Try again",
    },
  };
}

/// Tells the user what an event they sent did.
extension EngineEventFeedback on EngineEventResult {
  PortablePresentationWriteResult toWriteResult({OnlinePlayer? selected}) =>
      switch (this) {
        EngineEventDelivered(:final destinations) => _delivered(
          destinations,
          selected,
        ),
        EngineEventEdited(:final outcome) => _edited(outcome),
        EngineEventNotHandled() => _failed(
          "not_handled",
          "Nobody received this. The player may have left",
        ),
        EngineEventRefused(:final refusal) => _failed(
          "refused",
          refusal.message,
        ),
        EngineEventUnreachable() => _failed(
          "unreachable",
          "No game server can be reached. Nothing was sent",
        ),
        EngineEventUnknown() => _failed("unknown", _unknown),
      };

  PortablePresentationWriteResult _edited(skir.FieldEditOutcome outcome) =>
      switch (outcome) {
        skir.FieldEditOutcome_committedWrapper() =>
          const PortablePresentationWriteResult.applied(),
        skir.FieldEditOutcome_conflictWrapper() => _failed(
          "conflict",
          "Someone changed the field meanwhile, so their value stays. Check it "
              "and try again",
        ),
        skir.FieldEditOutcome_rejectedWrapper() => _failed(
          "rejected",
          "The field does not take the value the server gave",
        ),
        skir.FieldEditOutcome_unavailableWrapper(:final value) => _failed(
          "unavailable",
          value.message,
        ),
        skir.FieldEditOutcome_deniedWrapper(:final value) => _failed(
          "denied",
          value.message,
        ),
        skir.FieldEditOutcome_failedWrapper(:final value) => _failed(
          "failed",
          value.message,
        ),
        _ => _failed("unknown", _unknown),
      };

  static const _unknown =
      "No answer arrived. It may have happened, so check before you try again";

  PortablePresentationWriteResult _delivered(
    List<skir.DestinationOutcome> destinations,
    OnlinePlayer? selected,
  ) {
    if (destinations.isEmpty) return _failed("unknown", _unknown);
    final lines = <String>[];
    final errors = <String>{};
    for (final destination in destinations) {
      final names = destination.sessions.map(
        (session) => session == selected?.session
            ? selected!.name
            : session.protagonist.id,
      );
      final label = [destination.engine.value, ...names].join(" · ");
      final (code, message) = switch (destination.outcome) {
        skir.EventOutcome_deniedWrapper(:final value) => (
          "denied",
          value.message,
        ),
        skir.EventOutcome_failedWrapper(:final value) => (
          "failed",
          value.message,
        ),
        final outcome when outcome == skir.EventOutcome.notHandled => (
          "not_handled",
          "The server did nothing with this",
        ),
        final outcome when outcome == skir.EventOutcome.done => (null, "Done"),
        _ => ("unknown", _unknown),
      };
      if (code != null) errors.add(code);
      lines.add("$label  $message");
    }
    final message = lines.join("\n");
    if (errors.isEmpty) {
      return PortablePresentationWriteResult.applied(message: message);
    }
    return _failed(errors.length == 1 ? errors.single : "mixed", message);
  }

  PortablePresentationWriteResult _failed(String code, String message) =>
      PortablePresentationWriteResult.rejected([
        PortablePresentationDiagnostic(
          code: "event_$code",
          message: message,
          severity: skir.DiagnosticSeverity.error,
        ),
      ]);
}

/// The sender of events for [scope], as this tab.
@riverpod
EngineEvents engineEvents(Ref ref, AuthoringScope scope) {
  final events = EngineEvents(
    tab: tabSessionId(),
    lost: () => ref.natsIsLost,
    request: (request) async {
      final userId = await ref.read(userIdProvider.future);
      if (userId == null) throw ApiException.notAuthenticated();
      return ref.requestSkir(
        EventEmitRouteNats(request).operation(
          organizationId: scope.organizationId,
          realmId: scope.realmId,
          userId: userId,
        ),
      );
    },
  );
  ref
    ..listen(
      natsLifecycleProvider,
      (_, _) => events.askAnew(),
      onError: (_, _) => events.askAnew(),
    )
    ..onDispose(events.dispose);
  return events;
}
