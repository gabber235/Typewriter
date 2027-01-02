import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "engine_view.freezed.dart";
part "engine_view.g.dart";

/// What one mounted pane wants from the engines of a Realm.
@freezed
abstract class EngineViewRequest with _$EngineViewRequest {
  const factory EngineViewRequest({
    required AuthoringScope scope,

    /// Tells two panes with the same wishes apart. A pane makes its own when it
    /// mounts.
    required String pane,
    @Default([]) List<skir.WatchedValues> values,
    @Default([]) List<skir.TypeDefinitionId> events,
    @Default([]) List<skir.WatchedEvidence> evidence,
  }) = _EngineViewRequest;
}

/// Sends requests about views as this tab. It outlives the panes, so a pane that
/// unmounts can still close its view.
class EngineViewCalls {
  const EngineViewCalls({required this.tab, required this.send});

  final String tab;
  final Future<skir.WatchViewResponse> Function(skir.WatchViewRequest request)
  send;

  skir.WatchViewRequest about(
    String view,
    skir.WatchViewRequest_Action action,
  ) => skir.WatchViewRequest(
    tab: skir.SessionId(value: tab),
    view: view,
    action: action,
  );
}

@Riverpod(keepAlive: true)
EngineViewCalls engineViewCalls(Ref ref, AuthoringScope scope) =>
    EngineViewCalls(
      tab: tabSessionId(),
      send: (request) async {
        final userId = await ref.read(userIdProvider.future);
        if (userId == null) throw ApiException.notAuthenticated();
        return ref.requestSkir(
          ViewWatchRouteNats(request).operation(
            organizationId: scope.organizationId,
            realmId: scope.realmId,
            userId: userId,
          ),
        );
      },
    );

/// The view of one mounted pane: the live values it shows and what the player
/// it follows picks.
///
/// Each registration gets an id of its own. One that is lost, by a reconnect, a
/// restarted engine or a missed change, is replaced by a new one and hears only
/// what happens from then on, so no earlier pick arrives twice or in another
/// pane.
@riverpod
class EngineView extends _$EngineView {
  static const _again = Duration(seconds: 2);

  late EngineViewCalls _calls;

  @override
  Stream<EngineViewState> build(EngineViewRequest request) async* {
    final scope = request.scope;
    final calls = _calls = ref.watch(engineViewCallsProvider(scope));
    final view = const Uuid().v4();
    var gateway = "";
    Timer? timer;
    ref.onDispose(() {
      timer?.cancel();
      if (gateway.isEmpty) return;
      final close = skir.WatchViewRequest_Action.createClose(gateway: gateway);
      // Without an answer the view ends with its lease.
      // Providers cannot be read while one is disposed, so it leaves right after.
      scheduleMicrotask(() => calls.send(calls.about(view, close)).ignore());
    });
    final userId = await ref.watch(userIdProvider.future);
    if (userId == null || !ref.mounted) return;
    final updates = calls
        .about(
          view,
          skir.WatchViewRequest_Action.createOpen(
            values: request.values,
            events: request.events,
            evidence: request.evidence,
          ),
        )
        .watch<EngineViewState>(
          ref,
          userId: userId,
          organizationId: scope.organizationId,
          realmId: scope.realmId,
          snapshot: (response) => EngineViewState.opened(view, response),
          reduce: (current, changed) => current.apply(changed),
          reconciliation: const ProjectionReconciliation.latest(),
        );
    try {
      await for (final next in updates) {
        // A refused registration knows no follow. The one before it does, and the
        // next one continues that.
        yield next.status == EngineViewStatus.lost
            ? next.copyWith(
                follow: state.value?.follow ?? skir.FollowState.none,
              )
            : next;
        switch (next.status) {
          case EngineViewStatus.denied:
            return;
          case EngineViewStatus.lost:
            timer?.cancel();
            timer = Timer(_again, ref.invalidateSelf);
            return;
          case EngineViewStatus.open when gateway.isEmpty:
            gateway = next.gateway;
            timer = Timer.periodic(next.lease ~/ 3, (_) => _renew(next));
          case EngineViewStatus.open:
        }
      }
    } on Object {
      timer?.cancel();
      timer = Timer(_again, ref.invalidateSelf);
      rethrow;
    }
  }

  /// Who this pane asked to follow last. The state only tells that a moment
  /// later, which is too late to know whether a follow is still wanted.
  skir.Session? _asked;

  /// Hears in this pane what [player] picks, in place of the pane that did
  /// before. The state says how it goes.
  Future<void> follow(skir.Session player) async {
    final open = _open;
    if (open == null) return;
    _asked = player;
    await _ask(
      open,
      skir.WatchViewRequest_Action.createFollow(
        gateway: open.gateway,
        player: player,
      ),
    );
  }

  /// Stops hearing what [player] picks, unless this follows someone else since.
  Future<void> unfollow(skir.Session player) async {
    if (!ref.mounted) return;
    final open = _open;
    if (open == null || _asked != player) return;
    _asked = null;
    await _ask(
      open,
      skir.WatchViewRequest_Action.createUnfollow(gateway: open.gateway),
    );
  }

  EngineViewState? get _open => switch (state.value) {
    final value? when value.status == EngineViewStatus.open => value,
    _ => null,
  };

  Future<void> _renew(EngineViewState open) async {
    // Without a connection nothing renews it. The first turn after the
    // connection is back tells whether the engine still knows the view, and a
    // new connection replaces the view.
    final client = ref.read(natsProvider).value;
    if (client?.connectionState is! NatsConnected) return;
    try {
      await _ask(
        open,
        skir.WatchViewRequest_Action.createRenew(gateway: open.gateway),
      );
    } on Object {
      // The next one may arrive. If none does, the engine ends the view.
    }
  }

  /// Sends [action] about [open]. A view the engine no longer knows is replaced.
  Future<void> _ask(
    EngineViewState open,
    skir.WatchViewRequest_Action action,
  ) async {
    final answer = await _calls.send(_calls.about(open.view, action));
    if (!ref.mounted || state.value?.view != open.view) return;
    if (answer case skir.WatchViewResponse_renewedWrapper(:final value)) {
      // Read the latest state here. Changes can arrive while a renewal waits.
      if ((state.value?.sequence ?? 0) < value) ref.invalidateSelf();
      return;
    }
    if (answer != skir.WatchViewResponse.done) ref.invalidateSelf();
  }
}
