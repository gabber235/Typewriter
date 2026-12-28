import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "chosen_player.freezed.dart";
part "chosen_player.g.dart";

/// The player the user wants to act on in this tab.
@freezed
abstract class PlayerChoice with _$PlayerChoice {
  const factory PlayerChoice({
    required skir.PrincipalId player,

    /// The connection the user picked. Null when the player was remembered from
    /// another tab.
    skir.Session? session,

    /// The name of the player when the user picked them.
    String? name,

    /// Picked from several connections of the player, so no other connection
    /// takes the place of this one.
    @Default(false) bool exact,
  }) = _PlayerChoice;

  /// The catalog type of a remembered choice, as the user who made it reads it.
  static final rememberedType = skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(
      value: "e7af340e489e43a9bbd534dae14e693e",
    ),
    revision: 1,
  );

  /// The catalog type of the event that changes the remembered choice.
  static final eventType = skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(
      value: "9c795e6723af4af8a3f3b3113fecfeb6",
    ),
    revision: 1,
  );

  /// The event that [user] chose [target], or nobody.
  static skir.DataValue event(
    skir.PrincipalId user,
    skir.PrincipalId? target,
  ) => skir.DataValue.wrapNamed(
    skir.NamedValue(
      actualType: skir.NamedTypeUse(definition: eventType, arguments: const []),
      payload: skir.DataValue.createRecord(
        fields: [
          skir.FieldValue(name: "user", value: user.toProtagonistValue()),
          skir.FieldValue(
            name: "target",
            value: target?.toProtagonistValue() ?? skir.DataValue.null_,
          ),
        ],
      ),
    ),
  );
}

/// The player this user last chose in any tab, as the engines remember it. Null
/// while that is nobody or not known.
@riverpod
skir.PrincipalId? rememberedTarget(Ref ref, AuthoringScope scope) {
  const watch = "remembered";
  final userId = ref.watch(userIdProvider).value;
  if (userId == null) return null;
  final user = _principalOf(userId);
  final view = ref.watch(
    engineViewProvider(
      EngineViewRequest(
        scope: scope,
        pane: "remembered target",
        values: [
          skir.WatchedValues(
            id: watch,
            type: PlayerChoice.rememberedType,
            bound: [
              skir.FieldValue(name: "user", value: user.toProtagonistValue()),
            ],
          ),
        ],
      ),
    ),
  );
  return switch (view.value?.values[watch]) {
    skir.WatchedState_presentWrapper(value: final values) =>
      values
          .map((watched) => watched.value.recordFields)
          .nonNulls
          .where((fields) => fields["user"]?.toEnginePrincipal() == user)
          .map((fields) => fields["target"]?.toEnginePrincipal())
          .nonNulls
          .firstOrNull,
    _ => null,
  };
}

/// The choice of this tab, kept while it is open.
///
/// A tab starts with the player the user last chose anywhere. From then on, or
/// once the user chooses here, only this tab changes its choice, so what the
/// user does in another tab never moves the target under their pointer.
@riverpod
class ChosenPlayer extends _$ChosenPlayer {
  ProviderSubscription<skir.PrincipalId?>? _remembered;
  var _saved = Future<void>.value();

  @override
  PlayerChoice? build(AuthoringScope scope) {
    // Keep this tab’s choice when its selector is temporarily off screen.
    ref.keepAlive();
    ref
      // Another user has another choice.
      ..watch(userIdProvider.select((user) => user.value))
      // Saving a choice outlives the menu it was made in.
      ..watch(engineEventsProvider(scope));
    final remembered = _remembered = ref.listen(
      rememberedTargetProvider(scope),
      (_, player) {
        if (player == null) return;
        _decided();
        state = PlayerChoice(player: player);
      },
    );
    final player = remembered.read();
    if (player == null) return null;
    _decided();
    return PlayerChoice(player: player);
  }

  /// Acts on [player] from now on, or on nobody, and remembers that for the next
  /// tab the user opens.
  void choose(OnlinePlayer? player) {
    _decided();
    final chosen = player?.session.protagonist;
    state = player == null
        ? null
        : PlayerChoice(
            player: player.session.protagonist,
            session: player.session,
            name: player.name,
            exact:
                (ref.read(onlinePlayersProvider(scope)).value ?? const [])
                    .where((other) => other.session.protagonist == chosen)
                    .length >
                1,
          );
    if (player != null) {
      ref
          .read(recentPlayersProvider(scope).notifier)
          .add(
            RecentPlayer(player: player.session.protagonist, name: player.name),
          );
    }
    _remember(chosen);
  }

  void _decided() {
    _remembered?.close();
    _remembered = null;
  }

  /// Saves one choice after the other, so the last one stays. This tab keeps its
  /// choice when saving fails, so the user is not told.
  void _remember(skir.PrincipalId? target) {
    final userId = ref.read(userIdProvider).value;
    if (userId == null) return;
    final user = _principalOf(userId);
    final events = ref.read(engineEventsProvider(scope));
    _saved = _saved
        .then(
          (_) => events.send(
            PlayerChoice.event(user, target),
            // The user holds one session for each open tab.
            target: skir.EventTarget.wrapSession(
              skir.Session(
                protagonist: user,
                id: skir.SessionId(value: events.tab),
              ),
            ),
          ),
        )
        .then<void>((_) {}, onError: (Object _) {});
  }
}

/// The connection that actions of this tab are for now. Null while the chosen
/// player is not online, or while the user has to say which connection they
/// mean.
@riverpod
OnlinePlayer? chosenTarget(Ref ref, AuthoringScope scope) {
  final choice = ref.watch(chosenPlayerProvider(scope));
  if (choice == null) return null;
  final players = ref.watch(onlinePlayersProvider(scope)).value ?? const [];
  final connections = players
      .where((player) => player.session.protagonist == choice.player)
      .toList();
  final picked = connections.firstWhereOrNull(
    (player) => player.session == choice.session,
  );
  if (picked != null || choice.exact) return picked;
  return connections.singleOrNull;
}

skir.PrincipalId _principalOf(String userId) =>
    skir.PrincipalId(kind: "user", id: userId);
