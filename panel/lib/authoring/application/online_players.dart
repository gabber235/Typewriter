import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "online_players.freezed.dart";
part "online_players.g.dart";

/// A connection of a player to a running server, which a user can act on.
@freezed
abstract class OnlinePlayer with _$OnlinePlayer {
  const factory OnlinePlayer({
    required skir.Session session,
    required String name,

    /// The engine that holds the connection now.
    required String engine,
  }) = _OnlinePlayer;

  /// Null for a value of another shape, which a newer server may send.
  static OnlinePlayer? read(skir.WatchedValue watched) {
    final fields = watched.value.recordFields;
    final session = fields?["session"]?.toEngineSession();
    final name = fields?["name"];
    if (session == null || name is! skir.DataValue_stringValueWrapper) {
      return null;
    }
    return OnlinePlayer(
      session: session,
      name: name.value,
      engine: watched.engine.value,
    );
  }

  /// The catalog type that names each player who is online.
  static final type = skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(
      value: "3c5b0f7e2d914a6c8f1e7a9b4d602c35",
    ),
    revision: 1,
  );
}

/// Everyone who is online in a Realm, by name. An error says why that is not
/// known.
@riverpod
AsyncValue<List<OnlinePlayer>> onlinePlayers(Ref ref, AuthoringScope scope) {
  const watch = "players";
  final view = ref.watch(
    engineViewProvider(
      EngineViewRequest(
        scope: scope,
        pane: "online players",
        values: [
          skir.WatchedValues(id: watch, type: OnlinePlayer.type, bound: []),
        ],
      ),
    ),
  );
  final value = view.value;
  if (value == null) {
    return view.hasError
        ? _unknown("No game server can be reached")
        : const AsyncValue.loading();
  }
  if (value.status == EngineViewStatus.denied) {
    return _unknown(value.reason ?? "You may not see who is online");
  }
  return switch (value.values[watch]) {
    skir.WatchedState_presentWrapper(value: final players) => AsyncValue.data(
      players
          .map(OnlinePlayer.read)
          .nonNulls
          .sortedBy((player) => player.name.toLowerCase()),
    ),
    skir.WatchedState_unavailableWrapper(value: final reason) => _unknown(
      reason.code == "no_producer" ? "Players unavailable" : reason.message,
    ),
    _ => const AsyncValue.loading(),
  };
}

AsyncValue<List<OnlinePlayer>> _unknown(String reason) =>
    AsyncValue.error(StateException(reason), StackTrace.empty);
