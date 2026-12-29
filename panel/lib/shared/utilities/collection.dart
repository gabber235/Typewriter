import "package:typewriter_panel/typewriter_panel.dart";

/// Collection operations used by panel presentation and data assembly.
extension ListX<T> on List<T> {
  /// Picks a random element and throws when this list is empty.
  T randomElement() {
    if (isEmpty) throw Exception("List is empty");
    return elementAt(random.nextInt(length));
  }
}

/// Immutable updates for nullable list projections.
extension NullableListX<T> on List<T>? {
  /// Replaces the first item with the same key, or appends [updated].
  ///
  /// A `null` list becomes a one item list.
  List<T> upsertByKey<TKey>(TKey Function(T) keySelector, T updated) {
    if (this == null) return [updated];

    final updatedId = keySelector(updated);

    final matchingIndex = this!.indexWhere(
      (value) => keySelector(value) == updatedId,
    );
    if (matchingIndex == -1) return [...this!, updated];

    return [
      ...this!.take(matchingIndex),
      updated,
      ...this!.skip(matchingIndex + 1),
    ];
  }
}

/// Ordering and type filtering operations for iterables.
extension IterableX<T> on Iterable<T> {
  /// Returns the item with the smallest projected value, or `null` when empty.
  T? minByOrNull<S>(S Function(T) orderBy) => minBy(this, orderBy);

  /// Returns the item with the largest projected value, or `null` when empty.
  T? maxByOrNull<S>(S Function(T) orderBy) => maxBy(this, orderBy);
}

/// Converts an iterable of entries into a map.
extension EntryMapIterable<K, V> on Iterable<MapEntry<K, V>> {
  Map<K, V> toMap() => Map.fromEntries(this);
}

extension SpokenNames on List<String> {
  /// The names in a sentence, such as "Admin, Editor and Writer".
  String get spoken => switch (this) {
    [] => "",
    [final only] => only,
    [...final first, final last] => "${first.join(", ")} and $last",
  };
}
