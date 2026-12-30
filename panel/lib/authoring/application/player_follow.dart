import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "player_follow.freezed.dart";
part "player_follow.g.dart";

enum PlayerFollowStatus {
  idle,
  following,

  /// It should follow, but nothing of the player can be heard.
  ended,
  denied,
}

/// What this tab hears of the player it follows, and what the user can do
/// about it now. The button and its shortcut share this one action.
@freezed
abstract class PlayerFollow with _$PlayerFollow {
  const factory PlayerFollow({
    required PlayerFollowStatus status,

    /// What acting does, or why the user cannot act.
    required String label,

    /// Follows or stops. Null while neither is possible.
    VoidCallback? act,

    /// The last thing the player picked. Equal picks differ in their
    /// occurrence.
    skir.ViewPick? pick,
  }) = _PlayerFollow;

  const PlayerFollow._();

  /// The catalog type of a selection in the game.
  static final picked = skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(
      value: "5e8c1b7d3a9f4260b7d4e19c6f20a3c8",
    ),
    revision: 1,
  );
}

/// The mounted resource pane the tab's follow button controls. A replacement
/// gets its own registration, even if it shows the same resource again.
@riverpod
class FollowPane extends _$FollowPane {
  @override
  String? build(AuthoringScope scope) => null;

  void mount(String pane) {
    if (ref.mounted) state = pane;
  }

  void retire(String pane) {
    if (ref.mounted && state == pane) state = null;
  }
}

/// Whether this tab opens what the chosen player selects. Going from nobody to
/// a player turns it on. From one player to the next it stays as it is.
@riverpod
class XRay extends _$XRay {
  /// What a person asked for that the game has not answered yet.
  bool? _asked;

  @override
  bool build(AuthoringScope scope) {
    ref
      ..keepAlive()
      ..listen(chosenPlayerProvider(scope), (before, now) {
        if (now == null) _asked = false;
        if (before != null || now == null) return;
        // A choice that another tab made names no connection.
        if (now.session != null) _asked = true;
        state = true;
      });
    return true;
  }

  bool turn({required bool on}) => state = _asked = on;

  /// Whether a person asked for the X-ray to be [on], now that it is. It may
  /// also go and come back by itself, with the connection to the game.
  bool answered({required bool on}) {
    final asked = _asked == on;
    _asked = null;
    return asked;
  }
}

/// Whether a pane that declares what picks do there hears them.
@riverpod
class PickFollowed extends _$PickFollowed {
  @override
  bool build(EngineViewRequest request) => false;

  bool turn({required bool on}) => state = on;
}

/// Follows [player] in every view that opens for [request], for as long as
/// somebody watches this.
@riverpod
void keptFollow(Ref ref, EngineViewRequest request, skir.Session player) {
  final view = ref.watch(
    engineViewProvider(request).select(
      (view) =>
          view.value?.status == EngineViewStatus.open ? view.value?.view : null,
    ),
  );
  if (view == null) return;
  final follower = ref.read(engineViewProvider(request).notifier);
  scheduleMicrotask(() {
    if (ref.mounted) unawaited(follower.follow(player));
  });
  ref.onDispose(() => scheduleMicrotask(() => follower.unfollow(player)));
}

@riverpod
PlayerFollow playerFollow(Ref ref, AuthoringScope scope) {
  final pane = ref.watch(followPaneProvider(scope));
  if (pane == null) {
    return const PlayerFollow(
      status: PlayerFollowStatus.idle,
      label: "Open a resource to follow a player",
    );
  }
  return _follow(
    ref,
    EngineViewRequest(scope: scope, pane: pane, events: [PlayerFollow.picked]),
    wanted: ref.watch(xRayProvider(scope)),
    turn: ref.read(xRayProvider(scope).notifier).turn,
    following: (_) => "Opening what the player selects. Select to stop",
  );
}

/// The follow of one pane that declares what the picks do there.
@riverpod
PlayerFollow pickFollow(Ref ref, EngineViewRequest request) => _follow(
  ref,
  request,
  wanted: ref.watch(pickFollowedProvider(request)),
  turn: ref.read(pickFollowedProvider(request).notifier).turn,
  following: (player) => "Following what $player selects. Select to stop",
);

PlayerFollow _follow(
  Ref ref,
  EngineViewRequest request, {
  required bool wanted,
  required void Function({required bool on}) turn,
  required String Function(String player) following,
}) {
  final provider = engineViewProvider(request);
  final state = ref.watch(provider).value;
  final target = ref.watch(chosenTargetProvider(request.scope));
  final view = ref.watch(provider.notifier);
  if (wanted && target != null) {
    ref.watch(keptFollowProvider(request, target.session));
  }
  PlayerFollow follows(
    PlayerFollowStatus status,
    String label, {
    Future<void> Function()? act,
  }) => PlayerFollow(
    status: status,
    label: label,
    act: act == null ? null : () => unawaited(act()),
    pick: state?.pick,
  );
  PlayerFollow idle(String label, {Future<void> Function()? act}) =>
      follows(PlayerFollowStatus.idle, label, act: act);

  if (state?.status == EngineViewStatus.denied) {
    return follows(
      PlayerFollowStatus.denied,
      state?.reason ?? "You may not follow players",
    );
  }
  switch (state?.follow) {
    case skir.FollowState_followingWrapper(:final value)
        when value == target?.session:
      return follows(
        PlayerFollowStatus.following,
        following(target!.name),
        act: () async => turn(on: false),
      );
    default:
  }
  if (target == null) {
    return idle("Choose a player to follow what they select");
  }
  if (state?.status != EngineViewStatus.open) {
    return idle("Connecting to the game");
  }
  // Turning it on follows by itself. Otherwise the last attempt ended, or
  // another pane of this tab took the follow over.
  Future<void> start() async {
    turn(on: true);
    if (wanted) await view.follow(target.session);
  }

  return switch (state?.follow) {
    skir.FollowState_endedWrapper(:final value) => follows(
      PlayerFollowStatus.ended,
      "${value.message} Select to try again",
      act: start,
    ),
    _ => idle("Follow what ${target.name} selects", act: start),
  };
}
