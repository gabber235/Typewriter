import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "recent_players.freezed.dart";
part "recent_players.g.dart";

/// A player the user chose before, who may be offline now.
@freezed
abstract class RecentPlayer with _$RecentPlayer {
  const factory RecentPlayer({
    required skir.PrincipalId player,
    required String name,
  }) = _RecentPlayer;

  const RecentPlayer._();

  /// Null for what this version does not understand.
  static RecentPlayer? fromJson(Object? json) => switch (json) {
    {
      "kind": final String kind,
      "id": final String id,
      "name": final String name,
    } =>
      RecentPlayer(
        player: skir.PrincipalId(kind: kind, id: id),
        name: name,
      ),
    _ => null,
  };

  Map<String, String> toJson() => {
    "kind": player.kind,
    "id": player.id,
    "name": name,
  };
}

/// The players the user chose in a Realm on this device, the last one first.
@riverpod
class RecentPlayers extends _$RecentPlayers {
  static const limit = 8;

  static String storageKey(String user, AuthoringScope scope) =>
      "recent_players:$user:${scope.realmId.id}";

  @override
  List<RecentPlayer> build(AuthoringScope scope) {
    final user = ref.watch(userIdProvider).value;
    if (user == null) return const [];
    final saved = ref
        .watch(deviceStorageProvider)
        .getItem(storageKey(user, scope));
    try {
      return switch (jsonDecode(saved ?? "[]")) {
        final List<Object?> players => [
          ...players.map(RecentPlayer.fromJson).nonNulls.take(limit),
        ],
        _ => const [],
      };
    } on FormatException {
      return const [];
    }
  }

  void add(RecentPlayer chosen) {
    final user = ref.read(userIdProvider).value;
    if (user == null) return;
    state = [
      chosen,
      ...state.where((other) => other.player != chosen.player),
    ].take(limit).toList();
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey(user, scope), jsonEncode(state));
  }
}
