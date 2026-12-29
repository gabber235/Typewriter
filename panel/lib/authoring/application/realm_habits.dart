import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "realm_habits.freezed.dart";
part "realm_habits.g.dart";

/// A resource a person opened, and when they last did.
@freezed
abstract class RecentPlace with _$RecentPlace {
  const factory RecentPlace({
    required skir.ResourceId resource,
    required DateTime at,
  }) = _RecentPlace;

  const RecentPlace._();

  /// Null for what this version does not understand.
  static RecentPlace? fromJson(Object? json) => switch (json) {
    {"id": final String id, "at": final int at} => RecentPlace(
      resource: skir.ResourceId(value: id),
      at: DateTime.fromMillisecondsSinceEpoch(at),
    ),
    _ => null,
  };

  Map<String, Object> toJson() => {
    "id": resource.value,
    "at": at.millisecondsSinceEpoch,
  };
}

/// What a person opened in a Realm on this device, the last one first. Holds
/// ids of resources that may be gone by now.
@riverpod
class RecentPlaces extends _$RecentPlaces {
  /// Enough to tell for every Book of a big library when it was last opened.
  static const limit = 300;

  static String storageKey(String user, AuthoringScope scope) =>
      "recent_places:$user:${scope.realmId.id}";

  @override
  List<RecentPlace> build(AuthoringScope scope) {
    final user = ref.watch(userIdProvider).value;
    if (user == null) return const [];
    return switch (readKept(
      ref.watch(deviceStorageProvider),
      storageKey(user, scope),
    )) {
      final List<Object?> places => [
        ...places.map(RecentPlace.fromJson).nonNulls.take(limit),
      ],
      _ => const [],
    };
  }

  void opened(skir.ResourceId resource, DateTime at) {
    final user = ref.read(userIdProvider).value;
    if (user == null) return;
    state = [
      RecentPlace(resource: resource, at: at),
      ...state.where((other) => other.resource != resource),
    ].take(limit).toList();
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey(user, scope), jsonEncode(state));
  }
}

/// The way a person went through a Realm since they opened the panel.
@freezed
abstract class RealmWay with _$RealmWay {
  const factory RealmWay({
    @Default([]) List<skir.ResourceId> places,

    /// Which of the [places] is open.
    @Default(-1) int at,
  }) = _RealmWay;

  const RealmWay._();

  skir.ResourceId? get open => at < 0 ? null : places[at];
  skir.ResourceId? get before => at > 0 ? places[at - 1] : null;
  skir.ResourceId? get after => places.elementAtOrNull(at + 1);
}

/// Lets a person go back to where they were, and forward again.
@Riverpod(keepAlive: true)
class RealmJourney extends _$RealmJourney {
  static const limit = 100;

  @override
  RealmWay build(AuthoringScope scope) => const RealmWay();

  /// Goes [by] places along the way.
  void step(int by) {
    final at = state.at + by;
    if (at >= 0 && at < state.places.length) state = state.copyWith(at: at);
  }

  /// Notes that [resource] is open now, however a person came there. What was
  /// ahead is gone, unless this is a step along the way.
  void arrived(skir.ResourceId resource) {
    if (state.open == resource) return;
    if (resource == state.before) {
      state = state.copyWith(at: state.at - 1);
    } else if (resource == state.after) {
      state = state.copyWith(at: state.at + 1);
    } else {
      final places = [...state.places.take(state.at + 1), resource];
      final kept = places.skip(max(0, places.length - limit)).toList();
      state = RealmWay(places: kept, at: kept.length - 1);
    }
  }
}

/// The folders in the tree of [resource] a person opened or closed on this
/// device, by path. The others are as the tree starts them.
@riverpod
class OutlineFolders extends _$OutlineFolders {
  static String storageKey(
    String user,
    AuthoringScope scope,
    skir.ResourceId resource,
  ) => "outline_folders:$user:${scope.realmId.id}:${resource.value}";

  @override
  Map<String, bool> build(AuthoringScope scope, skir.ResourceId resource) {
    final user = ref.watch(userIdProvider).value;
    if (user == null) return const {};
    final saved = readKept(
      ref.watch(deviceStorageProvider),
      storageKey(user, scope, resource),
    );
    return {
      if (saved is Map<String, Object?>)
        for (final MapEntry(:key, :value) in saved.entries)
          if (value is bool) key: value,
    };
  }

  void set(Iterable<String> paths, {required bool open}) =>
      _save({...state, for (final path in paths) path: open});

  /// Keeps the folders below [from] as they were after they moved to [to].
  void renamed(String from, String to) => _save({
    for (final MapEntry(:key, :value) in state.entries)
      if (key == from || key.startsWith("$from."))
        "$to${key.substring(from.length)}": value
      else
        key: value,
  });

  void _save(Map<String, bool> folders) {
    state = folders;
    final user = ref.read(userIdProvider).value;
    if (user == null) return;
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey(user, scope, resource), jsonEncode(folders));
  }
}

/// What is kept at [key], or null when it cannot be read.
Object? readKept(LocalStorage storage, String key) {
  try {
    return jsonDecode(storage.getItem(key) ?? "null");
  } on FormatException {
    return null;
  }
}
