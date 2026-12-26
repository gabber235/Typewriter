import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/doubles/nats.dart";

/// The running engines of a Realm as the panel hears them over NATS: who is
/// online, and what a player who shares with a tab selects.
///
/// It keeps the views of every tab the way the panel engine does. A test plays
/// the player: they [join], [accept] an invitation, [pick] and [leave].
final class FakeEngines {
  FakeEngines({
    required this._nats,
    required String userId,
    required AuthoringScope scope,
  }) : _user = skir.PrincipalId(kind: "user", id: userId) {
    final operation = skir.WatchViewRequest.defaultInstance.operation(
      userId: userId,
      organizationId: scope.organizationId,
      realmId: scope.realmId,
    );
    _changes = operation.subject.replaceFirst(".view.watch.", ".view.changed.");
    _nats.registerHandler(
      operation.subject,
      (bytes) => operation.responseSerializer.toBytes(
        _answer(skir.WatchViewRequest.serializer.fromBytes(bytes)),
      ),
    );
    final emit = skir.EmitEventRequest.open.operation(
      userId: userId,
      organizationId: scope.organizationId,
      realmId: scope.realmId,
    );
    _nats.registerHandler(
      emit.subject,
      (bytes) async => emit.responseSerializer.toBytes(
        await _run(skir.EmitEventRequest.serializer.fromBytes(bytes)),
      ),
    );
  }

  final FakeNats _nats;
  final skir.PrincipalId _user;
  late final String _changes;
  final _online = <OnlinePlayer>[];
  final _views = <String, _View>{};

  /// Every view id a tab used. The panel engine opens each once.
  final _used = <String>{};
  var _connections = 0;
  var _picks = 0;
  var _runs = 1;

  /// Explicit answers override the default player list from [join] and [leave].
  final _live = <skir.TypeDefinitionId, skir.WatchedState>{};

  /// The player who shares with the tab, by tab.
  final _sharing = <String, skir.Session>{};

  /// The players the panel invited, oldest first.
  final invited = <skir.Session>[];

  /// The player the user last chose in any tab.
  skir.PrincipalId? remembered;

  /// How many panes have an open view.
  int get openViews => _views.length;

  /// How many open views watch a live value of [type] whose keys are [bound].
  int watchersOf(
    skir.TypeDefinitionId type, {
    Map<String, skir.DataValue> bound = const {},
  }) => _views.values
      .expand((view) => view.watches)
      .where(
        (watch) =>
            watch.type == type &&
            watch.bound.length == bound.length &&
            watch.bound.every((key) => bound[key.name] == key.value),
      )
      .length;

  /// The engines hold [values] of the live [type] and no others, the oldest
  /// first. Each value is the fields of its record.
  void hold(
    skir.TypeDefinitionId type,
    List<Map<String, skir.DataValue>> values,
  ) {
    final now = clock.now().toUtc();
    _answerLive(
      type,
      skir.WatchedState.wrapPresent([
        for (final (index, fields) in values.indexed)
          skir.WatchedValue(
            engine: skir.EngineId(value: "paper-${index + 1}"),
            since: now.subtract(Duration(seconds: values.length - index)),
            value: _record(type, fields),
          ),
      ]),
    );
  }

  /// No engine can say what the live values of [type] are, because of [reason].
  void failToRead(
    skir.TypeDefinitionId type,
    String reason, {
    String code = "unreachable",
  }) => _answerLive(
    type,
    skir.WatchedState.wrapUnavailable(
      skir.EventReason(code: code, message: reason),
    ),
  );

  void _answerLive(skir.TypeDefinitionId type, skir.WatchedState state) {
    _live[type] = state;
    for (final view in _views.values) {
      _sendValues(view, only: type);
    }
  }

  /// Refuses every view, as for a user who may not see the engines.
  bool refuses = false;

  /// Whether every player accepts an invitation at once.
  bool accepts = false;

  /// Simulates one lost transient update while renewal requests still work.
  bool loseNextChange = false;

  /// Answers an event that asks for the value of a field; by default no engine
  /// here can fill one. The panel engine would save the value, so an answer
  /// that commits saves it with [FakeRealm.fill].
  FutureOr<skir.FieldEditOutcome> Function(skir.EmitEventRequest_Edit edit)?
  answerEdit;

  /// The user chooses the player named [name] in another tab, or nobody.
  void remember(String? name) => _remember(name == null ? null : _player(name));

  void _remember(skir.PrincipalId? player) {
    remembered = player;
    hold(PlayerChoice.rememberedType, [
      if (player != null)
        {
          "user": _user.toProtagonistValue(),
          "target": player.toProtagonistValue(),
        },
    ]);
  }

  static skir.PrincipalId _player(String name) =>
      skir.PrincipalId(kind: "minecraft", id: name.snakeCase());

  /// The last connection of the player named [name].
  skir.Session _session(String name) =>
      _online.lastWhere((player) => player.name == name).session;

