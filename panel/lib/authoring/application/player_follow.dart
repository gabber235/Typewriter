import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "player_follow.freezed.dart";
part "player_follow.g.dart";

enum PlayerFollowStatus { idle, invited, following, denied }

/// What this tab hears of the player it follows, and what the user can do
/// about it now. The button and its shortcut share this one action.
@freezed
abstract class PlayerFollow with _$PlayerFollow {
  const factory PlayerFollow({
    required PlayerFollowStatus status,

    /// What acting does, or why the user cannot act.
    required String label,

    /// Asks to follow, cancels or stops. Null while none of these is possible.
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
    following: (_) => "Opening what the player selects. Select to stop",
  );
}

/// The follow of one pane that declares what the picks do there.
@riverpod
PlayerFollow pickFollow(Ref ref, EngineViewRequest request) => _follow(
  ref,
  request,
  following: (player) => "Following what $player selects. Select to stop",
);

PlayerFollow _follow(
  Ref ref,
  EngineViewRequest request, {
  required String Function(String player) following,
}) {
  final provider = engineViewProvider(request);
  final state = ref.watch(provider).value;
  final target = ref.watch(chosenTargetProvider(request.scope));
  final view = ref.watch(provider.notifier);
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
    case skir.FollowState_invitedWrapper():
      return follows(
        PlayerFollowStatus.invited,
        "Waiting until the player accepts in the game. Select to cancel",
        act: view.unfollow,
      );
    case skir.FollowState_followingWrapper(:final value)
        when target == null || value == target.session:
      return follows(
        PlayerFollowStatus.following,
        following(target?.name ?? "the player"),
        act: view.unfollow,
      );
    default:
  }
  if (target == null) {
    return idle("Choose a player to follow what they select");
  }
  if (state?.status != EngineViewStatus.open) {
    return idle("Connecting to the game");
  }
  return idle(switch (state?.follow) {
    skir.FollowState_endedWrapper(:final value) =>
      "${value.message} Select to try again",
    _ => "Follow what ${target.name} selects",
  }, act: () => view.follow(target.session));
}