  /// Connects a player named [name], as a new connection each time.
  OnlinePlayer join(String name, {String engine = "paper-1"}) {
    final player = OnlinePlayer(
      name: name,
      engine: engine,
      session: skir.Session(
        protagonist: _player(name),
        id: skir.SessionId(value: "connection-${++_connections}"),
      ),
    );
    _online.add(player);
    _sendPlayers();
    return player;
  }

  /// Ends the last connection of the player named [name] and what it shares.
  void leave(String name) {
    final session = _session(name);
    _online.removeWhere((player) => player.session == session);
    _sharing.removeWhere((_, sharing) => sharing == session);
    for (final view in _views.values) {
      _sendValues(view, only: OnlinePlayer.type);
      if (view.follows == session) _end(view, "$name left.");
    }
  }

  /// The player named [name] accepts the open invitation.
  void accept(String name) => _accept(_session(name));

  void _accept(skir.Session session) {
    for (final view in _views.values.where((it) => it.follows == session)) {
      _sharing[view.tab] = session;
      _sendFollow(view, skir.FollowState.wrapFollowing(session));
    }
  }

  /// The player named [name] stops sharing with everyone.
  void stopSharing(String name) {
    final session = _session(name);
    _sharing.removeWhere((_, sharing) => sharing == session);
    for (final view in _views.values.where((it) => it.follows == session)) {
      _end(view, "$name stopped sharing.");
    }
  }

  /// The player named [name] selects [resource]. Only a pane that follows them
  /// hears it.
  void pick(String name, skir.ResourceId resource) => raise(
    name,
    PlayerFollow.picked,
    {"resource": skir.DataValue.wrapStringValue(resource.value)},
  );

  /// The player named [name] does something the game shares as the event
  /// [type] with [fields]. Only a pane that follows them and asked for that
  /// event hears it.
  void raise(
    String name,
    skir.TypeDefinitionId type,
    Map<String, skir.DataValue> fields,
  ) {
    final session = _session(name);
    _picks++;
    for (final view in _views.values) {
      if (view.follows != session ||
          _sharing[view.tab] != session ||
          !view.events.contains(type)) {
        continue;
      }
      _send(
        view,
        skir.ViewChanged_Change.wrapPicked(
          skir.ViewPick(
            occurrence: "pick-$_picks",
            player: session,
            event: _record(type, fields),
          ),
        ),
      );
    }
  }

  /// Restarts the panel engine, which forgets every view and what is shared.
  void restart() {
    _runs++;
    for (final view in _views.values.toList()) {
      _send(
        view,
        skir.ViewChanged_Change.wrapEnded(
          skir.EventReason(
            code: "gateway_changed",
            message: "The panel engine restarted.",
          ),
        ),
      );
    }
    _views.clear();
    _sharing.clear();
  }

  /// Runs the events the engines here know: a choice of the user, and one that
  /// fills a field while [answerEdit] is set.
  Future<skir.EmitEventResponse> _run(skir.EmitEventRequest request) async {
    if (answerEdit case final answer?) {
      switch (request) {
        case skir.EmitEventRequest_checkWrapper():
          return skir.EmitEventResponse.wrapChecked(
            skir.EventAvailability.available,
          );
        case skir.EmitEventRequest_editWrapper(:final value):
          return skir.EmitEventResponse.wrapEdited(await answer(value));
        default:
      }
    }
    if (request is! skir.EmitEventRequest_emitWrapper) {
      return skir.EmitEventResponse.createOpened(
        gateway: "run-$_runs",
        now: clock.now().toUtc(),
      );
    }
    final emit = request.value;
    final event = emit.event;
    if (event is! skir.DataValue_namedWrapper ||
        event.value.actualType.definition != PlayerChoice.eventType) {
      return skir.EmitEventResponse.notHandled;
    }
    final fields = event.recordFields!;
    if (fields["user"]?.toEnginePrincipal() != _user) {
      return skir.EmitEventResponse.wrapRefusedError(
        skir.EmitRefusal.notPermitted,
      );
    }
    final tab = skir.Session(protagonist: _user, id: emit.tab);
    // The user holds a session for each open tab, so the event names this one.
    if (emit.target != skir.EventTarget.wrapSession(tab)) {
      return skir.EmitEventResponse.wrapRefusedError(
        skir.EmitRefusal.wrapAmbiguous([tab]),
      );
    }
    _remember(fields["target"]?.toEnginePrincipal());
    return skir.EmitEventResponse.wrapDelivered([
      skir.DestinationOutcome(
        engine: skir.EngineId(value: "panel"),
        sessions: [tab],
        outcome: skir.EventOutcome.done,
      ),
    ]);
  }

  skir.WatchViewResponse _answer(skir.WatchViewRequest request) {
    final action = request.action;
    if (action is skir.WatchViewRequest_Action_openWrapper) {
      if (refuses) {
        return skir.WatchViewResponse.wrapRefusedError(
          skir.ViewRefusal.wrapNotPermitted(OnlinePlayer.type),
        );
      }
      if (!_used.add(request.view)) {
        return skir.WatchViewResponse.wrapRefusedError(
          skir.ViewRefusal.unknownView,
        );
      }
      final view = _views[request.view] = _View(
        id: request.view,
        tab: request.tab.value,
        watches: action.value.values.toList(),
        events: action.value.events.toList(),
      );
      _sendValues(view);
      return skir.WatchViewResponse.createOpened(
        gateway: "run-$_runs",
        leaseMilliseconds: 30000,
        sharing: _sharing[view.tab],
      );
    }
    final view = _views[request.view];
    if (view == null) {
      return skir.WatchViewResponse.wrapRefusedError(
        skir.ViewRefusal.unknownView,
      );
    }
    switch (action) {
      case skir.WatchViewRequest_Action_renewWrapper():
        return skir.WatchViewResponse.wrapRenewed(view.sent);
      case skir.WatchViewRequest_Action_followWrapper(:final value):
        _follow(view, value.player);
      case skir.WatchViewRequest_Action_unfollowWrapper():
        view.follows = null;
        _sendFollow(view, skir.FollowState.none);
      case skir.WatchViewRequest_Action_closeWrapper():
        _views.remove(view.id);
      default:
    }
    return skir.WatchViewResponse.done;
  }

  void _follow(_View view, skir.Session player) {
    for (final other in _views.values) {
      if (other == view || other.tab != view.tab || other.follows == null) {
        continue;
      }
      other.follows = null;
      _sendFollow(other, skir.FollowState.none);
    }
    view.follows = player;
    if (_sharing[view.tab] == player) {
      _sendFollow(view, skir.FollowState.wrapFollowing(player));
      return;
    }
    invited.add(player);
    _sendFollow(
      view,
      skir.FollowState.createInvited(
        player: player,
        expires: clock.now().add(const Duration(minutes: 1)).toUtc(),
      ),
    );
    if (accepts) _accept(player);
  }

  void _end(_View view, String message) {
    view.follows = null;
    _sendFollow(
      view,
      skir.FollowState.wrapEnded(
        skir.EventReason(code: "ended", message: message),
      ),
    );
  }

  void _sendFollow(_View view, skir.FollowState state) =>
      _send(view, skir.ViewChanged_Change.wrapFollow(state));

  void _sendPlayers() {
    for (final view in _views.values) {
      _sendValues(view, only: OnlinePlayer.type);
    }
  }

  void _sendValues(_View view, {skir.TypeDefinitionId? only}) {
    for (final watch in view.watches) {
      if (only != null && watch.type != only) continue;
      final state =
          _live[watch.type] ??
          (watch.type == OnlinePlayer.type ? _players : null);
      if (state == null) continue;
      _send(
        view,
        skir.ViewChanged_Change.createValues(
          watch: watch.id,
          state: state is skir.WatchedState_presentWrapper
              ? skir.WatchedState.wrapPresent(
                  state.value.where((held) => watch.selects(held.value)),
                )
              : state,
        ),
      );
    }
  }

  skir.WatchedState get _players => skir.WatchedState.wrapPresent([
    for (final player in _online)
      skir.WatchedValue(
        engine: skir.EngineId(value: player.engine),
        since: clock.now().toUtc(),
        value: _record(OnlinePlayer.type, {
          "session": player.session.toSessionValue(),
          "name": skir.DataValue.wrapStringValue(player.name),
        }),
      ),
  ]);

  void _send(_View view, skir.ViewChanged_Change change) {
    final changed = skir.ViewChanged(
      tab: skir.SessionId(value: view.tab),
      view: view.id,
      sequence: ++view.sent,
      change: change,
    );
    if (loseNextChange) {
      loseNextChange = false;
      return;
    }
    _nats.connection.emitMessageOnSubject(
      _changes,
      skir.ViewChanged.serializer.toBytes(changed),
    );
  }
}

final class _View {
  _View({
    required this.id,
    required this.tab,
    required this.watches,
    required this.events,
  });

  final String id;
  final String tab;
  final List<skir.WatchedValues> watches;
  final List<skir.TypeDefinitionId> events;
  skir.Session? follows;
  var sent = 0;
}

extension on skir.WatchedValues {
  bool selects(skir.DataValue value) {
    final fields = value.recordFields ?? const {};
    return bound.every((key) => fields[key.name] == key.value);
  }
}

/// A record names its type, as the engine writes every value that can be one of
/// several types.
skir.DataValue _record(
  skir.TypeDefinitionId type,
  Map<String, skir.DataValue> fields,
) => skir.DataValue.wrapNamed(
  skir.NamedValue(
    actualType: skir.NamedTypeUse(definition: type, arguments: const []),
    payload: skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    ),
  ),
);
